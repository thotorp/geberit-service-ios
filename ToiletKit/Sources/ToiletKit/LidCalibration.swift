import Foundation

/// The last calibration of the lid that was started from the app: the day, and the stored maximum
/// position before and after it. The calibration can change that position without anybody choosing
/// one, and the toilet does not tell of it.
///
/// Nor does it tell when it is finished. So the position after it is the first one the toilet tells
/// once the owner has confirmed that the lid has stopped, or once it has had its time.
public struct LidCalibration: Codable, Equatable, Sendable {
    /// Long enough for the lid to have stopped, also when nobody has said so.
    public static let settleTime: TimeInterval = 5 * 60

    public let date: Date
    /// nil when it is not known.
    public let before: Int?
    public private(set) var after: Int?
    /// Whether the position after it has still to be told.
    public private(set) var isWaiting = true
    private var isConfirmed = false

    /// The command was sent.
    public init(before: Int?, at date: Date = Date()) {
        self.date = date
        self.before = before
    }

    /// The owner has confirmed that the lid has stopped.
    public mutating func confirm() {
        if isWaiting { isConfirmed = true }
    }

    /// How long the lid may still be moving. nil when somebody has said that it has stopped, or it has had its time.
    public func timeLeft(at now: Date = Date()) -> TimeInterval? {
        let left = Self.settleTime - now.timeIntervalSince(date)
        return isWaiting && !isConfirmed && left > 0 ? min(left, Self.settleTime) : nil
    }

    /// The toilet has told its stored position.
    public mutating func read(_ position: Int, at now: Date = Date()) {
        guard isWaiting, isConfirmed || now.timeIntervalSince(date) >= Self.settleTime else { return }
        after = position
        isWaiting = false
    }

    /// A position was chosen by hand: what is stored from here on says nothing about the calibration.
    public mutating func positionWasChosen() { isWaiting = false }
}
