import Foundation

/// `DuplexSwitch --probe` prints what the app detects for every queue and exits.
/// Used to check the lpoptions parsing without clicking through the menu.
enum Probe {
    @MainActor
    static func run() -> Int32 {
        let lpstat = "/usr/bin/lpstat"
        let lpoptions = "/usr/bin/lpoptions"

        let printers = PrinterController.fetchPrinterNames()

        guard !printers.isEmpty else {
            print("등록된 프린터가 없습니다.")
            return 1
        }

        for printer in printers {
            let capabilities = Shell.run(lpoptions, ["-p", printer, "-l"])
            let settings = Shell.run(lpoptions, ["-p", printer])

            guard let capability = OptionChannel.detect(fromCapabilities: capabilities.stdout) else {
                if !capabilities.succeeded {
                    print("\(printer)\t오류: \(capabilities.errorMessage)")
                } else {
                    print("\(printer)\t단면/양면 옵션 없음")
                }
                continue
            }

            let stored = capability.channel.storedValue(inSettings: settings.stdout)
            let value = stored ?? capability.defaultValue ?? "-"
            let source = stored != nil ? "사용자 설정" : "프린터 기본"
            let mode = DuplexMode(optionValue: value, channel: capability.channel)?.title(for: capability.channel) ?? "알 수 없음"
            print("\(printer)\t\(capability.channel.rawValue)=\(value) (\(source))\t\(mode)")
        }
        return 0
    }
}
