import Darwin
import Foundation

enum ConcordBridgeError: LocalizedError {
  case libraryNotFound(String)
  case symbolMissing(String)
  case coreNotRunning
  case rpcError(String)
  case timeout(String)

  var errorDescription: String? {
    switch self {
    case .libraryNotFound(let detail): return "Unable to load Concord.framework: \(detail)"
    case .symbolMissing(let name): return "Missing Concord symbol: \(name)"
    case .coreNotRunning: return "Concord core is not running"
    case .rpcError(let message): return message
    case .timeout(let method): return "\(method) timed out"
    }
  }
}

final class ConcordLibrary {
  static let shared = ConcordLibrary()

  typealias StartFn = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Int32
  typealias DeliverFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<UInt8>?, UInt) -> Bool
  typealias ReleaseFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
  typealias OpenCallbackFn = @convention(c) (DeliverFn, UnsafeMutableRawPointer?, ReleaseFn?) -> UInt64
  typealias SendFn = @convention(c) (UInt64, UnsafePointer<UInt8>?, UInt) -> Int32
  typealias CloseFn = @convention(c) (UInt64) -> Void
  typealias AdoptFdFn = @convention(c) (Int32) -> UInt64

  private let lock = NSLock()
  private var handle: UnsafeMutableRawPointer?
  private var started = false

  private var fnStart: StartFn?
  private var fnOpenCallback: OpenCallbackFn?
  private var fnSend: SendFn?
  private var fnClose: CloseFn?
  private var fnAdoptFd: AdoptFdFn?

  private init() {}

  func ensureStarted() throws {
    lock.lock()
    defer { lock.unlock() }
    try loadLocked()
    if started { return }
    guard let start = fnStart else {
      throw ConcordBridgeError.symbolMissing("concord_start")
    }
    guard start(nil, nil) == 0 else {
      throw ConcordBridgeError.coreNotRunning
    }
    started = true
  }

  func openCallback(
    deliver: DeliverFn,
    context: UnsafeMutableRawPointer?,
    release: ReleaseFn?
  ) throws -> UInt64 {
    try ensureStarted()
    lock.lock()
    let fn = fnOpenCallback
    lock.unlock()
    guard let open = fn else {
      throw ConcordBridgeError.symbolMissing("concord_open_callback")
    }
    let session = open(deliver, context, release)
    guard session != 0 else {
      throw ConcordBridgeError.coreNotRunning
    }
    return session
  }

  func send(session: UInt64, data: Data) -> Bool {
    lock.lock()
    let fn = fnSend
    lock.unlock()
    guard let sendFn = fn else { return false }
    return data.withUnsafeBytes { rawBuffer -> Bool in
      let ptr = rawBuffer.bindMemory(to: UInt8.self).baseAddress
      return sendFn(session, ptr, UInt(data.count)) != 0
    }
  }

  func close(session: UInt64) {
    guard session != 0 else { return }
    lock.lock()
    let fn = fnClose
    lock.unlock()
    fn?(session)
  }

  func adoptFd(_ fd: Int32) throws -> UInt64 {
    try ensureStarted()
    lock.lock()
    let fn = fnAdoptFd
    lock.unlock()
    guard let adopt = fn else {
      throw ConcordBridgeError.symbolMissing("concord_adopt_fd")
    }
    let handle = adopt(fd)
    guard handle != 0 else {
      throw ConcordBridgeError.coreNotRunning
    }
    return handle
  }

  private func loadLocked() throws {
    if handle != nil { return }
    var candidates: [String] = []
    if let frameworks = Bundle.main.privateFrameworksURL {
      candidates.append(frameworks.appendingPathComponent("Concord.framework/Concord").path)
    }
    let parentFrameworks = Bundle.main.bundleURL
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("Frameworks/Concord.framework/Concord")
      .path
    candidates.append(parentFrameworks)
    candidates.append("@rpath/Concord.framework/Concord")

    var opened: UnsafeMutableRawPointer?
    for path in candidates {
      if let lib = dlopen(path, RTLD_NOW | RTLD_GLOBAL) {
        opened = lib
        break
      }
    }
    let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
    let lookupHandle = opened ?? rtldDefault
    guard let symStart = dlsym(lookupHandle, "concord_start") else {
      let detail = dlerror().map { String(cString: $0) } ?? "unknown error"
      throw ConcordBridgeError.libraryNotFound(detail)
    }
    guard
      let symOpen = dlsym(lookupHandle, "concord_open_callback"),
      let symSend = dlsym(lookupHandle, "concord_send"),
      let symClose = dlsym(lookupHandle, "concord_close"),
      let symAdopt = dlsym(lookupHandle, "concord_adopt_fd")
    else {
      throw ConcordBridgeError.symbolMissing("concord FFI entry point")
    }
    handle = lookupHandle
    fnStart = unsafeBitCast(symStart, to: StartFn.self)
    fnOpenCallback = unsafeBitCast(symOpen, to: OpenCallbackFn.self)
    fnSend = unsafeBitCast(symSend, to: SendFn.self)
    fnClose = unsafeBitCast(symClose, to: CloseFn.self)
    fnAdoptFd = unsafeBitCast(symAdopt, to: AdoptFdFn.self)
  }
}

private final class RpcSessionBox {
  weak var client: ConcordRpcClient?
  init(client: ConcordRpcClient) {
    self.client = client
  }
}

private func concordDeliverFrame(
  context: UnsafeMutableRawPointer?,
  data: UnsafePointer<UInt8>?,
  len: UInt
) -> Bool {
  guard let context else { return false }
  let box = Unmanaged<RpcSessionBox>.fromOpaque(context).takeUnretainedValue()
  guard let client = box.client else { return false }
  let payload = (data != nil && len > 0) ? Data(bytes: data!, count: Int(len)) : Data()
  client.handleIncomingFrame(payload)
  return true
}

private func concordReleaseContext(context: UnsafeMutableRawPointer?) {
  guard let context else { return }
  Unmanaged<RpcSessionBox>.fromOpaque(context).release()
}

final class ConcordRpcClient {
  static let shared = ConcordRpcClient(clientName: "flclash-ios")

  private final class PendingCall {
    let semaphore = DispatchSemaphore(value: 0)
    var result: Result<Any?, Error>?
  }

  private let clientName: String
  private let lock = NSLock()
  private var sessionHandle: UInt64 = 0
  private var nextId: Int64 = 0
  private var pending: [Int64: PendingCall] = [:]

  init(clientName: String) {
    self.clientName = clientName
  }

  func call(_ method: String, params: Any? = nil, timeoutSeconds: TimeInterval = 30) throws -> Any? {
    let session = try ensureSession()
    return try sendRequest(session: session, method: method, params: params, timeoutSeconds: timeoutSeconds)
  }

  func snapshot(_ method: String, params: [String: Any] = [:], timeoutSeconds: TimeInterval = 15) throws -> [String: Any]? {
    let session = try ensureSession()
    var withCredit = params
    withCredit["credit"] = 0
    let id = allocateId()
    let pendingCall = registerPending(id: id)
    defer {
      sendNotification(session: session, method: "$/cancel", params: ["id": id])
    }
    try dispatchEnvelope(session: session, id: id, method: method, params: withCredit)
    return try awaitPending(id: id, call: pendingCall, method: method, timeoutSeconds: timeoutSeconds) as? [String: Any]
  }

  func engineRunning() -> Bool {
    guard let opened = try? snapshot("engine.state"),
      let snap = opened["snapshot"] as? [String: Any],
      let state = snap["state"] as? String
    else {
      return false
    }
    return state == "running"
  }

  func startEngine() throws {
    if !engineRunning() {
      _ = try call("engine.start")
    }
  }

  func stopEngine() {
    if engineRunning() {
      _ = try? call("engine.stop")
    }
  }

  func coreInit(homeDir: String) throws {
    _ = try call("core.init", params: ["home": homeDir, "sdkInt": 0])
  }

  func configApply(params: [String: Any]) throws {
    _ = try call("config.apply", params: params, timeoutSeconds: 60)
  }

  func startTun(
    handle: UInt64,
    mtu: Int,
    addresses: [String],
    dns: [String],
    congestionController: String?
  ) throws {
    var params: [String: Any] = [
      "source": ["kind": "inherited", "handle": handle],
      "mtu": mtu,
      "address": addresses,
      "dns": dns,
    ]
    if let cc = congestionController, !cc.isEmpty {
      params["congestionController"] = cc
    }
    _ = try call("tun.start", params: params)
  }

  func stopTun() {
    _ = try? call("tun.stop", timeoutSeconds: 10)
  }

  func resetNetwork() {
    _ = try? call("network.update", params: ["interfaceChanged": true], timeoutSeconds: 5)
  }

  func releaseMemory() {
    _ = try? call("core.releaseMemory", timeoutSeconds: 5)
  }

  func close() {
    lock.lock()
    let handle = sessionHandle
    sessionHandle = 0
    let entries = pending
    pending.removeAll()
    lock.unlock()
    if handle != 0 {
      ConcordLibrary.shared.close(session: handle)
    }
    for call in entries.values {
      call.result = .failure(ConcordBridgeError.coreNotRunning)
      call.semaphore.signal()
    }
  }

  fileprivate func handleIncomingFrame(_ data: Data) {
    guard
      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let idNum = obj["id"] as? NSNumber
    else {
      return
    }
    let id = idNum.int64Value
    lock.lock()
    let call = pending.removeValue(forKey: id)
    lock.unlock()
    guard let call else { return }
    if let err = obj["error"] as? [String: Any] {
      let dataObj = err["data"] as? [String: Any]
      let issues = dataObj?["issues"] as? [[String: Any]]
      let message =
        (issues?.first?["message"] as? String)
        ?? (err["message"] as? String)
        ?? "Core RPC error"
      call.result = .failure(ConcordBridgeError.rpcError(message))
    } else {
      call.result = .success(obj["result"])
    }
    call.semaphore.signal()
  }

  private func ensureSession() throws -> UInt64 {
    lock.lock()
    if sessionHandle != 0 {
      let existing = sessionHandle
      lock.unlock()
      return existing
    }
    lock.unlock()

    try ConcordLibrary.shared.ensureStarted()
    let box = RpcSessionBox(client: self)
    let ctx = Unmanaged.passRetained(box).toOpaque()
    let opened = try ConcordLibrary.shared.openCallback(
      deliver: concordDeliverFrame,
      context: ctx,
      release: concordReleaseContext
    )

    let greeting: [String: Any] = [
      "protocol": ["min": 1, "max": 1],
      "client": ["name": clientName, "version": "0.0.1"],
    ]
    do {
      _ = try sendRequest(session: opened, method: "core.hello", params: greeting, timeoutSeconds: 15)
    } catch {
      ConcordLibrary.shared.close(session: opened)
      throw error
    }

    lock.lock()
    if sessionHandle == 0 {
      sessionHandle = opened
      lock.unlock()
      return opened
    }
    let winner = sessionHandle
    lock.unlock()
    ConcordLibrary.shared.close(session: opened)
    return winner
  }

  private func allocateId() -> Int64 {
    lock.lock()
    nextId += 1
    let id = nextId
    lock.unlock()
    return id
  }

  private func registerPending(id: Int64) -> PendingCall {
    let call = PendingCall()
    lock.lock()
    pending[id] = call
    lock.unlock()
    return call
  }

  private func sendRequest(
    session: UInt64,
    method: String,
    params: Any?,
    timeoutSeconds: TimeInterval
  ) throws -> Any? {
    let id = allocateId()
    let call = registerPending(id: id)
    try dispatchEnvelope(session: session, id: id, method: method, params: params)
    return try awaitPending(id: id, call: call, method: method, timeoutSeconds: timeoutSeconds)
  }

  private func dispatchEnvelope(session: UInt64, id: Int64, method: String, params: Any?) throws {
    var payload: [String: Any] = [
      "jsonrpc": "2.0",
      "id": id,
      "method": method,
    ]
    if let params {
      payload["params"] = params
    }
    let bytes = try JSONSerialization.data(withJSONObject: payload)
    if !ConcordLibrary.shared.send(session: session, data: bytes) {
      lock.lock()
      pending.removeValue(forKey: id)
      if sessionHandle == session {
        sessionHandle = 0
      }
      lock.unlock()
      ConcordLibrary.shared.close(session: session)
      throw ConcordBridgeError.coreNotRunning
    }
  }

  private func sendNotification(session: UInt64, method: String, params: [String: Any]) {
    let payload: [String: Any] = [
      "jsonrpc": "2.0",
      "method": method,
      "params": params,
    ]
    if let bytes = try? JSONSerialization.data(withJSONObject: payload) {
      _ = ConcordLibrary.shared.send(session: session, data: bytes)
    }
  }

  private func awaitPending(
    id: Int64,
    call: PendingCall,
    method: String,
    timeoutSeconds: TimeInterval
  ) throws -> Any? {
    let wait = call.semaphore.wait(timeout: .now() + timeoutSeconds)
    if wait == .timedOut {
      lock.lock()
      pending.removeValue(forKey: id)
      lock.unlock()
      throw ConcordBridgeError.timeout(method)
    }
    switch call.result {
    case .success(let value): return value
    case .failure(let error): throw error
    case .none: throw ConcordBridgeError.timeout(method)
    }
  }
}

enum ConcordAppGroup {
  static var identifier: String {
    if let configured = Bundle.main.object(forInfoDictionaryKey: "FlClashAppGroup") as? String,
      !configured.isEmpty
    {
      return configured
    }
    return "group.com.follow.clash"
  }

  static var containerURL: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
  }
}
