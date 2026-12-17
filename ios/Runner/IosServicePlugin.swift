import Flutter
import Foundation
import Network
import NetworkExtension
import UIKit

final class IosServicePlugin: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate, FlutterStreamHandler {
  static let shared = IosServicePlugin()

  static func register(with registrar: FlutterPluginRegistrar) {
    shared.attach(with: registrar)
  }

  private let packageName = "com.follow.clash"
  private let queue = DispatchQueue(label: "com.follow.clash.ios.service")
  private let workerQueue = DispatchQueue(label: "com.follow.clash.ios.worker", qos: .userInitiated)

  private var serviceChannel: FlutterMethodChannel?
  private var observationChannel: FlutterEventChannel?
  private var linkChannel: FlutterMethodChannel?

  private var eventSink: FlutterEventSink?
  private var listenerId: Int?

  private var pendingLinks: [String] = []
  private var linksTaken = false

  private var dartSession: UInt64 = 0
  private var seq: Int64 = 0
  private var intent: Int64 = 0
  private var seen: Int = 0
  private var wanted = false
  private var paused = false
  private var settled = true
  private var owner: Int?
  private var failure: String?
  private var failedOperation: Int?
  private var failedControl: Int?

  private var runGeneration: Int = 1
  private var runSerial: Int = 0
  private var activeRun: (generation: Int, serial: Int)?
  private var activeOptions: [String: Any]?
  private var activeStartedAtMs: Int64?
  private var usingPacketTunnel = false

  private var syncedState: [String: Any] = [:]
  private var tunnelManager: NETunnelProviderManager?
  private var pathMonitor: NWPathMonitor?
  private var lastPathSignature: String?

  private override init() {
    super.init()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleVpnStatusChanged(_:)),
      name: .NEVPNStatusDidChange,
      object: nil
    )
  }

  private func attach(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()
    let service = FlutterMethodChannel(name: "\(packageName)/service", binaryMessenger: messenger)
    service.setMethodCallHandler { [weak self] call, result in
      self?.handleServiceCall(call, result: result)
    }
    serviceChannel = service

    let observations = FlutterEventChannel(
      name: "\(packageName)/service/observation",
      binaryMessenger: messenger
    )
    observations.setStreamHandler(self)
    observationChannel = observations

    let links = FlutterMethodChannel(name: "\(packageName)/link", binaryMessenger: messenger)
    links.setMethodCallHandler { [weak self] call, result in
      self?.handleLinkCall(call, result: result)
    }
    linkChannel = links

    registrar.addApplicationDelegate(self)
    registrar.addSceneDelegate(self)
  }

  func application(
    _ application: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    handleIncomingUrl(url)
    return true
  }

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let contexts = connectionOptions?.urlContexts, !contexts.isEmpty else {
      return false
    }
    for context in contexts {
      handleIncomingUrl(context.url)
    }
    return true
  }

  func scene(
    _ scene: UIScene,
    openURLContexts URLContexts: Set<UIOpenURLContext>
  ) -> Bool {
    guard !URLContexts.isEmpty else { return false }
    for context in URLContexts {
      handleIncomingUrl(context.url)
    }
    return true
  }

  func handleIncomingUrl(_ url: URL) {
    let raw = url.absoluteString
    guard !raw.isEmpty else { return }
    DispatchQueue.main.async {
      if !self.linksTaken {
        self.pendingLinks.append(raw)
        return
      }
      self.linkChannel?.invokeMethod("link", arguments: raw)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    queue.async {
      self.listenerId = (arguments as? NSNumber)?.intValue
      self.eventSink = events
      self.publishLocked()
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    queue.async {
      let id = (arguments as? NSNumber)?.intValue
      if id == nil || id == self.listenerId {
        self.listenerId = nil
        self.eventSink = nil
      }
    }
    return nil
  }

  private func handleLinkCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "takeLinks" {
      linksTaken = true
      let links = pendingLinks
      pendingLinks.removeAll()
      result(links)
    } else {
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleServiceCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let revision = (args?["revision"] as? NSNumber)?.intValue

    queue.async {
      if let rev = revision, rev > self.seen {
        self.seen = rev
      }

      switch call.method {
      case "init":
        self.handleInit(result: result)
      case "session":
        let handle = (call.arguments as? NSNumber)?.uint64Value ?? 0
        self.dartSession = handle
        self.replyMain(result, nil)
      case "syncState":
        self.handleSyncState(call.arguments as? String, result: result)
      case "restore":
        let rev = revision ?? 0
        let autoRun = (args?["autoRun"] as? Bool) == true
        self.handleRestore(revision: rev, autoRun: autoRun, result: result)
      case "claim":
        let rev = revision ?? 0
        self.claimStartLocked(revision: rev)
        self.replyMain(result, Int64(0))
      case "take":
        self.publishLocked()
        self.replyMain(result, nil)
      case "start":
        let rev = revision ?? 0
        self.handleStart(revision: rev, result: result)
      case "cancel":
        let rev = revision ?? 0
        if self.owner == rev && self.activeRun == nil {
          self.wanted = false
          self.paused = false
          self.settled = true
          self.owner = nil
          self.intent += 1
        }
        self.publishLocked()
        self.replyMain(result, nil)
      case "stop":
        self.handleStop(expected: nil, result: result)
      case "rollback":
        let expected = (args?["expected"] as? NSNumber)?.intValue
        self.handleStop(expected: expected, result: result)
      case "pause":
        let rev = revision ?? 0
        let expected = (args?["expected"] as? NSNumber)?.intValue
        self.handlePause(revision: rev, expected: expected, result: result)
      case "resume":
        let rev = revision ?? 0
        let expected = (args?["expected"] as? NSNumber)?.intValue
        self.handleResume(revision: rev, expected: expected, result: result)
      case "restart":
        let rev = revision ?? 0
        let expected = (args?["expected"] as? NSNumber)?.intValue
        let generation = (args?["generation"] as? NSNumber)?.intValue
        let serial = (args?["serial"] as? NSNumber)?.intValue
        self.handleRestart(
          revision: rev,
          expected: expected,
          generation: generation,
          serial: serial,
          result: result
        )
      case "setUsageRecording", "collectUsage", "dropUsage", "clearUsage":
        self.replyMain(result, nil)
      case "listUsage":
        self.replyMain(result, [String]())
      case "readUsage":
        self.replyMain(result, "")
      default:
        self.replyMain(result, FlutterMethodNotImplemented)
      }
    }
  }

  private func handleInit(result: @escaping FlutterResult) {
    startNetworkMonitorIfNeeded()
    workerQueue.async {
      do {
        try ConcordLibrary.shared.ensureStarted()
        self.replyMain(result, "")
      } catch {
        self.replyMain(result, error.localizedDescription)
      }
    }
  }

  private func handleSyncState(_ raw: String?, result: @escaping FlutterResult) {
    guard
      let raw,
      let data = raw.data(using: .utf8),
      let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      replyMain(result, "Invalid shared state")
      return
    }
    syncedState = decoded
    let stateSnapshot = decoded
    let reloadTunnel = usingPacketTunnel && activeRun != nil
    let manager = tunnelManager
    workerQueue.async {
      self.mirrorWorkspaceToAppGroup(sharedState: stateSnapshot)
      if reloadTunnel,
        let session = manager?.connection as? NETunnelProviderSession,
        session.status == .connected,
        let msg = "reload".data(using: .utf8)
      {
        try? session.sendProviderMessage(msg) { _ in }
      }
      self.replyMain(result, "")
    }
  }

  private func handleRestore(revision: Int, autoRun: Bool, result: @escaping FlutterResult) {
    if let startedAt = activeStartedAtMs, activeRun != nil {
      owner = revision
      wanted = true
      paused = false
      settled = true
      publishLocked()
      replyMain(result, startedAt)
      return
    }
    if hasPacketTunnelExtension() {
      NETunnelProviderManager.loadAllFromPreferences { managers, _ in
        self.queue.async {
          if let existing = self.findManager(in: managers),
            existing.connection.status == .connected
          {
            self.tunnelManager = existing
            self.usingPacketTunnel = true
            self.runSerial += 1
            let startedAt = Int64((existing.connection.connectedDate ?? Date()).timeIntervalSince1970 * 1000)
            self.activeRun = (self.runGeneration, self.runSerial)
            self.activeOptions = self.effectiveVpnOptions()
            self.activeStartedAtMs = startedAt
            self.wanted = true
            self.paused = false
            self.settled = true
            self.owner = revision
            self.intent += 1
            self.publishLocked()
            self.replyMain(result, startedAt)
            return
          }
          if autoRun {
            self.claimStartLocked(revision: revision)
            self.replyMain(result, Int64(0))
          } else {
            self.publishLocked()
            self.replyMain(result, nil)
          }
        }
      }
      return
    }
    if autoRun {
      claimStartLocked(revision: revision)
      replyMain(result, Int64(0))
    } else {
      publishLocked()
      replyMain(result, nil)
    }
  }

  private func claimStartLocked(revision: Int) {
    wanted = true
    paused = false
    owner = revision
    failure = nil
    failedOperation = nil
    failedControl = nil
    intent += 1
    settled = activeRun != nil
    publishLocked()
  }

  private func handleStart(revision: Int, result: @escaping FlutterResult) {
    guard owner == revision, wanted, !paused else {
      publishLocked()
      replyMain(result, nil)
      return
    }
    let options = effectiveVpnOptions()
    let vpnRequested = (options["enable"] as? Bool) ?? true
    let expectedIntent = intent
    settled = false
    publishLocked()

    if vpnRequested && hasPacketTunnelExtension() {
      startPacketTunnel(
        revision: revision,
        expectedIntent: expectedIntent,
        options: options,
        result: result
      )
    } else {
      startInProcessEngine(
        revision: revision,
        expectedIntent: expectedIntent,
        options: options,
        result: result
      )
    }
  }

  private func startInProcessEngine(
    revision: Int,
    expectedIntent: Int64,
    options: [String: Any],
    result: @escaping FlutterResult
  ) {
    workerQueue.async {
      do {
        try ConcordRpcClient.shared.startEngine()
        self.queue.async {
          guard self.intent == expectedIntent, self.wanted, !self.paused else {
            self.publishLocked()
            self.replyMain(result, nil)
            return
          }
          self.usingPacketTunnel = false
          self.runSerial += 1
          self.activeRun = (self.runGeneration, self.runSerial)
          self.activeOptions = options
          self.activeStartedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
          self.settled = true
          self.failure = nil
          self.failedOperation = nil
          self.failedControl = nil
          self.publishLocked()
          self.replyMain(result, nil)
        }
      } catch {
        self.queue.async {
          self.failStartLocked(
            revision: revision,
            expectedIntent: expectedIntent,
            code: "service"
          )
          self.replyMain(result, nil)
        }
      }
    }
  }

  private func startPacketTunnel(
    revision: Int,
    expectedIntent: Int64,
    options: [String: Any],
    result: @escaping FlutterResult
  ) {
    let stateSnapshot = syncedState
    workerQueue.async {
      self.mirrorWorkspaceToAppGroup(sharedState: stateSnapshot)
      NETunnelProviderManager.loadAllFromPreferences { managers, loadError in
        if loadError != nil {
          self.queue.async {
            self.failStartLocked(
              revision: revision,
              expectedIntent: expectedIntent,
              code: "vpn_permission"
            )
            self.replyMain(result, nil)
          }
          return
        }
        let manager = self.findManager(in: managers) ?? NETunnelProviderManager()
        let proto = (manager.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
        proto.providerBundleIdentifier = self.packetTunnelBundleId()
        proto.serverAddress = "FlClash"
        manager.protocolConfiguration = proto
        manager.localizedDescription = "FlClash"
        manager.isEnabled = true

        manager.saveToPreferences { saveError in
          if saveError != nil {
            self.queue.async {
              self.failStartLocked(
                revision: revision,
                expectedIntent: expectedIntent,
                code: "vpn_permission"
              )
              self.replyMain(result, nil)
            }
            return
          }
          manager.loadFromPreferences { reloadError in
            if reloadError != nil {
              self.queue.async {
                self.failStartLocked(
                  revision: revision,
                  expectedIntent: expectedIntent,
                  code: "service"
                )
                self.replyMain(result, nil)
              }
              return
            }
            do {
              try (manager.connection as? NETunnelProviderSession)?.startVPNTunnel(options: nil)
              self.queue.async {
                guard self.intent == expectedIntent, self.wanted, !self.paused else {
                  manager.connection.stopVPNTunnel()
                  self.publishLocked()
                  self.replyMain(result, nil)
                  return
                }
                self.tunnelManager = manager
                self.usingPacketTunnel = true
                self.runSerial += 1
                self.activeRun = (self.runGeneration, self.runSerial)
                self.activeOptions = options
                self.activeStartedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
                self.settled = true
                self.failure = nil
                self.failedOperation = nil
                self.failedControl = nil
                self.publishLocked()
                self.replyMain(result, nil)
              }
            } catch {
              self.queue.async {
                self.failStartLocked(
                  revision: revision,
                  expectedIntent: expectedIntent,
                  code: "service"
                )
                self.replyMain(result, nil)
              }
            }
          }
        }
      }
    }
  }

  private func failStartLocked(revision: Int, expectedIntent: Int64, code: String) {
    guard intent == expectedIntent else {
      publishLocked()
      return
    }
    activeRun = nil
    activeOptions = nil
    activeStartedAtMs = nil
    usingPacketTunnel = false
    wanted = false
    paused = false
    settled = true
    failure = code
    failedOperation = revision
    failedControl = owner ?? revision
    intent += 1
    publishLocked()
    notifyStopped(revision: revision, control: failedControl)
  }

  private func handleStop(expected: Int?, result: @escaping FlutterResult) {
    if let expected, owner != expected {
      publishLocked()
      replyMain(result, nil)
      return
    }
    wanted = false
    paused = false
    failure = nil
    failedOperation = nil
    failedControl = nil
    intent += 1
    let wasTunnel = usingPacketTunnel
    let manager = tunnelManager
    activeRun = nil
    activeOptions = nil
    activeStartedAtMs = nil
    usingPacketTunnel = false
    settled = false
    publishLocked()

    workerQueue.async {
      if wasTunnel {
        manager?.connection.stopVPNTunnel()
      } else {
        ConcordRpcClient.shared.stopEngine()
      }
      self.queue.async {
        if !self.wanted {
          self.settled = true
        }
        self.publishLocked()
        self.replyMain(result, Int64(0))
      }
    }
  }

  private func handlePause(revision: Int, expected: Int?, result: @escaping FlutterResult) {
    if let expected, owner != expected {
      publishLocked()
      replyMain(result, nil)
      return
    }
    owner = revision
    wanted = true
    paused = true
    intent += 1
    let wasTunnel = usingPacketTunnel
    let manager = tunnelManager
    activeRun = nil
    activeOptions = nil
    activeStartedAtMs = nil
    usingPacketTunnel = false
    settled = true
    publishLocked()

    workerQueue.async {
      if wasTunnel {
        manager?.connection.stopVPNTunnel()
      } else {
        ConcordRpcClient.shared.stopEngine()
      }
      self.replyMain(result, Int64(0))
    }
  }

  private func handleResume(revision: Int, expected: Int?, result: @escaping FlutterResult) {
    if let expected, owner != expected {
      publishLocked()
      replyMain(result, nil)
      return
    }
    owner = revision
    wanted = true
    paused = false
    settled = false
    intent += 1
    publishLocked()
    replyMain(result, Int64(0))
  }

  private func handleRestart(
    revision: Int,
    expected: Int?,
    generation: Int?,
    serial: Int?,
    result: @escaping FlutterResult
  ) {
    guard
      let expected,
      owner == expected,
      let current = activeRun,
      current.generation == generation,
      current.serial == serial
    else {
      publishLocked()
      replyMain(result, nil)
      return
    }
    let options = effectiveVpnOptions()
    let expectedIntent = intent + 1
    intent = expectedIntent
    settled = false
    let wasTunnel = usingPacketTunnel
    let manager = tunnelManager
    activeRun = nil
    activeOptions = nil
    activeStartedAtMs = nil
    publishLocked()

    workerQueue.async {
      if wasTunnel {
        manager?.connection.stopVPNTunnel()
      } else {
        ConcordRpcClient.shared.stopEngine()
      }
      self.queue.async {
        guard self.intent == expectedIntent, self.wanted, !self.paused else {
          self.publishLocked()
          self.replyMain(result, nil)
          return
        }
        let vpnRequested = (options["enable"] as? Bool) ?? true
        let completion: FlutterResult = { _ in
          self.queue.async {
            let ok = self.activeRun != nil
            self.replyMain(result, ok ? Int64(0) : nil)
          }
        }
        if vpnRequested && self.hasPacketTunnelExtension() {
          self.startPacketTunnel(
            revision: revision,
            expectedIntent: expectedIntent,
            options: options,
            result: completion
          )
        } else {
          self.startInProcessEngine(
            revision: revision,
            expectedIntent: expectedIntent,
            options: options,
            result: completion
          )
        }
      }
    }
  }

  @objc private func handleVpnStatusChanged(_ notification: Notification) {
    guard let connection = notification.object as? NEVPNConnection else { return }
    queue.async {
      guard self.usingPacketTunnel, self.tunnelManager?.connection === connection else { return }
      if connection.status == .disconnected || connection.status == .invalid {
        guard self.activeRun != nil else { return }
        let stoppedControl = self.owner
        self.activeRun = nil
        self.activeOptions = nil
        self.activeStartedAtMs = nil
        self.usingPacketTunnel = false
        self.wanted = false
        self.paused = false
        self.settled = true
        self.intent += 1
        self.publishLocked()
        if let rev = stoppedControl {
          self.notifyStopped(revision: rev, control: stoppedControl)
        }
      }
    }
  }

  private func publishLocked() {
    guard let sink = eventSink, let listener = listenerId else { return }
    seq += 1

    var snapshot: [String: Any] = [
      "seq": seq,
      "intent": intent,
      "wanted": wanted,
      "paused": paused,
      "settled": settled,
      "owner": owner.map { $0 as Any } ?? NSNull(),
      "failure": failure.map { $0 as Any } ?? NSNull(),
      "failedControl": failedControl.map { $0 as Any } ?? NSNull(),
      "failedOperation": failedOperation.map { $0 as Any } ?? NSNull(),
      "run": NSNull(),
      "actual": NSNull(),
    ]
    if let run = activeRun, let options = activeOptions, let startedAt = activeStartedAtMs {
      snapshot["run"] = ["generation": run.generation, "serial": run.serial]
      snapshot["actual"] = ["options": options, "startedAt": startedAt]
    }
    guard
      let jsonData = try? JSONSerialization.data(withJSONObject: snapshot),
      let jsonString = String(data: jsonData, encoding: .utf8)
    else {
      return
    }
    let event: [String: Any] = [
      "listener": listener,
      "seen": seen,
      "snapshot": jsonString,
    ]
    DispatchQueue.main.async {
      sink(event)
    }
  }

  private func notifyStopped(revision: Int, control: Int?) {
    var payload: [String: Any] = ["revision": revision]
    if let control {
      payload["control"] = control
    }
    DispatchQueue.main.async {
      self.serviceChannel?.invokeMethod("stopped", arguments: payload)
    }
  }

  private func effectiveVpnOptions() -> [String: Any] {
    if let options = syncedState["vpnOptions"] as? [String: Any] {
      return options
    }
    return [
      "enable": true,
      "port": 7890,
      "ipv6": false,
      "dnsHijacking": true,
      "accessControlProps": [
        "enable": false,
        "mode": "rejectSelected",
        "acceptList": [String](),
        "rejectList": [String](),
      ],
      "allowBypass": true,
      "systemProxy": true,
      "bypassDomain": [String](),
      "routes": [String](),
      "mtu": 4064,
      "congestionController": "",
    ]
  }

  private func packetTunnelBundleId() -> String {
    let base = Bundle.main.bundleIdentifier ?? packageName
    return "\(base).PacketTunnel"
  }

  private func hasPacketTunnelExtension() -> Bool {
    guard let plugInsURL = Bundle.main.builtInPlugInsURL else { return false }
    let appex = plugInsURL.appendingPathComponent("PacketTunnel.appex")
    return FileManager.default.fileExists(atPath: appex.path)
  }

  private func findManager(in managers: [NETunnelProviderManager]?) -> NETunnelProviderManager? {
    let targetId = packetTunnelBundleId()
    return managers?.first { manager in
      (manager.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == targetId
    }
  }

  private func mirrorWorkspaceToAppGroup(sharedState: [String: Any]) {
    guard let groupDir = ConcordAppGroup.containerURL else { return }
    let fm = FileManager.default
    guard let supportDir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      return
    }
    let files = ["config.yaml", "GEOIP.metadb", "ASN.mmdb", "GEOSITE.dat"]
    for name in files {
      let src = supportDir.appendingPathComponent(name)
      let dst = groupDir.appendingPathComponent(name)
      if fm.fileExists(atPath: src.path) {
        try? fm.removeItem(at: dst)
        try? fm.copyItem(at: src, to: dst)
      }
    }
    let providersSrc = supportDir.appendingPathComponent("providers")
    let providersDst = groupDir.appendingPathComponent("providers")
    if fm.fileExists(atPath: providersSrc.path) {
      try? fm.removeItem(at: providersDst)
      try? fm.copyItem(at: providersSrc, to: providersDst)
    }
    if let data = try? JSONSerialization.data(withJSONObject: sharedState) {
      let target = groupDir.appendingPathComponent("shared_state.json")
      try? data.write(to: target, options: .atomic)
    }
  }

  private func startNetworkMonitorIfNeeded() {
    guard pathMonitor == nil else { return }
    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { [weak self] path in
      guard let self else { return }
      let signature = "\(path.status)-\(path.availableInterfaces.map(\.name).joined(separator: ","))"
      if self.lastPathSignature != nil && self.lastPathSignature != signature {
        self.workerQueue.async {
          ConcordRpcClient.shared.resetNetwork()
        }
      }
      self.lastPathSignature = signature
    }
    monitor.start(queue: workerQueue)
    pathMonitor = monitor
  }

  private func replyMain(_ result: @escaping FlutterResult, _ value: Any?) {
    DispatchQueue.main.async {
      result(value)
    }
  }
}
