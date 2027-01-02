import Foundation

/// When a change happened: `<ms, 16 digits>-<counter, 4>-<device, 8 of [a-z0-9]>` (docs/SYNC.md of Bitácora).
/// Compared as text they sort by time, then by counter; the device breaks ties.
struct HLC: Equatable {
    var milliseconds: Int
    var counter: Int
    var device: String

    init(milliseconds: Int, counter: Int = 0, device: String) {
        self.milliseconds = milliseconds
        self.counter = counter
        self.device = device
    }

    init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].utf8.count == 16, parts[1].utf8.count == 4, parts[2].utf8.count == 8,
              parts[0].utf8.allSatisfy(Self.isDigit), parts[1].utf8.allSatisfy(Self.isDigit),
              let milliseconds = Int(parts[0]), let counter = Int(parts[1]) else { return nil }
        self.init(milliseconds: milliseconds, counter: counter, device: String(parts[2]))
    }

    var text: String {
        func pad(_ value: Int, _ width: Int) -> String {
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return "\(pad(milliseconds, 16))-\(pad(counter, 4))-\(device)"
    }

    var date: Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

    /// The mark of a change made at `date` to a record whose latest known mark is `previous`. It is always later:
    /// whoever made the change was looking at that version, even if the clock was behind.
    static func after(_ previous: String?, at date: Date, device: String) -> String {
        let milliseconds = max(0, Int(date.timeIntervalSince1970 * 1000))
        guard let last = previous.flatMap(HLC.init), last.milliseconds >= milliseconds else {
            return HLC(milliseconds: milliseconds, device: device).text
        }
        return last.counter < 9999
            ? HLC(milliseconds: last.milliseconds, counter: last.counter + 1, device: device).text
            : HLC(milliseconds: last.milliseconds + 1, device: device).text
    }

    static func newDevice() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<8).map { _ in alphabet.randomElement()! })
    }

    private static func isDigit(_ byte: UInt8) -> Bool { (48...57).contains(byte) }
}
