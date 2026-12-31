import Foundation

/// How far the toilet's clock is wrong, as the app has worked it out.
public struct FoundClock: Codable, Equatable, Sendable {
    public private(set) var secondsAhead: TimeInterval?
    /// The last new fault could not be compared, and nothing is known.
    public private(set) var hasFailed = false
    /// Two faults have agreed on it.
    var isSure = false
    /// What one fault said against a value that is sure.
    var other: TimeInterval?

    public init() {}

    fileprivate init(secondsAhead: TimeInterval?, hasFailed: Bool = false, isSure: Bool = false) {
        self.secondsAhead = secondsAhead
        self.hasFailed = hasFailed
        self.isSure = isSure
    }
}

/// Works out how far the toilet's own clock is wrong. A Mera Comfort does not say what its
/// clock is, but it writes the time on every fault it stores. A fault of the shower comes
/// within seconds of the end of a shower, one of the dryer when the dryer stops, and the app
/// sees when that is while it is connected. So the first new fault after one tells the
/// difference. Nothing is guessed: when showers and faults can be paired in more than one
/// way, what was known before stays.
public struct ClockFinder: Sendable {
    private enum Kind: Sendable {
        case shower, dryer

        /// The part of the toilet is the first byte of a code: 04 shower unit, 07 hot water,
        /// 0F flow heater; 06 dryer module, 0E dryer unit.
        init?(code: Int) {
            switch code >> 8 {
            case 0x04, 0x07, 0x0F: self = .shower
            case 0x06, 0x0E: self = .dryer
            default: return nil
            }
        }
    }

    private struct Run: Sendable {
        let kind: Kind
        let start: Date
        var end: Date?
    }

    /// A fault this long before or after a run belongs to it.
    private static let slack: TimeInterval = 60
    /// A fault is written up to this long after its run.
    private static let late: TimeInterval = 20
    private static let largestError: TimeInterval = 30 * 86400
    /// 2015: a toilet that counts seconds in use keeps no time.
    private static let firstDate = Date(timeIntervalSince1970: 1_420_070_400)
    private static let mostRuns = 20

    private var runs: [Run] = []
    /// The last reading of the faults since the toilet could be followed.
    private var readAt: Date?
    /// Since when every run has been seen.
    private var followedSince: Date?

    public init() {}

    /// After every reading of the status. True when a shower or the dryer has just stopped.
    public mutating func follow(shower: Bool, dryer: Bool, at now: Date) -> Bool {
        if followedSince == nil { followedSince = now }
        let first = follow(.shower, shower, now)
        let second = follow(.dryer, dryer, now)
        return first || second
    }

    private mutating func follow(_ kind: Kind, _ isOn: Bool, _ now: Date) -> Bool {
        let running = runs.firstIndex { $0.kind == kind && $0.end == nil }
        if isOn, running == nil { runs = Array((runs + [Run(kind: kind, start: now)]).suffix(Self.mostRuns)) }
        guard !isOn, let open = running else { return false }
        runs[open].end = now
        return true
    }

    /// The toilet could not be followed for a while: a run, or when it ended, may be missed.
    public mutating func lost() {
        runs = []
        readAt = nil
        followedSince = nil
    }

    /// After a reading asked for at `askedAt`. `fresh` are the faults that were not in the one before.
    public mutating func learn(_ fresh: [ErrorEvent], askedAt: Date, known: FoundClock) -> FoundClock {
        let from = readAt
        // The fault of a run that ended just before may still come.
        let read = askedAt.addingTimeInterval(-Self.late)
        // One from before the toilet was followed may come too.
        readAt = followedSince.map { $0 <= read } == true ? read : nil
        let result = from.flatMap { compare(fresh, known: known.secondsAhead, from: $0) }
        runs.removeAll { run in run.end.map { $0 <= read } ?? false }

        guard let learned = result else {
            let isDated = fresh.contains { ($0.date ?? .distantPast) >= Self.firstDate }
            return known.secondsAhead == nil && isDated ? FoundClock(secondsAhead: nil, hasFailed: true) : known
        }
        let fits = learned == known.secondsAhead
        let isAgain = known.other.map { abs($0 - learned) <= Self.slack } ?? false
        if known.isSure, !fits, !isAgain {
            // What two faults agreed on is not given up for one, which may come from outside a run.
            var kept = known
            kept.other = learned
            return kept
        }
        return FoundClock(secondsAhead: learned, isSure: fits)
    }

    private func compare(_ fresh: [ErrorEvent], known: TimeInterval?, from: Date) -> TimeInterval? {
        let faults = fresh.compactMap { fault -> (at: Date, kind: Kind)? in
            guard let at = fault.date, at >= Self.firstDate, let kind = Kind(code: fault.code) else { return nil }
            return (at, kind)
        }
        let ended = runs.compactMap { run -> (kind: Kind, start: Date, end: Date)? in
            guard let end = run.end, end >= from else { return nil }
            return (run.kind, run.start, end)
        }
        // Still right: no reason to move the times about by some seconds.
        if let known, faults.contains(where: { fault in
            ended.contains { $0.kind == fault.kind && abs(fault.at.timeIntervalSince($0.end) - known) <= Self.slack }
        }) { return known }
        // One that still runs, as far as the app has seen, may have written the fault.
        if runs.contains(where: { run in run.end == nil && faults.contains { $0.kind == run.kind } }) { return nil }

        func fits(_ ahead: TimeInterval) -> Int {
            faults.filter { fault in
                let at = fault.at.addingTimeInterval(-ahead)
                return ended.contains {
                    $0.kind == fault.kind && at >= $0.start.addingTimeInterval(-Self.slack)
                        && at <= $0.end.addingTimeInterval(Self.slack)
                }
            }.count
        }
        let ways = faults.flatMap { fault in
            ended.filter { $0.kind == fault.kind }.map { fault.at.timeIntervalSince($0.end) }
        }
        .filter { abs($0) < Self.largestError }
        .map { (ahead: $0, fits: fits($0)) }
        let most = ways.map(\.fits).max() ?? 0
        let best = ways.filter { $0.fits == most }.map(\.ahead)
        guard let least = best.min(), let last = best.max(), last - least <= Self.slack else { return nil }
        // The last fault is the one at the end of the run.
        return last
    }
}
