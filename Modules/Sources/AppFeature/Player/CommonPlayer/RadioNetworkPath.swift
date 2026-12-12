import Foundation
import Network

/// Passive path observation only. The stream's lifetime is one active radio session.
enum RadioNetworkPath {
    static func availability() -> AsyncStream<Bool> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                continuation.yield(path.status != .unsatisfied)
            }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "OnlySwitch.RadioNetworkPath"))
        }
    }
}
