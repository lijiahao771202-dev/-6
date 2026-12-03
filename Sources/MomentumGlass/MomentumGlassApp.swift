import AppKit
import SwiftUI

@MainActor
final class AppCoordinator: ObservableObject {
    static let shared = AppCoordinator()

    let store: GoalStore
    private let widgetManager: DesktopWidgetManager
    private let toastController: ToastWindowController
    private let celebrationController: FullScreenCelebrationController
    private let reminderManager: ReminderManager
    private var didStart = false

    private init() {
        let store = GoalStore()
        self.store = store
        self.widgetManager = DesktopWidgetManager(store: store)
        self.toastController = ToastWindowController()
        self.celebrationController = FullScreenCelebrationController()
        self.reminderManager = ReminderManager(store: store)

        DispatchQueue.main.async { [weak self] in
            self?.start()
        }
    }

    func previewReminder(openingCard: Bool) {
        reminderManager.showPreview(openingCard: openingCard)
    }

    func handleIncomingURL(_ url: URL) {
        start()
        guard url.scheme == "momentumglass" else { return }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = Dictionary(
            uniqueKeysWithValues: (components?.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let val = item.value else { return nil }
                return (item.name, val)
            }
        )

        switch url.host {
        case "reload":
            store.reloadFromDisk()

        case "remind":
            store.reloadFromDisk()
            let title = (query["title"] ?? "").replacingOccurrences(of: "+", with: " ")
            let subtitle = (query["subtitle"] ?? "").replacingOccurrences(of: "+", with: " ")
            let goal = query["goal"]
            reminderManager.showAgentReminder(title: title, subtitle: subtitle, goalIDString: goal)

        case "remind-todo":
            store.reloadFromDisk()
            let title = (query["title"] ?? "").replacingOccurrences(of: "+", with: " ")
            let subtitle = (query["subtitle"] ?? "").replacingOccurrences(of: "+", with: " ")
            let todoQuery = query["todo"]
            let subtaskQuery = query["subtask"]
            reminderManager.showAgentTodoReminder(title: title, subtitle: subtitle, todoQuery: todoQuery, subtaskQuery: subtaskQuery)

        case "complete-todo":
            store.reloadFromDisk()
            let parts = url.path.split(separator: "/").map(String.init)
            if let first = parts.first, let todoID = UUID(uuidString: first) {
                if parts.count >= 2, let subID = UUID(uuidString: parts[1]) {
                    store.toggleSubtask(todoID: todoID, subtaskID: subID)
                } else {
                    store.toggleTodo(id: todoID)
                }
            }

        case "increment":
            let idString = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if let uuid = UUID(uuidString: idString) {
                store.selectGoal(uuid)
                store.increment(goalID: uuid, by: nil, showToast: false)
            } else {
                store.incrementActive(showToast: false)
            }

        default:
            break
        }
    }

    func start() {
        guard !didStart else { return }
        didStart = true

        // 设为菜单栏 + 桌面组件模式（不占用 Dock 栏）
        NSApp.setActivationPolicy(.accessory)

        store.onCelebrationTriggered = { [weak self] event in
            self?.celebrationController.celebrate(event: event)
        }

        store.onToastRequested = { [weak self] event in
            self?.toastController.show(event: event)
        }

        store.onDesktopWidgetVisibilityChanged = { [weak self] visible in
            self?.widgetManager.setMainVisible(visible)
        }

        store.onDesktopWidgetLayoutChanged = { [weak self] in
            self?.widgetManager.updateAllLayouts()
        }

        store.onWindowLevelChanged = { [weak self] mode in
            self?.widgetManager.applyMainWindowLevel(mode)
        }

        store.onDetachedGroupWindowsChanged = { [weak self] ids in
            self?.widgetManager.syncDetachedGroupWindows(ids)
        }

        store.onDetachedTodoWindowChanged = { [weak self] detached in
            self?.widgetManager.syncDetachedTodoWindow(detached)
        }

        store.onDetachedTodoItemWindowsChanged = { [weak self] ids in
            self?.widgetManager.syncDetachedTodoItemWindows(ids)
        }

        store.onDetachedTodoCategoryWindowsChanged = { [weak self] ids in
            self?.widgetManager.syncDetachedTodoCategoryWindows(ids)
        }

        widgetManager.start()

        // 启动每日温柔提醒 & 临门一脚提醒调度器
        reminderManager.start()

        // 注册全局快捷键：⌥⇧= (当前目标) + ⌥⇧1/2/3 (前三个目标)
        GlobalHotkeyManager.shared.registerHotKeys(
            onActive: { [weak self] in
                Task { @MainActor in
                    self?.store.incrementActive(showToast: true)
                }
            },
            onIndex: { [weak self] idx in
                Task { @MainActor in
                    self?.store.incrementGoalAtIndex(idx, showToast: true)
                }
            }
        )
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onLaunch: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        onLaunch?()
        Task { @MainActor in
            AppCoordinator.shared.start()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            Task { @MainActor in
                AppCoordinator.shared.handleIncomingURL(url)
            }
        }
    }
}

@main
struct MomentumGlassApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var coordinator = AppCoordinator.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(
                store: coordinator.store,
                onPreviewReminder: { openingCard in
                    coordinator.previewReminder(openingCard: openingCard)
                }
            )
            .onAppear {
                coordinator.start()
            }
        } label: {
            MenuBarStatusLabel(store: coordinator.store)
                .onAppear {
                    appDelegate.onLaunch = { [weak coordinator] in
                        Task { @MainActor in
                            coordinator?.start()
                        }
                    }
                    coordinator.start()
                }
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarStatusLabel: View {
    @ObservedObject var store: GoalStore

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "drop.fill")
            if let group = store.activeGroup, store.displayMode == .focusGroup {
                Text("\(group.title) \(store.groupPercentageText(for: group.id))")
                    .monospacedDigit()
            } else if let goal = store.activeGoal {
                Text(goal.isUnlimited ? "\(goal.currentCount)" : "\(goal.currentCount)/\(goal.targetCount)")
                    .monospacedDigit()
            }
        }
    }
}
