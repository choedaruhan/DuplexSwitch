import Foundation

/// The duplex capability of one queue: which option name it uses, and the
/// printer's own default when the user has not overridden it.
struct DuplexCapability: Sendable {
    let channel: OptionChannel
    let defaultValue: String?
}

/// How a queue expresses duplexing. There is no single CUPS option name for it:
/// PostScript/PPD queues usually expose `Duplex`, IPP queues expose `sides`, and
/// Canon drivers use `CNDuplex` (which only has 1-sided vs 2-sided).
enum OptionChannel: String, Codable, Sendable {
    case sides = "sides"
    case duplex = "Duplex"
    case canon = "CNDuplex"

    /// Options are checked in this order; the first match wins.
    static let detectionOrder: [OptionChannel] = [.sides, .duplex, .canon]

    var supportedModes: [DuplexMode] {
        switch self {
        case .sides, .duplex: return [.simplex, .longEdge, .shortEdge]
        case .canon: return [.simplex, .longEdge]
        }
    }

    /// Reads `lpoptions -p X -l` output. A capability line looks like
    /// `Duplex/Duplex: *None DuplexNoTumble DuplexTumble`, where `*` marks the
    /// current printer default.
    static func detect(fromCapabilities output: String) -> DuplexCapability? {
        for line in output.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].split(separator: "/").first.map(String.init) ?? ""
            guard let channel = OptionChannel(rawValue: name),
                  detectionOrder.contains(channel)
            else { continue }

            let tokens = line[line.index(after: colon)...].split(separator: " ")
            let marked = tokens.first { $0.hasPrefix("*") }
            let value = marked.map { String($0.dropFirst()) } ?? tokens.first.map(String.init)
            return DuplexCapability(channel: channel, defaultValue: value)
        }
        return nil
    }

    /// Reads the current value out of `lpoptions -p X` output, which is a flat
    /// list like `copies=1 sides=one-sided`. Only user overrides appear here;
    /// the printer default lives in the capability line.
    func storedValue(inSettings output: String) -> String? {
        let key = "\(rawValue)="
        return output
            .split(whereSeparator: { $0 == " " || $0 == "\n" })
            .first { $0.hasPrefix(key) }
            .map { String($0.dropFirst(key.count)) }
    }
}

enum DuplexMode: String, CaseIterable, Codable, Sendable {
    case simplex
    case longEdge
    case shortEdge

    /// `nil` when the queue cannot express this mode.
    func optionValue(for channel: OptionChannel) -> String? {
        switch (self, channel) {
        case (.simplex, .sides): return "one-sided"
        case (.longEdge, .sides): return "two-sided-long-edge"
        case (.shortEdge, .sides): return "two-sided-short-edge"
        case (.simplex, .duplex): return "None"
        case (.longEdge, .duplex): return "DuplexNoTumble"
        case (.shortEdge, .duplex): return "DuplexTumble"
        case (.simplex, .canon): return "None"
        case (.longEdge, .canon): return "DuplexFront"
        case (.shortEdge, .canon): return nil
        }
    }

    init?(optionValue: String, channel: OptionChannel) {
        switch (optionValue, channel) {
        case ("one-sided", .sides), ("None", .duplex), ("None", .canon):
            self = .simplex
        case ("two-sided-long-edge", .sides), ("DuplexNoTumble", .duplex), ("DuplexFront", .canon):
            self = .longEdge
        case ("two-sided-short-edge", .sides), ("DuplexTumble", .duplex):
            self = .shortEdge
        default:
            return nil
        }
    }

    /// `CNDuplex` has no long/short edge choice, so the long-edge mode simply
    /// means "2-sided" there.
    func title(for channel: OptionChannel) -> String {
        if channel == .canon, self == .longEdge { return "양면" }
        switch self {
        case .simplex: return "단면"
        case .longEdge: return "양면 (긴 쪽)"
        case .shortEdge: return "양면 (짧은 쪽)"
        }
    }
}
