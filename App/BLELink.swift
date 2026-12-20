import CoreBluetooth
import WireKit

// Repris de fmctools/companion (ios/App/BLELink.swift, commit 554e8e3, MIT : AskKit/Sources/WireKit/LICENSE-companion),
// réduit aux caractéristiques du canal K et du shell. Le lien est celui que l'iPhone tient déjà pour Nothing X
// (cmf-watch-sdk docs/abi-1.4.md, « Writing a host ») : pas d'appairage, pas de fenêtre sur la montre.

enum BLEError: LocalizedError {
    case off, unauthorized, noWatch, missing, failed(String)
    var errorDescription: String? {
        switch self {
        case .off: "Le Bluetooth est coupé."
        case .unauthorized: "Ask Claude n'a pas le droit d'utiliser le Bluetooth : autorise-le dans Réglages."
        case .noWatch: "Aucune montre connectée. Ouvre Nothing X et vérifie que la montre est connectée."
        case .missing: "Cette montre n'offre pas les services attendus."
        case .failed(let m): m
        }
    }
}

final class BLELink: NSObject, Link, @unchecked Sendable {
    static let service = CBUUID(string: "FFF0")
    private static let required = [Uuid.cmdWrite, Uuid.cmdNotify, Uuid.shellWrite, Uuid.shellNotify]
    private static let known = required.map { (CBUUID(string: $0), $0) }
    private static let notifies = [Uuid.cmdNotify, Uuid.shellNotify]

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var chars: [String: CBCharacteristic] = [:]
    private var handlers: [@Sendable (String, Data) -> Void] = []
    private let lock = NSLock()
    private var step: CheckedContinuation<Void, Error>?
    private var pendingServices = 0

    var watchName: String? { peripheral?.name }
    @MainActor var connected: Bool { peripheral?.state == .connected }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    /// `scan` : sans lien (Nothing X fermé, lien coupé par le système), cherche la montre 10 s.
    @MainActor func connect(scan: Bool = false) async throws {
        if central.state != .poweredOn { try await wait() }
        var found = central.retrieveConnectedPeripherals(withServices: [Self.service]).first
        if found == nil, scan {
            central.scanForPeripherals(withServices: nil)
            let timeout = Task { @MainActor in
                try await Task.sleep(for: .seconds(10))
                finish(BLEError.noWatch)
            }
            defer { central.stopScan(); timeout.cancel() }
            try await wait()
            found = peripheral
        }
        guard let p = found else { throw BLEError.noWatch }
        peripheral = p
        p.delegate = self
        central.connect(p)
        try await wait()
    }

    @MainActor func disconnect() {
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        peripheral = nil
    }

    func onNotify(_ handler: @escaping @Sendable (String, Data) -> Void) {
        lock.withLock { handlers.append(handler) }
    }

    func write(_ uuid: String, _ data: Data) async throws {
        try await send(uuid, data)
    }

    /// Avec réponse, l'étape est posée dans le même tour que l'écriture : l'accusé ne peut pas arriver avant.
    @MainActor private func send(_ uuid: String, _ data: Data) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            guard let p = peripheral, let ch = chars[uuid] else { return c.resume(throwing: BLEError.missing) }
            let big = data.count > p.maximumWriteValueLength(for: .withoutResponse)
            if big || !ch.properties.contains(.writeWithoutResponse) {
                step = c
                p.writeValue(data, for: ch, type: .withResponse)
            } else {
                p.writeValue(data, for: ch, type: .withoutResponse)
                c.resume()
            }
        }
    }

    @MainActor private func wait() async throws {
        try await withCheckedThrowingContinuation { step = $0 }
    }

    private func finish(_ error: Error? = nil) {
        let s = step
        step = nil
        if let error { s?.resume(throwing: error) } else { s?.resume() }
    }
}

extension BLELink: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: finish()
        case .poweredOff: finish(BLEError.off)
        case .unauthorized, .unsupported: finish(BLEError.unauthorized)
        default: break
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any],
                        rssi: NSNumber) {
        guard peripheral == nil, (p.name ?? "").hasPrefix("CMF Watch") else { return }
        peripheral = p
        finish()
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices(nil)
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        finish(error ?? BLEError.noWatch)
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        finish(BLEError.failed("La montre s'est déconnectée."))
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        let services = p.services ?? []
        guard error == nil, !services.isEmpty else { return finish(error ?? BLEError.missing) }
        pendingServices = services.count
        services.forEach { p.discoverCharacteristics(nil, for: $0) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for c in s.characteristics ?? [] {
            if let name = Self.known.first(where: { $0.0 == c.uuid })?.1 { chars[name] = c }
        }
        pendingServices -= 1
        guard pendingServices == 0 else { return }
        guard Self.required.allSatisfy({ chars[$0] != nil }) else { return finish(BLEError.missing) }
        Self.notifies.compactMap { chars[$0] }.forEach { p.setNotifyValue(true, for: $0) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let error { return finish(error) }
        if Self.notifies.compactMap({ chars[$0] }).allSatisfy(\.isNotifying) { finish() }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let value = c.value, let name = Self.known.first(where: { $0.0 == c.uuid })?.1 else { return }
        lock.withLock { handlers }.forEach { $0(name, value) }
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        finish(error)
    }
}
