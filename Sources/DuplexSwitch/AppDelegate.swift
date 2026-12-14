import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = PrinterController()
    private let presets = PresetStore()
    private let menu = NSMenu()
    private var statusItem: NSStatusItem?
    private var lastSymbol: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "printer",
            accessibilityDescription: "단면·양면 인쇄 설정"
        )
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusItem = item

        controller.onChange = { [weak self] in
            self?.rebuildMenu()
        }
        presets.onChange = { [weak self] in
            self?.rebuildMenu()
        }
        controller.refresh()
        rebuildMenu()
        NSLog(
            "DuplexSwitch: status item ready, %d printers, %d menu items, state=%@",
            controller.printers.count,
            menu.items.count,
            controller.statusLine ?? "-"
        )
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        controller.refresh()
    }

    // MARK: - Menu

    private func rebuildMenu() {
        menu.removeAllItems()

        if controller.printers.isEmpty {
            menu.addItem(disabled("등록된 프린터가 없습니다."))
        } else {
            menu.addItem(.sectionHeader(title: "프린터"))
            for printer in controller.printers {
                let item = NSMenuItem(title: printer, action: #selector(choosePrinter(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = printer
                item.state = printer == controller.selectedPrinter ? .on : .off
                if printer == controller.defaultPrinter {
                    item.image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: "시스템 기본 프린터")
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let canChange = controller.currentChannel != nil
        if controller.availableModes.isEmpty {
            // Still loading capabilities, or the queue has nothing to offer.
            if controller.statusLine == nil {
                menu.addItem(.sectionHeader(title: "인쇄 방식"))
                menu.addItem(disabled("불러오는 중…"))
            }
        } else {
            menu.addItem(.sectionHeader(title: "인쇄 방식"))
            for mode in controller.availableModes {
                guard let channel = controller.currentChannel else { break }
                let item = NSMenuItem(title: mode.title(for: channel), action: #selector(chooseMode(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = mode.rawValue
                item.isEnabled = canChange
                item.state = mode == controller.currentMode ? .on : .off
                menu.addItem(item)
            }
        }

        if let status = controller.statusLine {
            let item = disabled(status)
            if controller.messageIsError {
                item.attributedTitle = NSAttributedString(
                    string: status,
                    attributes: [.foregroundColor: NSColor.systemRed]
                )
            }
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "프리셋"))

        if presets.presets.isEmpty {
            menu.addItem(disabled("아직 없음 — 아래에서 현재 설정을 추가"))
        } else {
            for preset in presets.presets {
                let missing = !controller.printerExists(preset.printer)
                let item = NSMenuItem(
                    title: missing ? "\(preset.title) (프린터 없음)" : preset.title,
                    action: #selector(applyPresetItem(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.isEnabled = !missing
                item.representedObject = preset.id.uuidString
                menu.addItem(item)
            }
        }

        let addPresetItem = NSMenuItem(title: "현재 설정을 프리셋으로 추가", action: #selector(addCurrentPreset), keyEquivalent: "")
        addPresetItem.target = self
        addPresetItem.isEnabled = controller.currentChannel != nil
            && controller.currentMode != nil
            && presets.presets.count < PresetStore.maxPresets
        menu.addItem(addPresetItem)

        let presetDefaultItem = NSMenuItem(
            title: "프리셋 적용 시 기본 프린터도 변경",
            action: #selector(togglePresetDefaultPrinter),
            keyEquivalent: ""
        )
        presetDefaultItem.target = self
        presetDefaultItem.state = PresetSettings.setsDefaultPrinterOnApply ? .on : .off
        menu.addItem(presetDefaultItem)

        if !presets.presets.isEmpty {
            let deleteMenu = NSMenu()
            deleteMenu.autoenablesItems = false
            for preset in presets.presets {
                let item = NSMenuItem(title: preset.title, action: #selector(deletePresetItem(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = preset.id.uuidString
                deleteMenu.addItem(item)
            }
            let deleteItem = NSMenuItem(title: "프리셋 삭제", action: nil, keyEquivalent: "")
            deleteItem.submenu = deleteMenu
            menu.addItem(deleteItem)
        }

        menu.addItem(.separator())
        let refreshItem = NSMenuItem(title: "새로 고침", action: #selector(refresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let autoItem = NSMenuItem(
            title: AutoStart.service.status == .requiresApproval ? "로그인 시 자동 실행 (승인 필요)" : "로그인 시 자동 실행",
            action: #selector(toggleAutoLaunch),
            keyEquivalent: ""
        )
        autoItem.target = self
        autoItem.state = AutoStart.isEnabled ? .on : .off
        menu.addItem(autoItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "종료", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        updateStatusItem()

        if ProcessInfo.processInfo.environment["DUPLEX_SWITCH_LOG_MENU"] != nil {
            let titles = menu.items.map { item -> String in
                if item.isSeparatorItem { return "---" }
                let mark = item.state == .on ? "*" : ""
                return "\(mark)\(item.title)"
            }
            NSLog("DuplexSwitch: menu → %@", titles.joined(separator: " | "))
        }
    }

    private func updateStatusItem() {
        let isDuplex: Bool
        switch controller.currentMode {
        case .longEdge, .shortEdge: isDuplex = true
        default: isDuplex = false
        }

        let symbol = isDuplex ? "printer.fill" : "printer"
        let description = controller.modeSummary ?? "단면·양면 인쇄 설정"
        statusItem?.button?.image = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: description
        )
        statusItem?.button?.toolTip = controller.statusLine

        if symbol != lastSymbol {
            lastSymbol = symbol
            NSLog("DuplexSwitch: icon -> %@ (%@)", symbol, description)
        }
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    // MARK: - Presets

    private func applyPreset(_ preset: Preset) {
        controller.select(preset.printer)
        controller.apply(
            preset.mode,
            using: preset.channel,
            for: preset.printer,
            setDefaultPrinter: PresetSettings.setsDefaultPrinterOnApply
        )
        rebuildMenu()
    }

    @objc private func applyPresetItem(_ sender: NSMenuItem) {
        guard let preset = preset(from: sender) else { return }
        applyPreset(preset)
    }

    @objc private func deletePresetItem(_ sender: NSMenuItem) {
        guard let preset = preset(from: sender) else { return }
        presets.remove(id: preset.id)
    }

    @objc private func togglePresetDefaultPrinter() {
        PresetSettings.setsDefaultPrinterOnApply.toggle()
        rebuildMenu()
    }

    @objc private func addCurrentPreset() {
        guard let channel = controller.currentChannel, let mode = controller.currentMode else { return }

        guard let preset = presets.add(printer: controller.selectedPrinter, channel: channel, mode: mode) else {
            controller.setMessage("프리셋은 최대 \(PresetStore.maxPresets)개까지 만들 수 있습니다.", isError: true)
            rebuildMenu()
            return
        }
        controller.setMessage("프리셋 추가: \(preset.title)", isError: false)
        rebuildMenu()
    }

    private func preset(from item: NSMenuItem) -> Preset? {
        guard let raw = item.representedObject as? String, let id = UUID(uuidString: raw) else { return nil }
        return presets.presets.first { $0.id == id }
    }

    // MARK: - Actions

    @objc private func choosePrinter(_ sender: NSMenuItem) {
        guard let printer = sender.representedObject as? String else { return }
        controller.select(printer)
    }

    @objc private func chooseMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = DuplexMode(rawValue: raw)
        else { return }
        controller.apply(mode)
    }

    @objc private func refresh() {
        controller.refresh()
    }

    @objc private func toggleAutoLaunch() {
        let enable = !AutoStart.isEnabled

        if let error = AutoStart.set(enabled: enable) {
            controller.setMessage("자동 실행 설정에 실패했습니다: \(error)", isError: true)
            if AutoStart.service.status == .requiresApproval {
                AutoStart.openSettings()
            }
        } else {
            controller.setMessage(
                enable ? "로그인 시 자동 실행을 켰습니다." : "로그인 시 자동 실행을 껐습니다.",
                isError: false
            )
        }
        rebuildMenu()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
