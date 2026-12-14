import Foundation

/// Owns all interaction with CUPS (`lpstat`, `lpoptions`) and caches just enough
/// that opening the menu stays fast.
@MainActor
final class PrinterController {
    private static let lpstat = "/usr/bin/lpstat"
    private static let lpoptions = "/usr/bin/lpoptions"
    private static let selectionKey = "selectedPrinter"

    private(set) var printers: [String] = []
    private(set) var defaultPrinter: String?
    private(set) var modes: [String: DuplexMode] = [:]
    private(set) var channels: [String: OptionChannel] = [:]
    private(set) var defaults: [String: String] = [:]
    private(set) var errors: [String: String] = [:]
    private(set) var unsupported: Set<String> = []
    private(set) var message: String?
    private(set) var messageIsError = false

    /// Called on the main thread whenever the displayed state changes.
    var onChange: (() -> Void)?

    private var loadingCapabilities: Set<String> = []

    var selectedPrinter: String = UserDefaults.standard.string(forKey: PrinterController.selectionKey) ?? ""

    var currentMode: DuplexMode? { modes[selectedPrinter] }
    var currentChannel: OptionChannel? { channels[selectedPrinter] }
    var availableModes: [DuplexMode] { currentChannel?.supportedModes ?? [] }

    /// Short label for the menu bar icon tooltip, e.g. "현재 기본값: 양면".
    var modeSummary: String? {
        guard let channel = currentChannel, let mode = currentMode else { return nil }
        return "현재 기본값: \(mode.title(for: channel))"
    }

    func setMessage(_ text: String, isError: Bool) {
        message = text
        messageIsError = isError
    }

    var statusLine: String? {
        if let message { return message }
        if let channel = currentChannel, let mode = currentMode {
            let current = mode.optionValue(for: channel).map { "\(channel.rawValue)=\($0)" } ?? channel.rawValue
            return "현재 기본값: \(mode.title(for: channel))  (\(current))"
        }
        if let error = errors[selectedPrinter] { return "가져오기 실패: \(error)" }
        if unsupported.contains(selectedPrinter) { return "이 프린터는 단면/양면 옵션을 제공하지 않습니다." }
        return nil
    }

    // MARK: - Reading state

    func refresh() {
        message = nil
        messageIsError = false

        printers = Self.fetchPrinterNames()

        // `lpstat -d` prints a localized sentence; the queue name is the last token.
        defaultPrinter = systemDefaultPrinterName().flatMap { printers.contains($0) ? $0 : nil }

        if !printers.contains(selectedPrinter) {
            select(printers.contains(defaultPrinter ?? "") ? (defaultPrinter ?? "") : (printers.first ?? ""))
        } else {
            refreshCurrentMode()
            loadCapabilitiesIfNeeded(for: selectedPrinter)
        }

        onChange?()
    }

    func select(_ printer: String) {        guard printer != selectedPrinter else {
            refreshCurrentMode()
            return
        }
        selectedPrinter = printer
        UserDefaults.standard.set(printer, forKey: Self.selectionKey)
        message = nil
        messageIsError = false
        refreshCurrentMode()
        loadCapabilitiesIfNeeded(for: printer)
        onChange?()
    }

    func apply(_ mode: DuplexMode) {
        guard let channel = currentChannel else { return }
        apply(mode, using: channel, for: selectedPrinter)
    }

    /// Applies to a specific printer, so presets do not depend on whatever is
    /// currently selected. `setDefaultPrinter` also makes it the system default.
    func apply(
        _ mode: DuplexMode,
        using channel: OptionChannel,
        for printer: String,
        setDefaultPrinter: Bool = false
    ) {
        guard !printer.isEmpty, let value = mode.optionValue(for: channel) else { return }

        // Queues get renamed when a printer is re-added in System Settings, so a
        // saved preset can point at a name that no longer exists.
        guard printerExists(printer) else {
            message = "프린터 '\(printer)'를 찾을 수 없습니다. 목록에서 프린터를 선택해 프리셋을 새로 추가하세요."
            messageIsError = true
            onChange?()
            return
        }

        let result = Shell.run(
            Self.lpoptions,
            ["-p", printer, "-o", "\(channel.rawValue)=\(value)"]
        )

        // Re-read instead of trusting our own write: some queues silently ignore the option.
        let readBack = Shell.run(Self.lpoptions, ["-p", printer])
        if printer == selectedPrinter {
            refreshCurrentMode()
        }

        if !result.succeeded {
            message = result.errorMessage.isEmpty ? "설정을 바꾸지 못했습니다." : result.errorMessage
            messageIsError = true
            onChange?()
            return
        }

        let stored = channel.storedValue(inSettings: readBack.stdout) ?? defaults[printer]
        let landed = stored.flatMap { DuplexMode(optionValue: $0, channel: channel) } == mode

        guard landed else {
            message = "프린터가 이 설정을 받아들이지 않았습니다."
            messageIsError = true
            onChange?()
            return
        }

        let modeTitle = mode.title(for: channel)

        // Only touch the system default once the duplex write is confirmed.
        if setDefaultPrinter {
            if let error = makeSystemDefault(printer) {
                message = "'\(modeTitle)' 설정은 적용됐지만 기본 프린터는 바꾸지 못했습니다: \(error)"
                messageIsError = true
                onChange?()
                return
            }
            defaultPrinter = printer
            message = "'\(printer)' 기본 프린터와 '\(modeTitle)' 설정을 적용했습니다."
        } else {
            message = printer == selectedPrinter
                ? "이제 기본값은 '\(modeTitle)'입니다."
                : "'\(printer)' 기본값은 '\(modeTitle)'입니다."
        }
        messageIsError = false
        onChange?()
    }

    /// Only queues registered with the scheduler (`lpstat -p`) are listed. Stale
    /// or merely discovered destinations in `lpstat -e` are not shown, because the
    /// print dialogs don't offer them either. Falls back to `-e` if `-p` is empty.
    static func fetchPrinterNames() -> [String] {
        let registered = Shell.run(lpstat, ["-p"])
        var names = registered.stdout
            .split(separator: "\n")
            .compactMap { line -> String? in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { return nil }
                return trimmed.split(separator: " ").first.map(String.init)
            }

        if names.isEmpty {
            names = Shell.run(lpstat, ["-e"]).stdout
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        return names
    }

    func printerExists(_ printer: String) -> Bool {
        let names: [String]
        names = printers.isEmpty ? Self.fetchPrinterNames() : printers
        return names.contains(printer)
    }

    private func systemDefaultPrinterName() -> String? {
        Shell.run(Self.lpstat, ["-d"]).stdout
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .last
            .map(String.init)
    }

    /// Returns an error message, or nil when the default printer really changed.
    private func makeSystemDefault(_ printer: String) -> String? {
        let result = Shell.run(Self.lpoptions, ["-d", printer])
        guard result.succeeded else {
            return result.errorMessage.isEmpty ? "lpoptions -d 실패" : result.errorMessage
        }

        // lpoptions accepts unknown queue names without complaining, so read it back.
        let current = systemDefaultPrinterName()
        guard current == printer else {
            return "기본 프린터가 '\(printer)'(으)로 바뀌지 않았습니다"
        }
        return nil
    }

    private func refreshCurrentMode() {
        guard !selectedPrinter.isEmpty else {
            message = printers.isEmpty ? "등록된 프린터가 없습니다." : nil
            messageIsError = false
            return
        }

        let settings = Shell.run(Self.lpoptions, ["-p", selectedPrinter])
        guard settings.succeeded else {
            message = settings.errorMessage
            messageIsError = true
            return
        }

        guard let channel = currentChannel else { return }
        let stored = channel.storedValue(inSettings: settings.stdout)
        let value = stored ?? defaults[selectedPrinter]
        modes[selectedPrinter] = value
            .flatMap { DuplexMode(optionValue: $0, channel: channel) } ?? .simplex
    }

    /// `lpoptions -l` takes over a second on a cold PPD, so the answer is cached
    /// and fetched off the main thread.
    private func loadCapabilitiesIfNeeded(for printer: String) {
        guard !printer.isEmpty,
              channels[printer] == nil,
              !unsupported.contains(printer),
              !loadingCapabilities.contains(printer)
        else { return }

        loadingCapabilities.insert(printer)
        let tool = Self.lpoptions
        Task.detached { [weak self] in
            let capabilities = Shell.run(tool, ["-p", printer, "-l"])
            let capability = OptionChannel.detect(fromCapabilities: capabilities.stdout)
            let error = capabilities.succeeded
                ? nil
                : (capabilities.errorMessage.isEmpty ? "이 프린터의 옵션을 읽지 못했습니다." : capabilities.errorMessage)
            await self?.storeCapabilities(for: printer, capability: capability, error: error)
        }
    }

    private func storeCapabilities(for printer: String, capability: DuplexCapability?, error: String?) {
        loadingCapabilities.remove(printer)
        if let capability {
            channels[printer] = capability.channel
            defaults[printer] = capability.defaultValue
            errors[printer] = nil
        } else if let error {
            errors[printer] = error
        } else {
            unsupported.insert(printer)
        }
        if printer == selectedPrinter {
            refreshCurrentMode()
        }
        onChange?()
    }
}
