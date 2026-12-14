import Foundation
import ServiceManagement

/// Login-item registration. Default is off: nothing is registered until the user
/// turns it on from the menu.
enum AutoStart {
    static var service: SMAppService { SMAppService.mainApp }

    static var isEnabled: Bool { service.status == .enabled }

    static var statusText: String {
        switch service.status {
        case .notRegistered: return "꺼짐"
        case .enabled: return "켜짐"
        case .requiresApproval: return "시스템 설정에서 승인 필요"
        case .notFound: return "앱을 찾을 수 없음"
        @unknown default: return "알 수 없음"
        }
    }

    /// Returns an error message, or nil on success.
    @discardableResult
    static func set(enabled: Bool) -> String? {
        do {
            if enabled {
                if service.status != .enabled { try service.register() }
            } else {
                if service.status == .enabled { try service.unregister() }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    static func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// `DuplexSwitch --autostart [status|on|off]`, used to verify the toggle
    /// without clicking through the menu.
    static func run(_ arguments: [String]) -> Int32 {
        let action = arguments.drop { $0 != "--autostart" }.dropFirst().first ?? "status"

        switch action {
        case "status":
            print("자동 실행: \(statusText)")
        case "on", "off":
            if let error = set(enabled: action == "on") {
                print("실패: \(error)")
                return 1
            }
            print("자동 실행: \(statusText)")
        default:
            print("사용법: DuplexSwitch --autostart [status|on|off]")
            return 2
        }
        return 0
    }
}
