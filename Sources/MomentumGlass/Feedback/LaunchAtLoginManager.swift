import Foundation
import ServiceManagement

/// macOS 原生开机自动启动管理（SMAppService）
@MainActor
final class LaunchAtLoginManager: ObservableObject {
    static let shared = LaunchAtLoginManager()

    @Published private(set) var isEnabled: Bool = false

    private init() {
        refresh()
    }

    func refresh() {
        isEnabled = (SMAppService.mainApp.status == .enabled)
    }

    func toggle() {
        do {
            if isEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            // 某些非 /Applications 运行路径可能拒绝注册，忽略不崩溃
        }
        refresh()
    }
}
