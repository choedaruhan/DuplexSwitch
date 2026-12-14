import Foundation

enum PresetSettings {
    /// When on, applying a preset also makes that printer the system default.
    static var setsDefaultPrinterOnApply: Bool {
        get { UserDefaults.standard.bool(forKey: "presets.setDefaultPrinter") }
        set { UserDefaults.standard.set(newValue, forKey: "presets.setDefaultPrinter") }
    }
}

struct Preset: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var printer: String
    var channel: OptionChannel
    var mode: DuplexMode
    /// Menu order. Fixed slots keep the list stable between launches.
    var slot: Int

    var title: String {
        "\(printer) · \(mode.title(for: channel))"
    }

    private enum CodingKeys: String, CodingKey {
        case id, printer, channel, mode, slot
        case legacySlot = "hotKeyDigit"
    }

    init(printer: String, channel: OptionChannel, mode: DuplexMode, slot: Int) {
        self.printer = printer
        self.channel = channel
        self.mode = mode
        self.slot = slot
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        printer = try container.decode(String.self, forKey: .printer)
        channel = try container.decode(OptionChannel.self, forKey: .channel)
        mode = try container.decode(DuplexMode.self, forKey: .mode)
        // Older saves used "hotKeyDigit" for the same ordering value.
        slot = try container.decodeIfPresent(Int.self, forKey: .slot)
            ?? (try container.decodeIfPresent(Int.self, forKey: .legacySlot))
            ?? 1
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(printer, forKey: .printer)
        try container.encode(channel, forKey: .channel)
        try container.encode(mode, forKey: .mode)
        try container.encode(slot, forKey: .slot)
    }
}

/// Presets live in UserDefaults as JSON. Deleting is by id so editing a preset
/// later stays possible.
@MainActor
final class PresetStore {
    static let maxPresets = 20
    private static let key = "presets.v1"

    private(set) var presets: [Preset] = []
    var onChange: (() -> Void)?

    init() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let decoded = try? JSONDecoder().decode([Preset].self, from: data)
        else { return }
        presets = decoded.sorted { $0.slot < $1.slot }
    }

    /// One preset per printer: adding again replaces the old entry.
    @discardableResult
    func add(printer: String, channel: OptionChannel, mode: DuplexMode) -> Preset? {
        guard !printer.isEmpty else { return nil }
        presets.removeAll { $0.printer == printer }
        guard let slot = (1...Self.maxPresets).first(where: { slot in !presets.contains { $0.slot == slot } }) else {
            return nil
        }
        let preset = Preset(printer: printer, channel: channel, mode: mode, slot: slot)
        presets.append(preset)
        presets.sort { $0.slot < $1.slot }
        save()
        return preset
    }

    func remove(id: UUID) {
        presets.removeAll { $0.id == id }
        save()
    }

    func removeAll() {
        presets.removeAll()
        save()
    }

    func preset(atSlot slot: Int) -> Preset? {
        presets.first { $0.slot == slot }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
        onChange?()
    }
}

/// `DuplexSwitch --preset [list|add|apply|clear]` for checking presets without
/// clicking through the menu.
@MainActor
enum PresetCommands {
    static func run(_ arguments: [String], store: PresetStore, controller: PrinterController) -> Int32 {
        let rest = Array(arguments.drop { $0 != "--preset" }.dropFirst())
        let action = rest.first ?? "list"

        switch action {
        case "list":
            guard !store.presets.isEmpty else {
                print("프리셋 없음")
                return 0
            }
            for preset in store.presets {
                print("\(preset.slot).\t\(preset.title)\t\(preset.channel.rawValue)")
            }
            return 0

        case "add":
            guard rest.count >= 3 else {
                print("사용법: --preset add <프린터> <simplex|longEdge|shortEdge>")
                return 2
            }
            let printer = rest[1]
            guard let mode = DuplexMode(rawValue: rest[2]) else {
                print("알 수 없는 모드: \(rest[2])")
                return 2
            }
            let capabilities = Shell.run("/usr/bin/lpoptions", ["-p", printer, "-l"])
            guard let capability = OptionChannel.detect(fromCapabilities: capabilities.stdout) else {
                print("이 프린터의 단면/양면 옵션을 찾지 못했습니다.")
                return 1
            }
            guard let preset = store.add(printer: printer, channel: capability.channel, mode: mode) else {
                print("프리셋을 추가하지 못했습니다 (최대 \(PresetStore.maxPresets)개).")
                return 1
            }
            print("추가: \(preset.title)")
            return 0

        case "apply":
            guard rest.count >= 2, let slot = Int(rest[1]), let preset = store.preset(atSlot: slot) else {
                print("사용법: --preset apply <번호>")
                return 2
            }
            controller.select(preset.printer)
            controller.apply(
                preset.mode,
                using: preset.channel,
                for: preset.printer,
                setDefaultPrinter: PresetSettings.setsDefaultPrinterOnApply
            )
            print(controller.statusLine ?? "-")
            return 0

        case "default":
            if let value = rest.dropFirst().first {
                guard ["on", "off"].contains(value) else {
                    print("사용법: --preset default [on|off]")
                    return 2
                }
                PresetSettings.setsDefaultPrinterOnApply = (value == "on")
            }
            print("프리셋 적용 시 기본 프린터 변경: \(PresetSettings.setsDefaultPrinterOnApply ? "켜짐" : "꺼짐")")
            return 0

        case "clear":
            store.removeAll()
            print("프리셋을 모두 지웠습니다.")
            return 0

        default:
            print("사용법: --preset [list|add|apply|clear]")
            return 2
        }
    }
}
