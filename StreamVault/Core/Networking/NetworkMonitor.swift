import Foundation
import Network

public enum NetworkTier: String, Sendable {
    case offline = "Offline"
    case constrained = "Low Data"
    case cellular = "Cellular"
    case wifi = "Wi-Fi"

    /// Conservative sustained bandwidth estimate (bps) used alongside real AVPlayer observed bitrate.
    public var baselineBitrateBps: Double {
        switch self {
        case .offline: return 0
        case .constrained: return 1_200_000
        case .cellular: return 8_500_000
        case .wifi: return 32_000_000
        }
    }
}

/// Lightweight NWPathMonitor wrapper that tracks reachability, expensive/constrained interfaces,
/// and informs VideoQualityEngine for buffer-safe adaptive streaming.
@MainActor
@Observable
public final class NetworkMonitor {
    public private(set) var isConnected: Bool = true
    public private(set) var isExpensive: Bool = false
    public private(set) var isConstrained: Bool = false
    public private(set) var tier: NetworkTier = .wifi

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "org.streamvault.network.monitor", qos: .utility)

    public init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let expensive = path.isExpensive
            let constrained = path.isConstrained
            let resolvedTier: NetworkTier
            if !connected {
                resolvedTier = .offline
            } else if constrained {
                resolvedTier = .constrained
            } else if path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet) {
                resolvedTier = .wifi
            } else {
                resolvedTier = .cellular
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isConnected = connected
                self.isExpensive = expensive
                self.isConstrained = constrained
                self.tier = resolvedTier
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}
