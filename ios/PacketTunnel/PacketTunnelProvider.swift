import Darwin
import Foundation
import Network
import NetworkExtension

private let utunSysProtoControl: Int32 = 2
private let utunOptIfname: Int32 = 2
private let defaultIpv4Address = "198.18.0.1"
private let defaultIpv4Mask = "255.255.255.252"
private let defaultIpv4Cidr = "198.18.0.1/30"
private let defaultIpv6Address = "fdfe:dcba:9876::1"
private let defaultIpv6Prefix: NSNumber = 126
private let defaultIpv6Cidr = "fdfe:dcba:9876::1/126"
private let defaultDnsV4 = "198.18.0.2"
private let defaultDnsV6 = "fdfe:dcba:9876::2"
private let defaultIosMtu = 4064

final class PacketTunnelProvider: NEPacketTunnelProvider {
  private let rpc = ConcordRpcClient(clientName: "flclash-ios-tunnel")
  private let workerQueue = DispatchQueue(label: "com.follow.clash.tunnel.worker")
  private var pathMonitor: NWPathMonitor?
  private var lastPathSignature: String?

  override func startTunnel(
    options: [String: NSObject]?,
    completionHandler: @escaping (Error?) -> Void
  ) {
    workerQueue.async {
      guard let groupDir = ConcordAppGroup.containerURL else {
        completionHandler(ConcordBridgeError.rpcError("App Group container unavailable"))
        return
      }
      let state = self.loadSharedState(from: groupDir)
      let vpnOptions = state["vpnOptions"] as? [String: Any] ?? [:]
      let setupParams = state["setupParams"] as? [String: Any] ?? [:]
      let settings = self.buildNetworkSettings(vpnOptions: vpnOptions)

      self.setTunnelNetworkSettings(settings) { settingsError in
        if let settingsError {
          completionHandler(settingsError)
          return
        }
        self.workerQueue.async {
          do {
            try ConcordLibrary.shared.ensureStarted()
            try self.rpc.coreInit(homeDir: groupDir.path)
            if !setupParams.isEmpty {
              try self.rpc.configApply(params: setupParams)
            }
            guard let rawFd = self.resolveTunnelFileDescriptor() else {
              throw ConcordBridgeError.rpcError("Unable to locate utun file descriptor")
            }
            let dupFd = dup(rawFd)
            guard dupFd >= 0 else {
              throw ConcordBridgeError.rpcError("Unable to duplicate utun file descriptor")
            }
            let handle = try ConcordLibrary.shared.adoptFd(dupFd)
            let ipv6 = (vpnOptions["ipv6"] as? Bool) ?? false
            let dnsHijacking = (vpnOptions["dnsHijacking"] as? Bool) ?? true
            let mtu = self.effectiveMtu(from: vpnOptions)
            let addresses = ipv6 ? [defaultIpv4Cidr, defaultIpv6Cidr] : [defaultIpv4Cidr]
            let dns = dnsHijacking
              ? ["0.0.0.0"]
              : (ipv6 ? [defaultDnsV4, defaultDnsV6] : [defaultDnsV4])
            let cc = vpnOptions["congestionController"] as? String
            try self.rpc.startTun(
              handle: handle,
              mtu: mtu,
              addresses: addresses,
              dns: dns,
              congestionController: cc
            )
            try self.rpc.startEngine()
            self.startPathMonitor()
            completionHandler(nil)
          } catch {
            self.rpc.stopTun()
            self.rpc.stopEngine()
            completionHandler(error)
          }
        }
      }
    }
  }

  override func stopTunnel(
    with reason: NEProviderStopReason,
    completionHandler: @escaping () -> Void
  ) {
    workerQueue.async {
      self.pathMonitor?.cancel()
      self.pathMonitor = nil
      self.rpc.stopTun()
      self.rpc.stopEngine()
      self.rpc.close()
      completionHandler()
    }
  }

  override func handleAppMessage(
    _ messageData: Data,
    completionHandler: ((Data?) -> Void)?
  ) {
    let command = String(data: messageData, encoding: .utf8)
    guard command == "reload" else {
      completionHandler?(nil)
      return
    }
    workerQueue.async {
      guard let groupDir = ConcordAppGroup.containerURL else {
        completionHandler?(nil)
        return
      }
      let state = self.loadSharedState(from: groupDir)
      if let setupParams = state["setupParams"] as? [String: Any], !setupParams.isEmpty {
        try? self.rpc.configApply(params: setupParams)
      }
      completionHandler?("ok".data(using: .utf8))
    }
  }

  private func loadSharedState(from groupDir: URL) -> [String: Any] {
    let file = groupDir.appendingPathComponent("shared_state.json")
    guard
      let data = try? Data(contentsOf: file),
      let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      return [:]
    }
    return decoded
  }

  private func effectiveMtu(from vpnOptions: [String: Any]) -> Int {
    let requested = (vpnOptions["mtu"] as? NSNumber)?.intValue ?? 0
    if requested >= 1280 {
      return min(requested, 9000)
    }
    return defaultIosMtu
  }

  private func buildNetworkSettings(vpnOptions: [String: Any]) -> NEPacketTunnelNetworkSettings {
    let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: defaultDnsV4)
    settings.mtu = NSNumber(value: effectiveMtu(from: vpnOptions))

    let ipv6 = (vpnOptions["ipv6"] as? Bool) ?? false
    let routes = (vpnOptions["routes"] as? [String]) ?? []

    let ipv4Settings = NEIPv4Settings(
      addresses: [defaultIpv4Address],
      subnetMasks: [defaultIpv4Mask]
    )
    let v4Routes = parseIpv4Routes(routes)
    ipv4Settings.includedRoutes = v4Routes.isEmpty ? [NEIPv4Route.default()] : v4Routes
    settings.ipv4Settings = ipv4Settings

    if ipv6 {
      let ipv6Settings = NEIPv6Settings(
        addresses: [defaultIpv6Address],
        networkPrefixLengths: [defaultIpv6Prefix]
      )
      let v6Routes = parseIpv6Routes(routes)
      ipv6Settings.includedRoutes = v6Routes.isEmpty ? [NEIPv6Route.default()] : v6Routes
      settings.ipv6Settings = ipv6Settings
    }

    let dnsServers = ipv6 ? [defaultDnsV4, defaultDnsV6] : [defaultDnsV4]
    let dnsSettings = NEDNSSettings(servers: dnsServers)
    dnsSettings.matchDomains = [""]
    settings.dnsSettings = dnsSettings

    let systemProxy = (vpnOptions["systemProxy"] as? Bool) ?? false
    let port = (vpnOptions["port"] as? NSNumber)?.intValue ?? 0
    if systemProxy && port > 0 {
      let proxySettings = NEProxySettings()
      let server = NEProxyServer(address: "127.0.0.1", port: port)
      proxySettings.httpEnabled = true
      proxySettings.httpServer = server
      proxySettings.httpsEnabled = true
      proxySettings.httpsServer = server
      proxySettings.excludeSimpleHostnames = true
      if let bypass = vpnOptions["bypassDomain"] as? [String], !bypass.isEmpty {
        proxySettings.exceptionList = bypass
      }
      settings.proxySettings = proxySettings
    }

    return settings
  }

  private func parseIpv4Routes(_ cidrs: [String]) -> [NEIPv4Route] {
    var result: [NEIPv4Route] = []
    for raw in cidrs {
      let parts = raw.split(separator: "/", maxSplits: 1)
      guard parts.count == 2,
        !parts[0].contains(":"),
        let prefix = Int(parts[1]),
        prefix >= 0 && prefix <= 32
      else {
        continue
      }
      let maskInt: UInt32 = prefix == 0 ? 0 : (~UInt32(0) << (32 - prefix))
      let mask = "\((maskInt >> 24) & 0xff).\((maskInt >> 16) & 0xff).\((maskInt >> 8) & 0xff).\(maskInt & 0xff)"
      result.append(NEIPv4Route(destinationAddress: String(parts[0]), subnetMask: mask))
    }
    return result
  }

  private func parseIpv6Routes(_ cidrs: [String]) -> [NEIPv6Route] {
    var result: [NEIPv6Route] = []
    for raw in cidrs {
      let parts = raw.split(separator: "/", maxSplits: 1)
      guard parts.count == 2,
        parts[0].contains(":"),
        let prefix = Int(parts[1]),
        prefix >= 0 && prefix <= 128
      else {
        continue
      }
      result.append(
        NEIPv6Route(
          destinationAddress: String(parts[0]),
          networkPrefixLength: NSNumber(value: prefix)
        )
      )
    }
    return result
  }

  private func resolveTunnelFileDescriptor() -> Int32? {
    if let fd = packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32, fd >= 0 {
      return fd
    }
    var buf = [CChar](repeating: 0, count: Int(IFNAMSIZ))
    for fd: Int32 in 0..<1024 {
      var len = socklen_t(buf.count)
      if getsockopt(fd, utunSysProtoControl, utunOptIfname, &buf, &len) == 0 {
        let name = String(cString: buf)
        if name.hasPrefix("utun") {
          return fd
        }
      }
    }
    return nil
  }

  private func startPathMonitor() {
    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { [weak self] path in
      guard let self else { return }
      let signature = "\(path.status)-\(path.availableInterfaces.map(\.name).joined(separator: ","))"
      if self.lastPathSignature != nil && self.lastPathSignature != signature {
        self.rpc.resetNetwork()
      }
      self.lastPathSignature = signature
    }
    monitor.start(queue: workerQueue)
    pathMonitor = monitor
  }
}
