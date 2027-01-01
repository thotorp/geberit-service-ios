import CoreBluetooth
import Foundation
import ToiletKit

struct FoundToilet: Identifiable, Equatable {
    let id: UUID
    var name: String
    /// nil until the toilet has told which model it is.
    var model: ToiletModel?
    /// Smoothed, in dBm.
    var signal: Double
    var seenAt: Date
}

enum LinkState: Equatable {
    case idle
    case bluetoothOff
    case bluetoothDenied
    case searching
    case connecting
    case ready
    case failed(String)
}

/// The Bluetooth connection. Everything in here runs on the main queue.
final class ToiletLink: NSObject {
    private static let advertisedService = CBUUID(string: "3EA0")
    private static let service = CBUUID(string: "3334429D-90F3-4C41-A02D-5CB3A03E0000")
    private static let writeChannels = [
        CBUUID(string: "3334429D-90F3-4C41-A02D-5CB3A13E0000"),
        CBUUID(string: "3334429D-90F3-4C41-A02D-5CB3A23E0000"),
        CBUUID(string: "3334429D-90F3-4C41-A02D-5CB3A33E0000"),
        CBUUID(string: "3334429D-90F3-4C41-A02D-5CB3A43E0000")
    ]
    private static let readChannels = [
        CBUUID(string: "3334429D-90F3-4C41-A02D-5CB3A53E0000"),
        CBUUID(string: "3334429D-90F3-4C41-A02D-5CB3A63E0000"),
        CBUUID(string: "3334429D-90F3-4C41-A02D-5CB3A73E0000"),
        CBUUID(string: "3334429D-90F3-4C41-A02D-5CB3A83E0000")
    ]

    private static let listInterval: TimeInterval = 0.5
    /// A toilet that has not been heard for this long is out of range.
    private static let forgetAfter: TimeInterval = 10
    private static let connectTimeout: TimeInterval = 20
    private static let settleTime: TimeInterval = 0.4
    private static let answerTimeout: TimeInterval = 5
    /// After a timeout: room for a late answer, so that it is not taken for the next one.
    private static let quietTimeAfterTimeout: TimeInterval = 1

    private struct Job {
        let request: any ToiletRequest
        let continuation: CheckedContinuation<[UInt8], Error>
    }

    var onState: ((LinkState) -> Void)?
    var onFound: (([FoundToilet]) -> Void)?

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var found: [FoundToilet] = []
    private var wantsSearch = false
    private var listTimer: Timer?

    private var peripheral: CBPeripheral?
    private var writers: [CBCharacteristic] = []
    private var subscribed: Set<CBUUID> = []
    private var connectTimer: DispatchWorkItem?

    private var conversation = Conversation()
    private var jobs: [Job] = []
    private var current: Job?
    private var answerTimer: DispatchWorkItem?
    private var isQuiet = false
    /// Answers in place of a toilet. Then nothing goes over Bluetooth.
    private var demo: DemoToilet?
    private static let demoDelay: TimeInterval = 0.06

    private(set) var state: LinkState = .idle {
        didSet { if state != oldValue { onState?(state) } }
    }
    /// The toilet that is connected, or being connected to.
    var toilet: UUID? { peripheral?.identifier }

    // MARK: Search and connect

    func search() {
        guard peripheral == nil, demo == nil else { return }
        wantsSearch = true
        found = []
        peripherals = [:]
        onFound?([])
        if let central {
            startSearchIfPossible(central)
        } else {
            // The first time, iOS asks for permission here.
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    func connect(_ id: UUID) {
        guard let central, let target = peripherals[id], peripheral == nil else { return }
        endSearch()
        peripheral = target
        target.delegate = self
        state = .connecting
        let timer = DispatchWorkItem { [weak self] in
            self?.drop(.failed(tr("link.noContact")))
        }
        connectTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.connectTimeout, execute: timer)
        central.connect(target)
    }

    /// Connects to a toilet that does not exist.
    func startDemo() {
        guard peripheral == nil, demo == nil else { return }
        endSearch()
        demo = DemoToilet()
        state = .ready
    }

    func sitInDemo(_ isSeated: Bool) { demo?.isSeated = isSeated }

    func disconnect() {
        endSearch()
        drop(.idle)
    }

    private func endSearch() {
        wantsSearch = false
        listTimer?.invalidate()
        listTimer = nil
        if central?.state == .poweredOn { central?.stopScan() }
    }

    private func publishFound() {
        found.removeAll { Date().timeIntervalSince($0.seenAt) > Self.forgetAfter }
        onFound?(found)
    }

    private func startSearchIfPossible(_ central: CBCentralManager) {
        // Bluetooth can be off or not allowed then.
        guard demo == nil else { return }
        switch central.state {
        case .poweredOn:
            guard wantsSearch, peripheral == nil else { return }
            state = .searching
            // Without a service filter: the toilet's name can come in a packet of its own.
            // Every packet, so that the signal follows the phone.
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            listTimer?.invalidate()
            listTimer = Timer.scheduledTimer(withTimeInterval: Self.listInterval, repeats: true) { [weak self] _ in
                self?.publishFound()
            }
        case .unauthorized:
            drop(.bluetoothDenied)
        case .poweredOff, .unsupported:
            drop(.bluetoothOff)
        case .resetting:
            if peripheral != nil { drop(.failed(tr("link.bluetoothRestarted"))) }
        default:
            break
        }
    }

    private func drop(_ next: LinkState) {
        connectTimer?.cancel()
        connectTimer = nil
        answerTimer?.cancel()
        answerTimer = nil
        let old = peripheral
        peripheral = nil
        demo = nil
        writers = []
        subscribed = []
        isQuiet = false
        conversation.cancel()
        let started = current
        let waiting = jobs
        current = nil
        jobs = []
        started?.continuation.resume(throwing: ToiletError.interrupted)
        waiting.forEach { $0.continuation.resume(throwing: ToiletError.notConnected) }
        if let old, central?.state == .poweredOn { central?.cancelPeripheralConnection(old) }
        state = next
    }

    // MARK: Requests, one at a time

    /// Sends a request once. It is never sent again by itself, whatever happens.
    /// isUrgent: before the ones that are waiting.
    func perform(_ request: any ToiletRequest, isUrgent: Bool = false) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.main.async {
                guard self.state == .ready else {
                    continuation.resume(throwing: ToiletError.notConnected)
                    return
                }
                if let demo = self.demo {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.demoDelay) {
                        continuation.resume(with: Result { try demo.answer(request) })
                    }
                    return
                }
                let job = Job(request: request, continuation: continuation)
                self.jobs.insert(job, at: isUrgent ? 0 : self.jobs.count)
                self.startNextJob()
            }
        }
    }

    private func startNextJob() {
        guard state == .ready, current == nil, !isQuiet, !jobs.isEmpty else { return }
        let job = jobs.removeFirst()
        current = job
        let timer = DispatchWorkItem { [weak self] in self?.answerTimedOut() }
        answerTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerTimeout, execute: timer)
        carryOut(conversation.start(job.request))
    }

    private func answerTimedOut() {
        conversation.cancel()
        isQuiet = true
        finish(.failure(ToiletError.timeout))
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.quietTimeAfterTimeout) { [weak self] in
            self?.isQuiet = false
            self?.startNextJob()
        }
    }

    private func carryOut(_ steps: [Conversation.Step]) {
        for step in steps {
            switch step {
            case .write(let channel, let frame): write(frame, to: channel)
            case .finished(let result): finish(.success(result))
            case .failed(let error): finish(.failure(error))
            }
        }
    }

    private func write(_ frame: [UInt8], to channel: Int) {
        guard let peripheral, writers.indices.contains(channel) else { return }
        let writer = writers[channel]
        // With response, as the Homey app does: then a refused write is reported.
        let type: CBCharacteristicWriteType = writer.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(Data(frame), for: writer, type: type)
    }

    private func finish(_ result: Result<[UInt8], ToiletError>) {
        guard let job = current else { return }
        answerTimer?.cancel()
        answerTimer = nil
        current = nil
        job.continuation.resume(with: result.mapError { $0 as Error })
        startNextJob()
    }
}

// MARK: - CBCentralManagerDelegate

extension ToiletLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        startSearchIfPossible(central)
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advertised ?? peripheral.name ?? ""
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let lower = name.lowercased()
        let isToilet = services.contains(Self.advertisedService)
            || lower.contains("geberit") || lower.contains("ac pro") || lower.contains("aquaclean")
        // 127 means that the phone could not measure it.
        guard RSSI.intValue < 0 else { return }
        let model = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data)
            .flatMap { ToiletModel(advertisement: [UInt8]($0)) }
        if let index = found.firstIndex(where: { $0.id == peripheral.identifier }) {
            found[index].signal = found[index].signal * 0.7 + RSSI.doubleValue * 0.3
            found[index].seenAt = Date()
            if let model { found[index].model = model }
            if let advertised { found[index].name = advertised }
        } else if isToilet {
            peripherals[peripheral.identifier] = peripheral
            found.append(FoundToilet(
                id: peripheral.identifier,
                name: name.isEmpty ? tr("connect.noName") : name,
                model: model,
                signal: RSSI.doubleValue,
                seenAt: Date()
            ))
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === self.peripheral else { return }
        peripheral.discoverServices([Self.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === self.peripheral else { return }
        drop(.failed(tr("link.couldNotConnect")))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === self.peripheral else { return }
        drop(.failed(tr("link.broken")))
    }
}

// MARK: - CBPeripheralDelegate

extension ToiletLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
            drop(.failed(tr("link.unknownToilet")))
            return
        }
        peripheral.discoverCharacteristics(Self.writeChannels + Self.readChannels, for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === self.peripheral else { return }
        let all = service.characteristics ?? []
        writers = Self.writeChannels.compactMap { id in all.first { $0.uuid == id } }
        let readers = Self.readChannels.compactMap { id in all.first { $0.uuid == id } }
        guard writers.count == Self.writeChannels.count, readers.count == Self.readChannels.count else {
            drop(.failed(tr("link.unknownToilet")))
            return
        }
        readers.forEach { peripheral.setNotifyValue(true, for: $0) }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard peripheral === self.peripheral, state == .connecting else { return }
        guard error == nil else {
            drop(.failed(tr("link.noAnswers")))
            return
        }
        subscribed.insert(characteristic.uuid)
        guard subscribed.count == Self.readChannels.count else { return }
        // The toilet sends some information frames first.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleTime) { [weak self] in
            guard let self, peripheral === self.peripheral, self.state == .connecting else { return }
            self.connectTimer?.cancel()
            self.connectTimer = nil
            self.state = .ready
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral, error == nil, let value = characteristic.value else { return }
        carryOut(conversation.receive([UInt8](value)))
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral, error != nil else { return }
        drop(.failed(tr("link.notAccepted")))
    }
}
