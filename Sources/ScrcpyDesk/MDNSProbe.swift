import Foundation
import Network

/// 用 mDNS 发现局域网里广播 `_adb._tcp` 的设备，取实例名 `adb-<序列号>`
final class MDNSProbe {
    private var browser: NWBrowser?
    private let queue = DispatchQueue(label: "scrcpy.mdns")
    private(set) var serials: [String] = []
    var onChange: (([String]) -> Void)?

    func start() {
        stop()
        let params = NWParameters()
        params.includePeerToPeer = false
        let b = NWBrowser(for: .bonjour(type: "_adb._tcp", domain: nil), using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            var found: [String] = []
            for r in results {
                // endpoint 的 description 形如 adb-FPP0221914004477._adb._tcp.local.
                let text = String(describing: r.endpoint)
                if let serial = Self.serial(from: text) { found.append(serial) }
            }
            let unique = Array(Set(found)).sorted()
            guard unique != self.serials else { return }
            self.serials = unique
            self.onChange?(unique)
        }
        b.stateUpdateHandler = { _ in }
        b.start(queue: queue)
        browser = b
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }

    /// 从 "adb-XXXX._adb._tcp.local." 里抠出 XXXX
    static func serial(from endpointDescription: String) -> String? {
        guard let range = endpointDescription.range(of: "adb-") else { return nil }
        let rest = endpointDescription[range.upperBound...]
        let serial = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        return serial.isEmpty ? nil : String(serial)
    }
}
