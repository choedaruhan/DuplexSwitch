import AppKit

@main
@MainActor
enum DuplexSwitchMain {
    static func main() {
        if CommandLine.arguments.contains("--probe") {
            exit(Probe.run())
        }
        if CommandLine.arguments.contains("--autostart") {
            exit(AutoStart.run(CommandLine.arguments))
        }
        if CommandLine.arguments.contains("--preset") {
            let controller = PrinterController()
            let store = PresetStore()
            exit(PresetCommands.run(CommandLine.arguments, store: store, controller: controller))
        }

        let application = NSApplication.shared
        // NSApplication only holds its delegate weakly, so the local binding here
        // must outlive `run()`.
        let delegate = AppDelegate()
        application.delegate = delegate

        // LSUIElement in Info.plist keeps it out of the Dock; .accessory does the
        // same when the binary is launched directly (swift run) instead.
        application.setActivationPolicy(.accessory)
        application.run()
        withExtendedLifetime(delegate) {}
    }
}
