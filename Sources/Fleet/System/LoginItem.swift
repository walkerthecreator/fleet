import Foundation
import ServiceManagement

/// Launch-at-login, via the modern SMAppService API.
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Registration fails for a bundle macOS will not vouch for — an unsigned
    /// build, or one still sitting in a build directory. The caller surfaces
    /// that rather than silently leaving the toggle in a lying state.
    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
