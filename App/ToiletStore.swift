import Foundation
import ToiletKit
import UIKit

/// What one part of a screen shows.
enum Reading<Value> {
    case notRead
    case loading
    case value(Value)
    case failed(String)
    /// The toilet does not have this.
    case absent

    var value: Value? {
        if case .value(let value) = self { return value }
        return nil
    }

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }
}

enum SendResult: Equatable {
    case accepted
    /// Nothing happened at the toilet, and why.
    case stopped(String)
    /// The link was lost on the way: the toilet may have done it.
    case unsure
}

/// Something that was begun at the toilet and has to be ended there. Kept on the phone, so
/// that a lost link or a closed app does not lose the place.
struct UnfinishedWork: Codable, Equatable {
    /// Steps done of the arm cleaning. 0 when none is under way.
    var armSteps = 0
    /// The last arm command may or may not have been carried out.
    var armIsUnsure = false
    var adjustment: Adjustment?
    /// The part that is being adjusted. The toilet ends the adjustment by itself in time.
    var openPart: AdjustablePart? {
        adjustment.flatMap { Date().timeIntervalSince($0.openedAt) < 3600 ? $0.part : nil }
    }

    struct Adjustment: Codable, Equatable {
        var part: AdjustablePart
        var openedAt = Date()
        /// Where the part should be now: what was stored, with every accepted step. The toilet itself
        /// only tells the stored position. nil when a step may or may not have been carried out.
        var calculated: Int?
    }
}

/// What the remote control starts and stops. Only one of them runs at a time.
enum RemoteFunction: CaseIterable {
    case analShower, ladyShower, dryer

    var command: Command {
        switch self {
        case .analShower: return .toggleAnalShower
        case .ladyShower: return .toggleLadyShower
        case .dryer: return .toggleDryer
        }
    }

    func isRunning(in status: ToiletStatus) -> Bool {
        switch self {
        case .analShower: return status.analShower
        case .ladyShower: return status.ladyShower
        case .dryer: return status.dryer
        }
    }
}

struct BackupWork: Equatable {
    var isWriting: Bool
    var done: Int
    var total: Int
}

@MainActor
final class ToiletStore: ObservableObject {
    @Published private(set) var linkState: LinkState = .idle
    @Published private(set) var found: [FoundToilet] = []
    @Published private(set) var connectMessage: String?
    /// The app shows a toilet that does not exist. What is done with it is not kept.
    @Published private(set) var isDemo = false
    @Published private(set) var isDemoSeated = false

    @Published private(set) var status: Reading<ToiletStatus> = .notRead
    @Published private(set) var positions: Reading<StoredPositions> = .notRead
    @Published private(set) var identification: Reading<Identification> = .notRead
    @Published private(set) var commissioningDate: Reading<String> = .notRead
    @Published private(set) var firmware: Reading<FirmwareVersions> = .notRead
    @Published private(set) var descaling: Reading<DescalingFigures> = .notRead
    @Published private(set) var filter: Reading<FilterFigures> = .notRead
    @Published private(set) var counters: Reading<[Int: Int]> = .notRead
    /// Also among the counters, but shown on the first page.
    @Published private(set) var armCleanings: Reading<Int> = .notRead
    /// Shown with the counters, and simply left out when the toilet does not give them.
    @Published private(set) var durations: [UseDurations.Use: UseDurations] = [:]
    @Published private(set) var errors: Reading<[ErrorEvent]> = .notRead
    @Published private(set) var descalings: Reading<[DescalingEvent]> = .notRead
    @Published private(set) var settings: [StoredSetting: Reading<Int>] = [:]
    /// Whose settings are shown.
    @Published var profile = UserProfile.basic
    @Published private(set) var registration: Reading<Registration> = .notRead
    @Published private(set) var isSavingRegistration = false

    /// As the toilet last told it: a single missing answer does not change it.
    @Published private(set) var isSeated = false
    @Published private var running: RemoteFunction?
    /// The values in use for the visit in progress.
    @Published private(set) var session: [ProfileSetting: Reading<Int>] = [:]
    @Published private(set) var savingSession: ProfileSetting?
    /// What was started or stopped from here, until the toilet says the same.
    @Published private var expectedUse: (function: RemoteFunction?, until: Date)?
    /// While its page is open, the status is read more often.
    var isRemoteShown = false
    /// How many readings of all the values of the visit are under way.
    private var visitReadings = 0
    private var stops = 0
    private var stopsUnderWay = 0
    /// The seat temperature to go back to when the heating is switched on again.
    private var seatLevel: Int?

    /// The faults the owner has seen, as the toilet gave them. nil the first time: then none is new.
    @Published private(set) var seenFaults: Set<ErrorEvent>?

    @Published private(set) var isSending = false
    @Published private(set) var savingSetting: Setting?
    @Published var settingMessage: String?
    @Published private(set) var backups: [BackupFile] = BackupFiles.all()
    /// While settings are read for a backup, or put back.
    @Published private(set) var backupWork: BackupWork? {
        // A phone that locks itself lets go of the toilet.
        didSet { UIApplication.shared.isIdleTimerDisabled = backupWork != nil }
    }
    @Published var backupMessage: String?
    @Published private(set) var unfinished = UnfinishedWork() {
        didSet { if unfinished != oldValue { keepUnfinishedWork() } }
    }
    /// The last calibration of the lid, kept on the phone for each toilet.
    @Published private(set) var lidCalibration: LidCalibration? {
        didSet { if lidCalibration != oldValue { keepLidCalibration() } }
    }
    /// The lid was told to calibrate itself, and the owner has not said that it has stopped.
    @Published private(set) var isCalibratingLid = false
    /// The adjustment of the lid has begun: it closes and opens again. Until the owner has said that it
    /// stands still it may not be moved.
    @Published private(set) var isLidLifting = false
    /// The lid has had plenty of time after the start of an adjustment: the page may be left without
    /// saying that it stands still.
    @Published private(set) var hasLidHadItsTime = false
    private var lidTimer: Task<Void, Never>?
    private static let liftTime: TimeInterval = 2 * 60
    /// A descaling that was followed from here is complete: the toilet has counted it.
    @Published private(set) var isDescaled = false
    /// The toilet's count before the descaling that is running.
    private var descalingsBefore: Int?
    private var isDescalingCancelled = false

    /// Minutes the toilet's clock is ahead, as the owner has set it.
    @Published var minutesAhead: Int = UserDefaults.standard.integer(forKey: "minutesAhead") {
        didSet { UserDefaults.standard.set(minutesAhead, forKey: "minutesAhead") }
    }
    /// The same in seconds, when the toilet tells it itself.
    @Published private(set) var measuredSecondsAhead: TimeInterval?
    /// Otherwise worked out here, from new faults after a shower or the dryer.
    @Published private(set) var foundClock = FoundClock()
    private var clockFinder = ClockFinder()
    /// The faults of the last reading since the toilet was connected.
    private var lastFaults: Set<ErrorEvent>?
    /// When to look for a new fault, a while after a shower or the dryer has stopped.
    private var faultsDue: Date?
    /// A shower or the dryer has just begun: what is in the list now does not come from it.
    private var isRunNew = false

    @Published private(set) var log: [String] = []

    private let link = ToiletLink()
    private var pollTask: Task<Void, Never>?
    private var isLeaving = false
    static let connectsByItselfKey = "connectsByItself"
    private static let lastToiletKey = "lastToilet"
    /// The app was just opened. Only then may it connect by itself, and only once.
    private var isJustOpened = true
    /// The adjustment was begun over this connection, and the toilet has said so. Only then may
    /// the part be moved: outside an adjustment a step may change the stored position itself.
    @Published private(set) var canMovePart = false
    /// The last one that could be read: a single missing answer must not hide the end.
    private var lastDescalingNumber = 0
    private static let maximumLogLines = 500
    /// A fault is in the list some seconds after the shower it belongs to.
    private static let faultDelay: TimeInterval = 30

    init() {
        // The link calls back on the main queue only.
        link.onState = { [weak self] state in
            MainActor.assumeIsolated { self?.linkChanged(to: state) }
        }
        link.onFound = { [weak self] toilets in
            MainActor.assumeIsolated {
                self?.found = toilets
                self?.connectByItself()
            }
        }
        #if targetEnvironment(simulator)
        if Example.page == "demo" { startDemo() } else if let page = Example.page { showExample(page: page) }
        #endif
    }

    // MARK: Which toilet

    var isConnected: Bool { linkState == .ready }

    var model: ToiletModel {
        identification.value.map { ToiletModel(articleNumber: $0.articleNumber) } ?? .unknown
    }

    private var mainRelease: Int? { firmware.value?.mainRelease }
    var features: Set<Feature> { model.features(mainRelease: mainRelease) }
    func has(_ feature: Feature) -> Bool { features.contains(feature) }

    var descalingStep: DescalingStep? { status.value?.descaling(on: model) }

    // MARK: Connection

    func search() {
        guard linkState != .ready, linkState != .connecting, !Example.isShown else { return }
        link.search()
    }

    func connect(_ toilet: FoundToilet) {
        connectMessage = nil
        isJustOpened = false
        link.connect(toilet.id)
    }

    /// Shows the app with a toilet that does not exist.
    func startDemo() {
        guard !isConnected, linkState != .connecting else { return }
        connectMessage = nil
        isJustOpened = false
        isDemoSeated = false
        isDemo = true
        note("Demo: no real toilet")
        backups = BackupFiles.use(demo: true)
        link.startDemo()
    }

    func sitInDemo(_ isSeated: Bool) {
        isDemoSeated = isSeated
        link.sitInDemo(isSeated)
        Task { await readStatus() }
    }

    /// To the toilet that was used last, if the owner has chosen that.
    private func connectByItself() {
        guard isJustOpened, linkState == .searching, !isLeaving else { return }
        guard UserDefaults.standard.bool(forKey: Self.connectsByItselfKey) else {
            // So that nothing happens at once when the switch is turned on.
            isJustOpened = false
            return
        }
        let last = UserDefaults.standard.string(forKey: Self.lastToiletKey)
        if let toilet = found.first(where: { $0.id.uuidString == last }) { connect(toilet) }
    }

    /// The app was put away. The next time it is shown counts as opened.
    func putAway() {
        // No remote control waits for the demo to end.
        guard !isDemo else { return }
        isJustOpened = true
        letGo()
    }

    /// The owner is finished with the toilet.
    func leave() {
        isJustOpened = false
        letGo()
    }

    /// Lets go of the toilet. An adjustment is saved first: until then the toilet stays in
    /// its service state and the remote control is locked.
    private func letGo() {
        guard !isLeaving else { return }
        guard isConnected, unfinished.openPart != nil || isSending || stopsUnderWay > 0 || backupWork != nil else {
            link.disconnect()
            return
        }
        isLeaving = true
        let work = UIApplication.shared.beginBackgroundTask()
        Task {
            await endAdjustment()
            link.disconnect()
            isLeaving = false
            // The owner can be back already, and the list must never be dead.
            if UIApplication.shared.applicationState == .active { search() }
            UIApplication.shared.endBackgroundTask(work)
        }
    }

    /// Saves an open adjustment, after a command that is still under way. Whether there was one.
    @discardableResult
    func endAdjustment() async -> Bool {
        while isSending || stopsUnderWay > 0 || backupWork != nil { try? await Task.sleep(for: .milliseconds(100)) }
        guard isConnected, let part = unfinished.openPart else { return false }
        _ = await send(part.command(.save))
        return true
    }

    private func linkChanged(to state: LinkState) {
        linkState = state
        note("Connection: \(state)")
        pollTask?.cancel()
        pollTask = nil
        if isDemo, state != .ready {
            isDemo = false
            backups = BackupFiles.use(demo: false)
        }
        if case .failed(let text) = state {
            connectMessage = text
            // Look again, so that the list is never dead. While leaving, that is done at the end.
            if !isLeaving { Task { search() } }
        }
        guard state == .ready else { return }
        // Only now has it been used: a failed attempt must not be repeated at the next opening.
        if let toilet = link.toilet { UserDefaults.standard.set(toilet.uuidString, forKey: Self.lastToiletKey) }
        clearReadings()
        pollTask = Task { [weak self] in await self?.readEverythingThenFollow() }
    }

    private func clearReadings() {
        status = .notRead
        positions = .notRead
        identification = .notRead
        commissioningDate = .notRead
        firmware = .notRead
        descaling = .notRead
        filter = .notRead
        counters = .notRead
        armCleanings = .notRead
        durations = [:]
        errors = .notRead
        descalings = .notRead
        settings = [:]
        profile = .basic
        registration = .notRead
        isSeated = false
        running = nil
        session = [:]
        expectedUse = nil
        seatLevel = nil
        seenFaults = nil
        settingMessage = nil
        measuredSecondsAhead = nil
        foundClock = FoundClock()
        clockFinder = ClockFinder()
        lastFaults = nil
        faultsDue = nil
        isRunNew = false
        lastDescalingNumber = 0
        canMovePart = false
        unfinished = UnfinishedWork()
        // What is kept on the phone stays there: it is found by the serial number.
        lidCalibration = nil
        lidTimer?.cancel()
        isCalibratingLid = false
        isLidLifting = false
        hasLidHadItsTime = false
        isDescaled = false
        descalingsBefore = nil
        isDescalingCancelled = false
    }

    private func readEverythingThenFollow() async {
        // The model first: it decides what to ask for.
        await readDevice()
        await readStatus()
        // Beside the status, which the remote control needs from the start.
        async let others: Void = readMaintenanceAndErrors()
        await followStatus()
        await others
    }

    private func readMaintenanceAndErrors() async {
        await readMaintenance()
        await readErrors()
    }

    private func followStatus() async {
        while !Task.isCancelled {
            // Closer while the toilet descales or the remote control is shown.
            let isClose = lastDescalingNumber != 0 || isRemoteShown
            // Closest while the remote control waits for somebody to sit down.
            let pause: Double = isRemoteShown && !isSeated ? 0.5 : isClose ? 1 : 3
            try? await Task.sleep(for: .seconds(pause))
            guard !Task.isCancelled else { return }
            await readStatus()
            await lookForNewFaults()
        }
    }

    // MARK: Readings

    func readDevice() async {
        identification = await reading(ReadRequest.identification) { try Identification(answer: $0) }
        restoreUnfinishedWork()
        restoreSeenFaults()
        restoreFoundClock()
        restoreLidCalibration()
        firmware = await reading(ReadRequest.firmware) { try FirmwareVersions(answer: $0) }
        commissioningDate = await reading(ReadRequest.commissioningDate) { answer in
            String(decoding: answer.filter { $0 != 0 }, as: UTF8.self)
        }
    }

    func readStatus() async {
        status = await reading(ReadRequest.status, comesFirst: true) { try ToiletStatus(answer: $0) }
        guard let status = status.value else {
            clockFinder.lost()
            return
        }
        if clockFinder.follow(shower: status.analShower || status.ladyShower, dryer: status.dryer, at: Date()) {
            faultsDue = Date().addingTimeInterval(Self.faultDelay)
        }
        if isSeated != status.userDetected {
            isSeated = status.userDetected
            // The next visit can be somebody else's.
            session = [:]
            seatLevel = nil
        }
        if status.isBusy, running == nil { isRunNew = true }
        running = RemoteFunction.allCases.first { $0.isRunning(in: status) }
        if let expected = expectedUse, expected.until < Date() || expected.function == running { expectedUse = nil }
        let now = status.descalingNumber
        let before = lastDescalingNumber
        lastDescalingNumber = now
        if now != 0, isDescaled { isDescaled = false }
        if descalingStep == .descaling, descalingsBefore == nil {
            descalingsBefore = descaling.value?.numberOfDescalings
        }
        // A descaling has just ended: the days have changed.
        if before != 0, now == 0 {
            // One that was cancelled ends in the same way.
            let count = isDescalingCancelled ? nil : descalingsBefore
            descalingsBefore = nil
            isDescalingCancelled = false
            await readMaintenance()
            if let count, let new = descaling.value?.numberOfDescalings, new > count { isDescaled = true }
            if case .value = descalings { await readDescalings() }
        }
    }

    func readMaintenance() async {
        // Without the firmware some functions stay hidden.
        if case .failed = firmware {
            firmware = await reading(ReadRequest.firmware) { try FirmwareVersions(answer: $0) }
        }
        descaling = await reading(ReadRequest.descaling) { try DescalingFigures(answer: $0) }
        filter = has(.filter) ? await reading(ReadRequest.filter) { try FilterFigures(answer: $0) } : .absent
        await readArmCleanings()
        await readPositions()
    }

    func readArmCleanings() async {
        guard has(.armCleaning), let request = ReadRequest.counter(CounterLine.armCleanings.id) else {
            armCleanings = .absent
            return
        }
        armCleanings = await reading(request) { try Counter.value(answer: $0) }
    }

    func readPositions() async {
        positions = model.isMera ? await reading(ReadRequest.positions) { try StoredPositions(answer: $0) } : .absent
        if let position = positions.value?.lid { lidCalibration?.read(position) }
    }

    /// After a position was saved: the toilet needs a moment to store it.
    func readSavedPositions() async {
        try? await Task.sleep(for: .seconds(1))
        await readPositions()
    }

    func readCounters() async {
        guard !counters.isLoading else { return }
        counters = .loading
        var values: [Int: Int] = [:]
        for index in 0..<ReadRequest.counterCount {
            guard let request = ReadRequest.counter(index) else { continue }
            switch await reading(request, { try Counter.value(answer: $0) }) {
            case .value(let value):
                values[index] = value
            case .failed(let text):
                // The number of the counter is not in the answer. After a missing answer a
                // late one could end up on the wrong line, so the round stops here.
                counters = .failed(text)
                return
            default:
                continue
            }
        }
        var lengths: [UseDurations.Use: UseDurations] = [:]
        lists: for use in UseDurations.Use.allCases where use != .ladyShower || has(.ladyShower) {
            switch await reading(ReadRequest.durations(use), { UseDurations(answer: $0) }) {
            case .value(let value): lengths[use] = value
            // As above: a late answer could end up under the next one.
            case .failed: break lists
            default: continue
            }
        }
        durations = lengths
        counters = .value(values)
        if has(.armCleaning), let count = values[CounterLine.armCleanings.id] { armCleanings = .value(count) }
    }

    func readErrors() async {
        guard !errors.isLoading else { return }
        errors = .loading
        await readClock()
        errors = await readFaults()
        // What is there the first time counts as seen.
        if seenFaults == nil { faultsAreSeen() }
    }

    /// When a shower or the dryer begins, and a while after it. What is shown stays there meanwhile.
    private func lookForNewFaults() async {
        let hasEnded = faultsDue.map { $0 < Date() } == true && status.value?.isBusy == false
        guard isRunNew || hasEnded, visitReadings == 0 else { return }
        // Being read just now: the next round.
        guard case .value = errors else { return }
        isRunNew = false
        if hasEnded { faultsDue = nil }
        let faults = await readFaults()
        if case .value = faults, case .value = errors { errors = faults }
    }

    private func readFaults() async -> Reading<[ErrorEvent]> {
        let askedAt = Date()
        let faults = await pages({ ReadRequest.errorHistory(page: $0) }) { try History.errors(answer: $0) }
        guard case .value(let list) = faults else { return faults }
        let fresh = lastFaults.map { last in list.filter { !last.contains($0) } } ?? []
        lastFaults = Set(list)
        guard model.hasClock, measuredSecondsAhead == nil else { return faults }
        let clock = clockFinder.learn(fresh, askedAt: askedAt, known: foundClock)
        if clock != foundClock {
            foundClock = clock
            if let foundClockKey { UserDefaults.standard.set(try? JSONEncoder().encode(clock), forKey: foundClockKey) }
        }
        return faults
    }

    private var foundClockKey: String? { isDemo ? nil : identification.value.map { "foundClock.\($0.serialNumber)" } }

    private func restoreFoundClock() {
        guard let foundClockKey, let data = UserDefaults.standard.data(forKey: foundClockKey) else { return }
        foundClock = (try? JSONDecoder().decode(FoundClock.self, from: data)) ?? FoundClock()
    }

    private func readClock() async {
        guard model.hasClock else { return }
        let ahead = await reading(ReadRequest.clock) { try ToiletClock.secondsAhead(answer: $0, now: Date()) }
        var seconds = ahead.value ?? nil
        if seconds == nil {
            let listed = await reading(ReadRequest.clockInList) {
                try ToiletClock.secondsAhead(listAnswer: $0, now: Date())
            }
            seconds = listed.value ?? nil
        }
        measuredSecondsAhead = seconds
        _ = await reading(ReadRequest.appClock) { $0.count }
    }

    /// Where the correction of the times comes from.
    enum ClockState {
        /// The toilet says what its clock is, or the app has worked it out.
        case known
        /// The owner has set it.
        case set
        /// The last new fault could not be compared.
        case failed
        /// For a new fault.
        case waiting
    }

    var clockState: ClockState {
        if measuredSecondsAhead ?? foundClock.secondsAhead != nil { return .known }
        if minutesAhead != 0 { return .set }
        return foundClock.hasFailed ? .failed : .waiting
    }

    var secondsAhead: TimeInterval {
        measuredSecondsAhead ?? foundClock.secondsAhead ?? TimeInterval(minutesAhead * 60)
    }

    /// How the times are corrected. nil while nobody knows whether the toilet's clock is right.
    var clockNote: String? {
        guard model.hasClock else { return tr("clock.none") }
        if clockState == .waiting || clockState == .failed { return nil }
        let minutes = Int((abs(secondsAhead) / 60).rounded())
        guard minutes > 0 else { return tr("clock.right") }
        return tr(secondsAhead > 0 ? "clock.isAhead" : "clock.isBehind", Texts.minutes(minutes))
    }

    /// The faults with the toilet's clock corrected, newest first.
    var correctedErrors: [ErrorEvent] {
        (errors.value ?? [])
            .map { $0.corrected(secondsAhead: secondsAhead, hasClock: model.hasClock) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// Faults and descalings together, as far as they have been read.
    var logEntries: [LogEntry] {
        LogEntry.list(
            errors.value ?? [], descalings.value ?? [], secondsAhead: secondsAhead, hasClock: model.hasClock,
            seen: seenFaults
        )
    }

    /// The codes with at least one fault the owner has not seen.
    var newCodes: Set<Int> {
        guard let seenFaults else { return [] }
        return Set((errors.value ?? []).filter { !seenFaults.contains($0) }.map(\.code))
    }

    private var seenFaultsKey: String? { isDemo ? nil : identification.value.map { "seenFaults.\($0.serialNumber)" } }

    private func restoreSeenFaults() {
        guard let seenFaultsKey, let data = UserDefaults.standard.data(forKey: seenFaultsKey) else { return }
        seenFaults = try? JSONDecoder().decode(Set<ErrorEvent>.self, from: data)
    }

    /// The faults are shown now: they are not new the next time.
    func keepFaultsAsSeen() {
        guard let seenFaultsKey, let faults = errors.value else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(Set(faults)), forKey: seenFaultsKey)
    }

    /// The same, and the marks go away at once.
    func faultsAreSeen() {
        guard let faults = errors.value else { return }
        keepFaultsAsSeen()
        seenFaults = Set(faults)
    }

    func readDescalings() async {
        guard !descalings.isLoading else { return }
        descalings = .loading
        var all: [DescalingEvent] = []
        for kind in DescalingEvent.Kind.allCases {
            let part = await pages({ ReadRequest.descalingHistory(kind, page: $0) }) {
                try History.descalings(answer: $0, kind: kind)
            }
            guard case .value(let events) = part else {
                descalings = part
                return
            }
            all += events
        }
        descalings = .value(all.sorted { $0.date > $1.date })
    }

    // MARK: Settings

    var settingsToShow: [Setting] { model.settings(mainRelease: mainRelease) }

    /// The value for the profile that is shown.
    func setting(_ setting: Setting) -> Reading<Int> { settings[StoredSetting(setting, profile)] ?? .notRead }

    func readSettings(_ wanted: [Setting]) async {
        let profile = self.profile
        for item in wanted.map({ StoredSetting($0, profile) }) where needsReading(item) {
            // Another profile was chosen, or the page was left.
            guard !Task.isCancelled else { return }
            settings[item] = .loading
            settings[item] = await readSetting(item)
            // Room for a late answer: it does not say which setting it is about.
            if case .failed = settings[item] { try? await Task.sleep(for: .seconds(2)) }
        }
    }

    private func needsReading(_ item: StoredSetting) -> Bool {
        switch settings[item] ?? .notRead {
        case .notRead, .failed: return true
        case .loading, .value, .absent: return false
        }
    }

    func readSettingAgain(_ setting: Setting) async {
        let item = StoredSetting(setting, profile)
        settings[item] = .loading
        settings[item] = await readSetting(item)
    }

    private func readSetting(_ item: StoredSetting, comesFirst: Bool = false) async -> Reading<Int> {
        await reading(ReadRequest.setting(item.setting, of: item.profile), comesFirst: comesFirst) { try item.setting.value(answer: $0) }
    }

    /// Stores a value and reads it back: the screen shows what the toilet has, not what was asked.
    @discardableResult
    func save(_ setting: Setting, _ value: Int) async -> Bool {
        let item = StoredSetting(setting, profile)
        guard savingSetting == nil, backupWork == nil, settings[item]?.value != value,
              let requests = WriteRequest.setting(setting, of: item.profile, to: value)
        else { return settings[item]?.value == value }
        savingSetting = setting
        settingMessage = nil
        defer { savingSetting = nil }
        // In demonstration mode the shower can start with nobody seated.
        if setting == .common(.demoMode), value == 1, let reason = await reasonToWait(emptySeat: true, noDescaling: true) {
            settingMessage = reason
            return false
        }
        for (index, request) in requests.enumerated() {
            do {
                _ = try await link.perform(request)
                note("\(request.name): accepted")
            } catch {
                note("\(request.name): \(error)")
                if index > 0 {
                    // The first request was taken: the toilet uses the new value now, so it is
                    // shown, and can be changed back.
                    settingMessage = tr("save.maybeNotStored", Self.text(for: error))
                    settings[item] = .value(value)
                    return false
                }
                settingMessage = tr("save.maybeFailed", Self.text(for: error))
                break
            }
        }
        settings[item] = await readSetting(item)
        let isStored = settings[item]?.value == value
        if !isStored, settingMessage == nil { settingMessage = tr("save.notTaken") }
        return isStored
    }

    // MARK: Whether the toilet is in a public place

    func readRegistration() async {
        guard !registration.isLoading, !isSavingRegistration else { return }
        registration = has(.registration)
            ? await reading(ReadRequest.registration) { try Registration(answer: $0) } : .absent
    }

    func save(_ value: Registration) async {
        guard !isSavingRegistration, registration.value != value else { return }
        isSavingRegistration = true
        settingMessage = nil
        defer { isSavingRegistration = false }
        do {
            _ = try await link.perform(WriteRequest.registration(value))
        } catch {
            note("Registration: \(error)")
            settingMessage = tr("save.maybeFailed", Self.text(for: error))
        }
        registration = await reading(ReadRequest.registration) { try Registration(answer: $0) }
        if registration.value != value, settingMessage == nil { settingMessage = tr("save.notTaken") }
    }

    // MARK: The remote control

    func isRunning(_ function: RemoteFunction) -> Bool {
        if let expected = expectedUse, expected.until > Date() { return expected.function == function }
        return running == function
    }

    private func expect(_ function: RemoteFunction?) {
        expectedUse = (function, Date().addingTimeInterval(12))
    }

    /// Starts what is off. What runs is ended with the stop command, which can never start anything.
    func press(_ function: RemoteFunction) async -> SendResult {
        if isRunning(function) { return await stop() }
        let before = stops
        let result = await send(function.command)
        if result == .accepted, stops == before { expect(function) }
        return result
    }

    /// Never waits for another command.
    func stop() async -> SendResult {
        stops += 1
        stopsUnderWay += 1
        defer { stopsUnderWay -= 1 }
        do {
            _ = try await link.perform(WriteRequest.command(.stop), isUrgent: true)
            note("Command stop: accepted")
            expect(nil)
            return .accepted
        } catch {
            note("Command stop: \(error)")
            return Self.result(of: error)
        }
    }

    /// The values that can be changed during a visit, on this model.
    var sessionItems: [ProfileSetting] { model.visitItems(mainRelease: mainRelease) }

    /// Whether all of them have been read, or do not exist.
    func readSession(onlyMissing: Bool) async -> Bool {
        visitReadings += 1
        defer { visitReadings -= 1 }
        let start = Date()
        defer { note("Values of the visit: \(Int(Date().timeIntervalSince(start) * 1000)) ms") }
        for item in sessionItems {
            guard !Task.isCancelled, isSeated else { return false }
            if onlyMissing, session[item]?.value != nil { continue }
            // Not on to the next one: a late answer does not say which value it is.
            guard await readSession(item) else { return false }
        }
        return true
    }

    /// Whether the toilet answered.
    @discardableResult
    func readSession(_ item: ProfileSetting) async -> Bool {
        let value = await reading(ReadRequest.session(item), comesFirst: true) { try Setting.profile(item).value(answer: $0) }
        // The user has left the seat in the meantime: the value no longer applies.
        guard isSeated, savingSession != item else { return false }
        if case .failed = value {
            // A missing answer does not change what is known.
            if session[item]?.value == nil { session[item] = value }
            return false
        }
        session[item] = value
        if item == .seatTemperature, let level = value.value, level > 0 { seatLevel = level }
        return true
    }

    /// Changes a value for the visit in progress. What went wrong, or nil.
    func setSession(_ item: ProfileSetting, to value: Int) async -> String? {
        guard isSeated, savingSession == nil, session[item]?.value != value,
              let request = WriteRequest.session(item, to: value) else { return nil }
        savingSession = item
        defer { savingSession = nil }
        var message: String?
        do {
            _ = try await link.perform(request)
            note("\(request.name): accepted")
        } catch {
            note("\(request.name): \(error)")
            message = tr("save.maybeFailed", Self.text(for: error))
        }
        let now = await reading(ReadRequest.session(item), comesFirst: true) { try Setting.profile(item).value(answer: $0) }
        guard isSeated else { return message }
        if let stored = now.value {
            session[item] = now
            if stored != value, message == nil { message = tr("save.notTaken") }
        } else if message == nil {
            // Taken, but not told back.
            session[item] = .value(value)
        }
        if item == .seatTemperature, let level = session[item]?.value, level > 0 { seatLevel = level }
        return message
    }

    /// A Mera has no switch for the seat heating: there a temperature of 0 is off.
    var seatHeatingItem: ProfileSetting { has(.seatHeatingSwitch) ? .seatHeating : .seatTemperature }

    func setSeatHeating(_ isOn: Bool) async -> String? {
        guard isOn, seatHeatingItem == .seatTemperature else { return await setSession(seatHeatingItem, to: isOn ? 1 : 0) }
        if seatLevel == nil {
            let stored = await readSetting(StoredSetting(.profile(.seatTemperature)), comesFirst: true).value ?? 0
            seatLevel = stored > 0 ? stored : 3
        }
        return await setSession(.seatTemperature, to: seatLevel ?? 3)
    }

    // MARK: Backup of the settings

    var canBackUp: Bool { !model.backupItems(mainRelease: mainRelease).isEmpty }

    func makeBackup() async {
        guard backupWork == nil, savingSetting == nil else { return }
        defer { backupWork = nil }
        do {
            let (backup, unreadable) = try await readBackup()
            try BackupFiles.save(backup)
            backupMessage = ([tr("backup.made")] + Self.unreadableLine(unreadable)).joined(separator: "\n\n")
        } catch {
            backupMessage = tr("backup.notMade", Self.backupText(for: error))
        }
        backups = BackupFiles.all()
    }

    /// Stores what differs from the backup, after a backup of how it is now.
    func restore(_ backup: SettingsBackup) async {
        guard backupWork == nil, savingSetting == nil else { return }
        guard backup.model == model else {
            backupMessage = tr("backup.wrongModel", Texts.model(backup.model))
            return
        }
        backupWork = BackupWork(isWriting: false, done: 0, total: 0)
        defer {
            backupWork = nil
            // The settings page reads them again.
            settings = [:]
            backups = BackupFiles.all()
        }
        if let part = unfinished.openPart { backupMessage = Self.saveFirst(part); return }
        if unfinished.armSteps > 0 || unfinished.armIsUnsure { backupMessage = tr("wait.finishArms"); return }
        if let reason = await reasonToWait(emptySeat: true, noDescaling: true) { backupMessage = reason; return }

        var changed = 0
        var refused = 0
        var isStoring = false
        do {
            let (now, _) = try await readBackup()
            // Only what this toilet has: a value it does not answer for is not sent either.
            let both = model.backupItems(mainRelease: mainRelease).filter {
                now.values[$0] != nil && backup.values[$0] != nil
            }
            let different = both.filter { now.values[$0] != backup.values[$0] }
            if !different.isEmpty { try BackupFiles.save(now, isAutomatic: true) }
            refused = backup.values.count - both.count
            backupWork = BackupWork(isWriting: true, done: 0, total: different.count)
            for item in different {
                guard let value = backup.values[item], let old = now.values[item] else { continue }
                try stopIfLeaving()
                isStoring = true
                if try await store(value, in: item, insteadOf: old) { changed += 1 } else { refused += 1 }
                isStoring = false
                backupWork?.done += 1
            }
            let lines = [tr("backup.done", "\(changed)", "\(both.count - different.count)")]
                + (refused > 0 ? [tr("backup.notTaken", "\(refused)")] : [])
            backupMessage = lines.joined(separator: "\n\n")
        } catch {
            // The one that was under way may or may not have been stored.
            let reason = Self.backupText(for: error)
            backupMessage = tr("backup.stopped", isStoring ? tr("save.maybeFailed", reason) : reason, "\(changed)")
        }
    }

    func deleteBackup(_ file: BackupFile) {
        BackupFiles.delete(file)
        backups = BackupFiles.all()
    }

    func importBackup(from url: URL) {
        do { try BackupFiles.save(BackupFiles.read(url)) } catch { backupMessage = Self.backupText(for: error) }
        backups = BackupFiles.all()
    }

    private static func unreadableLine(_ count: Int) -> [String] {
        count > 0 ? [tr("backup.unreadable", "\(count)")] : []
    }

    private static func backupText(for error: Error) -> String {
        if error is ToiletError { return text(for: error) }
        return error is BackupError ? tr("backup.wrongFile") : tr("backup.fileFailed")
    }

    /// Reads every setting. One missing answer ends it: a backup with an unknown hole is worse than none.
    private func readBackup() async throws -> (backup: SettingsBackup, unreadable: Int) {
        backupWork = BackupWork(isWriting: false, done: 0, total: 0)
        // The firmware decides which settings there are: without it one could be left out unseen.
        if mainRelease == nil { firmware = await reading(ReadRequest.firmware) { try FirmwareVersions(answer: $0) } }
        if model.isMera, mainRelease == nil { throw ToiletError.unexpectedAnswer }
        let items = model.backupItems(mainRelease: mainRelease)
        backupWork = BackupWork(isWriting: false, done: 0, total: items.count)
        var values: [StoredSetting: Int] = [:]
        var unreadable = 0
        for item in items {
            try stopIfLeaving()
            do {
                values[item] = try await storedValue(of: item)
            } catch ToiletError.unexpectedAnswer {
                // A value this app does not know.
                unreadable += 1
            }
            backupWork?.done += 1
        }
        guard !values.isEmpty else { throw ToiletError.unexpectedAnswer }
        return (SettingsBackup(model: model, madeAt: Date(), values: values), unreadable)
    }

    /// The app was put in the background: iOS gives it only a few seconds to finish.
    private func stopIfLeaving() throws {
        if isLeaving { throw ToiletError.interrupted }
    }

    /// nil when the toilet does not have the setting.
    private func storedValue(of item: StoredSetting) async throws -> Int? {
        let request = ReadRequest.setting(item.setting, of: item.profile)
        do {
            let answer = try await link.perform(request)
            note("\(request.name): \(answer.hex)")
            return try item.setting.value(answer: answer)
        } catch {
            note("\(request.name): \(error)")
            switch error as? ToiletError {
            case .refused(0x80), .refused(0xF8): return nil
            default: throw error
            }
        }
    }

    /// true when the toilet has the value afterwards.
    private func store(_ value: Int, in item: StoredSetting, insteadOf old: Int) async throws -> Bool {
        let requests = WriteRequest.setting(item.setting, of: item.profile, to: value) ?? []
        for (index, request) in requests.enumerated() {
            do {
                _ = try await link.perform(request)
                note("\(request.name) for \(item.profile): accepted")
            } catch let error as ToiletError {
                note("\(request.name) for \(item.profile): \(error)")
                guard case .refused = error else { throw error }
                // In use already, but not stored: back to the old value, so that the two agree.
                if index > 0, let first = WriteRequest.setting(item.setting, of: item.profile, to: old)?.first {
                    _ = try await link.perform(first)
                }
                break
            }
        }
        return try await storedValue(of: item) == value
    }

    // MARK: Commands

    /// Sends a command once. The toilet says that it has taken it, not that it has done it.
    func send(_ command: Command) async -> SendResult {
        guard !isSending, backupWork == nil else { return .stopped(tr("wait.previous")) }
        isSending = true
        defer { isSending = false }
        let before = stops
        if command.needsEmptySeat || command.needsNoDescaling, let reason = await reasonToWait(
            emptySeat: command.needsEmptySeat, noDescaling: command.needsNoDescaling
        ) {
            return .stopped(reason)
        }
        if command.needsSeatedUser {
            if !isSeated { return .stopped(tr("remote.sitFirst")) }
            // The same command would stop it. Either it was started at the toilet in the
            // meantime, or it is about to stop after the stop command.
            if let running, running.command == command {
                return isRunning(running) ? .accepted : .stopped(tr("wait.previous"))
            }
        }
        if command == .confirmDescalingStep, descalingStep?.needsUser != true {
            return .stopped(tr("wait.notWaiting"))
        }
        if command == .cancelDescaling {
            await readStatus()
            // It must be possible to cancel also when the status cannot be read.
            if status.value?.descalingNumber == 0 { return .stopped(tr("wait.descalingDone")) }
        }
        if let (part, step) = command.adjustment, step == .increase || step == .decrease,
           !(unfinished.openPart == part && canMovePart) {
            return .stopped(Self.saveFirst(part))
        }
        if isLidLifting, command == .raiseLid || command == .lowerLid { return .stopped(tr("lid.stillFirst")) }
        if isCalibratingLid, command.needsNoDescaling { return .stopped(tr("lid.stopFirst")) }
        if let part = unfinished.openPart, command.needsNoDescaling {
            return .stopped(Self.saveFirst(part))
        }
        if unfinished.armSteps > 0 || unfinished.armIsUnsure, command.needsNoDescaling {
            return .stopped(tr("wait.finishArms"))
        }
        // The steps are counted from the stored position, which changes only when it is saved.
        // The calibration can change that position.
        if command.adjustment?.step == .start || command == .calibrateLid { await readPositions() }
        // The owner pressed stop in the meantime: nothing may start after that.
        if command.needsSeatedUser, stops != before { return .accepted }
        do {
            _ = try await link.perform(WriteRequest.command(command))
            note("Command \(command): accepted")
            carriedOut(command)
            return .accepted
        } catch {
            note("Command \(command): \(error)")
            let result = Self.result(of: error)
            if command == .cancelDescaling, result == .unsure { isDescalingCancelled = true }
            // The answer got lost: the lid may be moving all the same.
            if command == .calibrateLid, result == .unsure { lidIsCalibrating() }
            if let (part, step) = command.adjustment { notCarriedOut(step, of: part, error, isUnsure: result == .unsure) }
            return result
        }
    }

    private static func saveFirst(_ part: AdjustablePart) -> String { tr(part == .lid ? "wait.saveLid" : "wait.saveArm") }

    private static func result(of error: Error) -> SendResult {
        switch error as? ToiletError {
        case .refused, .notConnected, .busy: return .stopped(text(for: error))
        default: return .unsure
        }
    }

    private func notCarriedOut(_ step: AdjustablePart.Step, of part: AdjustablePart, _ error: Error, isUnsure: Bool) {
        if step == .save {
            isLidLifting = false
            // Refused twice, or one left over from before: the toilet has left the adjustment by itself.
            if case .refused = error as? ToiletError, !canMovePart { unfinished.adjustment = nil }
            // It may have been saved: now it can only be saved again.
            canMovePart = false
        } else if isUnsure {
            // Better to end an adjustment that was never begun than to leave one open.
            if step == .start {
                unfinished.adjustment = .init(part: part)
                canMovePart = false
                if part == .lid { lidIsLifting() }
            }
            unfinished.adjustment?.calculated = nil
        }
    }

    private func carriedOut(_ command: Command) {
        if command == .calibrateLid { lidIsCalibrating() }
        if command == .cancelDescaling { isDescalingCancelled = true }
        guard let (part, step) = command.adjustment else { return }
        switch step {
        case .start:
            unfinished.adjustment = .init(part: part, calculated: positions.value?[part])
            canMovePart = true
            if part == .lid { lidIsLifting() }
        case .increase, .decrease:
            unfinished.adjustment?.openedAt = Date()
            let now = unfinished.adjustment?.calculated.map { $0 + (step == .increase ? 1 : -1) }
            unfinished.adjustment?.calculated = now.map { min(AdjustablePart.maximum, max(0, $0)) }
        case .save:
            unfinished.adjustment = nil
            canMovePart = false
            isLidLifting = false
            if part == .lid { lidCalibration?.positionWasChosen() }
        }
    }

    // MARK: What the owner sees at the toilet, which does not tell it itself

    private func lidIsLifting() {
        isLidLifting = true
        hasLidHadItsTime = false
        lidTimer?.cancel()
        lidTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.liftTime))
            if !Task.isCancelled { self?.hasLidHadItsTime = true }
        }
    }

    private func lidIsCalibrating() {
        lidCalibration = LidCalibration(before: positions.value?.lid)
        waitForCalibration()
    }

    /// Until the owner says that the lid has stopped, or it has had its time. Also after a new connection.
    private func waitForCalibration() {
        lidTimer?.cancel()
        guard let left = lidCalibration?.timeLeft() else { return }
        isCalibratingLid = true
        lidTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left))
            guard !Task.isCancelled, let self else { return }
            self.isCalibratingLid = false
            await self.readSavedPositions()
        }
    }

    /// After the start of an adjustment.
    func lidIsStill() { isLidLifting = false }

    /// After a calibration. Only then is the position after it read.
    func lidHasStopped() async {
        lidTimer?.cancel()
        lidCalibration?.confirm()
        isCalibratingLid = false
        await readSavedPositions()
    }

    /// What has to be finished before something else can be started. nil when nothing is under way.
    var unfinishedReason: String? {
        if isCalibratingLid { return tr("lid.stopFirst") }
        if let part = unfinished.openPart { return Self.saveFirst(part) }
        if unfinished.armSteps > 0 || unfinished.armIsUnsure { return tr("wait.finishArms") }
        // The last one that could be read: a single missing answer does not open the locks.
        return lastDescalingNumber != 0 ? tr("descaling.finishFirst") : nil
    }

    /// Reads the toilet just before something is started. nil when it can go ahead.
    private func reasonToWait(emptySeat: Bool, noDescaling: Bool) async -> String? {
        await readStatus()
        guard let now = status.value else { return tr("wait.noStatus") }
        if emptySeat, now.userDetected {
            return tr("wait.seated")
        }
        if emptySeat, now.isBusy { return tr("wait.running") }
        if noDescaling, now.descalingNumber != 0 { return tr("wait.descaling") }
        return nil
    }

    // MARK: The arms, one step at a time

    /// Marks steps done: those the owner does by hand, and those the toilet has taken.
    func armStepsDone(_ count: Int, of total: Int) {
        unfinished.armSteps = count >= total ? 0 : count
        unfinished.armIsUnsure = false
    }

    func armBecameUnsure() { unfinished.armIsUnsure = true }

    // MARK: Unfinished work

    private var unfinishedKey: String? { isDemo ? nil : identification.value.map { "unfinished.\($0.serialNumber)" } }

    private func keepUnfinishedWork() {
        guard let unfinishedKey else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(unfinished), forKey: unfinishedKey)
    }

    private func restoreUnfinishedWork() {
        guard let unfinishedKey, let data = UserDefaults.standard.data(forKey: unfinishedKey),
              let kept = try? JSONDecoder().decode(UnfinishedWork.self, from: data) else { return }
        unfinished = kept
    }

    private var lidCalibrationKey: String? {
        isDemo ? nil : identification.value.map { "lidCalibration.\($0.serialNumber)" }
    }

    private func keepLidCalibration() {
        guard let lidCalibrationKey, let lidCalibration else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(lidCalibration), forKey: lidCalibrationKey)
    }

    private func restoreLidCalibration() {
        guard let lidCalibrationKey, let data = UserDefaults.standard.data(forKey: lidCalibrationKey) else { return }
        lidCalibration = try? JSONDecoder().decode(LidCalibration.self, from: data)
        waitForCalibration()
    }

    // MARK: Service report

    /// Reads what the report needs and no page has read yet. What went wrong, or nil.
    func readForReport() async -> String? {
        while counters.isLoading || descalings.isLoading || errors.isLoading {
            try? await Task.sleep(for: .milliseconds(200))
        }
        if case .value = counters {} else { await readCounters() }
        if case .value = descalings {} else { await readDescalings() }
        if case .value = errors {} else { await readErrors() }
        await readSettings([.common(.waterHardness)])
        if case .failed(let reason) = counters { return reason }
        if case .failed(let reason) = descalings { return reason }
        if case .failed(let reason) = errors { return reason }
        return nil
    }

    // MARK: Helpers

    private func pages<Event: Equatable>(
        _ request: (Int) -> ReadRequest?,
        _ decode: ([UInt8]) throws -> HistoryPage<Event>
    ) async -> Reading<[Event]> {
        var events: [Event] = []
        var previous: HistoryPage<Event>?
        for number in 0..<ReadRequest.maximumPages {
            guard let next = request(number) else { break }
            switch await reading(next, decode) {
            case .value(let page):
                // The same page again: the toilet does not turn pages, so stop here.
                if let previous, previous == page, !page.events.isEmpty { return .value(events) }
                events += page.events
                if page.isLast { return .value(events) }
                previous = page
            case .failed(let text):
                return .failed(text)
            default:
                return .absent
            }
        }
        return .value(events)
    }

    /// What does not come first waits while the values of the visit are read: somebody has just sat down.
    private func reading<Value>(
        _ request: ReadRequest,
        comesFirst: Bool = false,
        _ decode: ([UInt8]) throws -> Value
    ) async -> Reading<Value> {
        while !comesFirst, visitReadings > 0, savingSession == nil, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
        do {
            let answer = try await link.perform(request)
            note("\(request.name): \(request.isPrivate ? "\(answer.count) bytes, hidden" : answer.hex)")
            return .value(try decode(answer))
        } catch {
            note("\(request.name): \(error)")
            switch error as? ToiletError {
            case .refused(0x80), .refused(0xF8): return .absent
            default: return .failed(Self.text(for: error))
            }
        }
    }

    private static func text(for error: Error) -> String {
        switch error as? ToiletError {
        case .refused(let status): return tr("error.refused", String(format: "%02X", Int(status)))
        case .timeout: return tr("error.timeout")
        case .notConnected, .interrupted: return tr("error.lost")
        default: return tr("error.unreadable")
        }
    }

    private func note(_ line: String) {
        log.append("\(Date.now.formatted(date: .omitted, time: .standard)) \(line)")
        if log.count > Self.maximumLogLines { log.removeFirst(log.count - Self.maximumLogLines) }
    }
}

// MARK: - The toilet of the screenshots

#if targetEnvironment(simulator)
extension ToiletStore {
    /// A toilet that does not exist, with made-up numbers.
    func showExample(page: String) {
        found = [
            FoundToilet(id: UUID(), name: "", model: .meraComfort, signal: -61, seenAt: Date()),
            FoundToilet(id: UUID(), name: "", model: .sela, signal: -86, seenAt: Date())
        ]
        guard page != "connect" else {
            linkState = .searching
            return
        }
        linkState = .ready
        identification = Example.identification
        firmware = Example.firmware
        commissioningDate = .value("15.01.2025")
        status = Example.status(descalingNumber: page == "descaling" ? 2 : 0, isShowering: page == "remote")
        isSeated = page == "remote"
        running = isSeated ? .analShower : nil
        registration = .value(.privateUse)
        seenFaults = Set(Example.faults.dropFirst())
        positions = Example.positions
        descaling = Example.descaling
        filter = Example.filter
        errors = .value(Example.faults)
        descalings = .value(Example.descalings)
        armCleanings = .value(9)
        counters = .value([
            0: 4_212_000, 1: 3_960_000, 3: 486, 4: 61, 5: 398, 6: 212, 7: 18, 8: 183, 10: 340, 11: 96, 12: 377, 13: 1204,
            14: 903, 15: 1388, 17: 9, 18: 1290, 19: 41, 20: 310, 21: 254, 22: 12, 23: 0, 24: 27, 25: 11
        ])
        durations = Example.durations
        measuredSecondsAhead = page.hasPrefix("log") ? nil : 0
        minutesAhead = page == "log-set" ? 25 : 0
        if page == "log-found" { measuredSecondsAhead = 1500 }
        if page == "log-failed" {
            foundClock = clockFinder.learn(Example.faults, askedAt: Date(), known: foundClock)
        }
        if page == "report-long" || page == "report-short" {
            errors = .value(Example.manyFaults)
            measuredSecondsAhead = 1500
        }
        for setting in settingsToShow { settings[StoredSetting(setting)] = .value((setting.maximum + 1) / 2) }
        settings[StoredSetting(.common(.demoMode))] = .value(0)
        if page == "demomode-on" {
            // Switched on while the page is shown, so that the picture has to change.
            Task {
                try? await Task.sleep(for: .seconds(1))
                settings[StoredSetting(.common(.demoMode))] = .value(1)
            }
        }
        for item in sessionItems { session[item] = .value((Setting.profile(item).maximum + 1) / 2) }
        if page == "calibrate" {
            lidCalibration = LidCalibration(before: 9)
            isCalibratingLid = true
        }
        if page == "lid" || page == "armpos" {
            unfinished.adjustment = .init(part: page == "lid" ? .lid : .showerArm, calculated: 11)
            canMovePart = true
        }
        backups = page == "backup" ? [Example.backup] : []
        if page == "arm" { unfinished.armSteps = 1 }
    }
}
#endif
