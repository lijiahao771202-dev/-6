import AppKit
import SwiftUI

private final class TransparentWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// 单个桌面小组件实例的独立状态（支持主窗口、大目标独立窗、今日待办独立窗、待办分类独立窗、单条待办独立窗）
@MainActor
final class DesktopWidgetInstanceState: ObservableObject {
    let instanceKey: String
    let pinnedGroupID: UUID?          // 非 nil = 某个上位大目标专属独立小组件
    let isPinnedTodoWindow: Bool      // true = 「今日待办」全部列表专属独立小组件
    let pinnedTodoID: UUID?           // 非 nil = 某一条待办任务（及其子任务）专属独立小组件
    let pinnedTodoCategoryID: UUID?   // 非 nil = 某个待办专属分类独立小组件（如「研究生」）

    /// 当前窗口内选中的待办分类筛选（同步给小胶囊、顶栏和进度条！）
    @Published var activeTodoFilter: TodoCategoryFilter

    @Published var isMiniPillMode: Bool {
        didSet {
            if !isMiniPillMode {
                isPillHoverExpanded = false
            }
            UserDefaults.standard.set(isMiniPillMode, forKey: "MomentumGlass.\(instanceKey).miniPill")
        }
    }

    @Published var isPillHoverExpanded: Bool = false
    @Published var widgetAlignRight: Bool = true

    @Published var windowLevelMode: WidgetWindowLevelMode {
        didSet {
            UserDefaults.standard.set(windowLevelMode.rawValue, forKey: "MomentumGlass.\(instanceKey).level")
            onWindowLevelChanged?(windowLevelMode)
        }
    }

    var onWindowLevelChanged: ((WidgetWindowLevelMode) -> Void)?
    var onCloseRequested: (() -> Void)?

    var isDetachedWindow: Bool {
        pinnedGroupID != nil || isPinnedTodoWindow || pinnedTodoID != nil || pinnedTodoCategoryID != nil
    }

    var shouldRenderAsMiniPill: Bool {
        isMiniPillMode && !isPillHoverExpanded
    }

    init(
        instanceKey: String,
        pinnedGroupID: UUID?,
        isPinnedTodoWindow: Bool = false,
        pinnedTodoID: UUID? = nil,
        pinnedTodoCategoryID: UUID? = nil,
        defaultLevel: WidgetWindowLevelMode = .floating
    ) {
        self.instanceKey = instanceKey
        self.pinnedGroupID = pinnedGroupID
        self.isPinnedTodoWindow = isPinnedTodoWindow
        self.pinnedTodoID = pinnedTodoID
        self.pinnedTodoCategoryID = pinnedTodoCategoryID
        self.activeTodoFilter = pinnedTodoCategoryID.map { .category($0) } ?? .all
        let defaults = UserDefaults.standard
        self.isMiniPillMode = defaults.bool(forKey: "MomentumGlass.\(instanceKey).miniPill")
        if let raw = defaults.string(forKey: "MomentumGlass.\(instanceKey).level"),
           let parsed = WidgetWindowLevelMode(rawValue: raw) {
            self.windowLevelMode = parsed
        } else {
            self.windowLevelMode = defaultLevel
        }
    }
}

/// 单个可自由拉动大小、支持 120Hz 单玻璃灵动小胶囊变形的桌面小组件窗口控制器
@MainActor
final class DesktopWidgetWindowController: NSObject, NSWindowDelegate {
    private var panel: TransparentWidgetPanel?
    private let store: GoalStore
    let instance: DesktopWidgetInstanceState

    private var anchorXKey: String { "MomentumGlass.\(instance.instanceKey).AnchorX" }
    private var anchorTopYKey: String { "MomentumGlass.\(instance.instanceKey).AnchorTopY" }
    private var alignRightKey: String { "MomentumGlass.\(instance.instanceKey).AlignRight" }
    private var customWidthKey: String { "MomentumGlass.\(instance.instanceKey).CustomWidth" }
    private var customHeightKey: String { "MomentumGlass.\(instance.instanceKey).CustomHeight" }

    private var isSyncingFrames = false
    private var hoverMonitorTimer: Timer?
    private var pendingCollapseDate: Date?
    private var pendingExpandDate: Date?
    private let initialOffsetIndex: Int

    init(store: GoalStore, instance: DesktopWidgetInstanceState, initialOffsetIndex: Int = 0) {
        self.store = store
        self.instance = instance
        self.initialOffsetIndex = initialOffsetIndex
        super.init()

        self.instance.onWindowLevelChanged = { [weak self] mode in
            self?.applyWindowLevel(mode)
        }
    }

    func show() {
        ensurePanel()
        applyWindowLevel(instance.windowLevelMode)
        updatePanelFrameToCanvas()
        panel?.orderFrontRegardless()
        startHoverMonitor()
    }

    func hide() {
        hoverMonitorTimer?.invalidate()
        hoverMonitorTimer = nil
        panel?.orderOut(nil)
    }

    func closeAndCleanup() {
        hide()
        panel?.close()
        panel = nil
    }

    func applyWindowLevel(_ mode: WidgetWindowLevelMode) {
        guard let panel else { return }
        switch mode {
        case .desktop:
            panel.isFloatingPanel = false
            let belowNormal = Int(CGWindowLevelForKey(.normalWindow)) - 1
            panel.level = NSWindow.Level(rawValue: belowNormal)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        case .floating:
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.orderFrontRegardless()
        }
    }

    func updatePanelSize(animated: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            self?.updatePanelFrameToCanvas()
        }
    }

    private func updatePanelFrameToCanvas() {
        ensurePanel()
        guard let panel else { return }

        // 如果用户手动拉动过窗口大小，尊重用户自定义宽高，不强行改回默认大小
        if hasCustomSize() {
            return
        }

        let (anchorX, anchorTopY, alignRight) = loadAnchor()
        instance.widgetAlignRight = alignRight

        let targetSize = desiredDefaultCanvasSize()
        let targetFrame = clampedFrame(anchorX: anchorX, anchorTopY: anchorTopY, alignRight: alignRight, size: targetSize)

        if abs(panel.frame.width - targetFrame.width) > 1 || abs(panel.frame.height - targetFrame.height) > 1 {
            isSyncingFrames = true
            panel.setFrame(targetFrame, display: true, animate: false)
            isSyncingFrames = false
        }
    }

    // MARK: - 统一鼠标热区追踪（支持 120Hz 灵动小胶囊自动展开/收拢）

    private func startHoverMonitor() {
        hoverMonitorTimer?.invalidate()
        hoverMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollMouseHover()
            }
        }
    }

    private func pollMouseHover() {
        guard let panel, panel.isVisible, instance.isMiniPillMode else {
            pendingCollapseDate = nil
            return
        }
        if NSEvent.pressedMouseButtons != 0 {
            pendingCollapseDate = nil
            return
        }

        let mouse = NSEvent.mouseLocation
        let frame = panel.frame
        let pad: CGFloat = 20

        let isTodoPill = instance.isPinnedTodoWindow
            || instance.pinnedTodoID != nil
            || instance.pinnedTodoCategoryID != nil
            || (instance.pinnedGroupID == nil && store.displayMode == .todos)

        if !instance.isPillHoverExpanded {
            let pillW: CGFloat = 216
            let pillH: CGFloat = 50
            let pillX = instance.widgetAlignRight ? (frame.maxX - pad - pillW) : (frame.minX + pad)
            let pillY = frame.maxY - pad - pillH
            let pillRect = NSRect(x: pillX, y: pillY, width: pillW, height: pillH).insetBy(dx: -4, dy: -4)

            if pillRect.contains(mouse) {
                pendingCollapseDate = nil
                if isTodoPill {
                    // Todo 小胶囊左侧 46pt 是「一键快捷打钩区」：鼠标停在左侧时不自动弹开，方便直接点圆圈勾选！
                    let quickCheckZoneMaxX = pillX + 46
                    if mouse.x <= quickCheckZoneMaxX {
                        pendingExpandDate = nil
                    } else {
                        if let deadline = pendingExpandDate {
                            if Date() >= deadline {
                                pendingExpandDate = nil
                                instance.isPillHoverExpanded = true
                            }
                        } else {
                            pendingExpandDate = Date().addingTimeInterval(0.18)
                        }
                    }
                } else {
                    pendingExpandDate = nil
                    instance.isPillHoverExpanded = true
                }
            } else {
                pendingExpandDate = nil
            }
        } else {
            pendingExpandDate = nil
            // 如果当前有打开的 Popover（例如日期时间选择器），绝不自动收起小胶囊！
            let hasOpenPopover = !(panel.childWindows ?? []).isEmpty
                || NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
            if hasOpenPopover {
                pendingCollapseDate = nil
                return
            }
            let fullRect = frame.insetBy(dx: 12, dy: 12)
            if fullRect.contains(mouse) {
                pendingCollapseDate = nil
            } else {
                if let deadline = pendingCollapseDate {
                    if Date() >= deadline {
                        pendingCollapseDate = nil
                        instance.isPillHoverExpanded = false
                    }
                } else {
                    pendingCollapseDate = Date().addingTimeInterval(0.36)
                }
            }
        }
    }

    private func hasCustomSize() -> Bool {
        let d = UserDefaults.standard
        let minW: Double = instance.pinnedTodoID != nil ? 286 : 300
        let minH: Double = instance.pinnedTodoID != nil ? 146 : 180
        return d.double(forKey: customWidthKey) >= minW && d.double(forKey: customHeightKey) >= minH
    }

    private func loadInitialSize() -> NSSize {
        let d = UserDefaults.standard
        let cw = d.double(forKey: customWidthKey)
        let ch = d.double(forKey: customHeightKey)
        let minW: Double = instance.pinnedTodoID != nil ? 286 : 300
        let minH: Double = instance.pinnedTodoID != nil ? 146 : 180
        if cw >= minW && ch >= minH {
            return NSSize(width: cw, height: ch)
        }
        return desiredDefaultCanvasSize()
    }

    private func desiredDefaultCanvasSize() -> NSSize {
        let baseChrome: CGFloat = 104
        let maxVisibleRows = 3
        let maxHeight: CGFloat = baseChrome + 38 + CGFloat(maxVisibleRows * 110 + (maxVisibleRows - 1) * 8)

        if let tid = instance.pinnedTodoID {
            let subCount = store.todos.first(where: { $0.id == tid })?.totalVisibleSubtaskRows ?? 0
            let h: CGFloat = subCount == 0
                ? 152
                : min(440, CGFloat(158 + min(9, subCount) * 30))
            return NSSize(width: 320, height: h)
        }

        if instance.isPinnedTodoWindow || instance.pinnedTodoCategoryID != nil {
            return NSSize(width: 374, height: min(maxHeight, 420))
        }

        if let gid = instance.pinnedGroupID {
            let childCount = min(maxVisibleRows, store.childGoals(of: gid).count)
            let headerH: CGFloat = 38
            let rowsH: CGFloat = childCount == 0 ? 48 : CGFloat(childCount * 110 + max(0, childCount - 1) * 8)
            return NSSize(width: 374, height: min(maxHeight, baseChrome + headerH + rowsH))
        }

        switch store.displayMode {
        case .focusGroup:
            if let group = store.activeGroup {
                let childCount = min(maxVisibleRows, store.childGoals(of: group.id).count)
                let headerH: CGFloat = 38
                let rowsH: CGFloat = childCount == 0 ? 48 : CGFloat(childCount * 110 + max(0, childCount - 1) * 8)
                return NSSize(width: 374, height: min(maxHeight, baseChrome + headerH + rowsH))
            } else {
                let count = max(1, min(maxVisibleRows, store.standaloneGoals.count))
                let rowsH = CGFloat(count * 110 + max(0, count - 1) * 8)
                return NSSize(width: 374, height: min(maxHeight, baseChrome + rowsH))
            }

        case .todos:
            return NSSize(width: 374, height: min(maxHeight, 446))

        case .overview:
            let groupCount = min(4, store.groups.count)
            let groupH = CGFloat(groupCount * 64 + max(0, groupCount - 1) * 8)
            let standaloneCount = min(2, store.standaloneGoals.count)
            let standaloneH = standaloneCount == 0
                ? 0
                : CGFloat(24 + standaloneCount * 110 + max(0, standaloneCount - 1) * 8)
            return NSSize(width: 374, height: min(maxHeight, max(176, baseChrome + groupH + standaloneH)))

        case .allExpanded:
            let groupHeadersH = CGFloat(min(2, store.groups.count) * 30)
            let totalGoals = max(1, min(maxVisibleRows, store.goals.count))
            let goalsH = CGFloat(totalGoals * 110 + max(0, totalGoals - 1) * 8)
            return NSSize(width: 374, height: min(maxHeight, baseChrome + groupHeadersH + goalsH + 16))
        }
    }

    private func ensurePanel() {
        guard panel == nil else { return }
        let (anchorX, anchorTopY, alignRight) = loadAnchor()
        instance.widgetAlignRight = alignRight
        let size = loadInitialSize()
        let frame = clampedFrame(anchorX: anchorX, anchorTopY: anchorTopY, alignRight: alignRight, size: size)

        let p = TransparentWidgetPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        p.minSize = instance.pinnedTodoID != nil
            ? NSSize(width: 286, height: 146)
            : NSSize(width: 316, height: 196)
        p.maxSize = NSSize(width: 560, height: 960)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.delegate = self

        let hostingView = NSHostingView(rootView: DesktopWidgetView(store: store, instance: instance))
        hostingView.sizingOptions = []
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        p.contentView = hostingView
        self.panel = p
    }

    private func clampedFrame(anchorX: CGFloat, anchorTopY: CGFloat, alignRight: Bool, size: NSSize) -> NSRect {
        var x = alignRight ? (anchorX - size.width) : anchorX
        var y = anchorTopY - size.height
        if let visible = NSScreen.main?.visibleFrame {
            x = max(visible.minX + 12, min(visible.maxX - size.width - 12, x))
            y = max(visible.minY + 12, min(visible.maxY - size.height - 12, y))
        }
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func loadAnchor() -> (CGFloat, CGFloat, Bool) {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: anchorXKey) != nil && defaults.object(forKey: anchorTopYKey) != nil {
            let x = defaults.double(forKey: anchorXKey)
            let topY = defaults.double(forKey: anchorTopYKey)
            let alignRight = defaults.bool(forKey: alignRightKey)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(NSPoint(x: alignRight ? x - 20 : x + 20, y: topY - 20)) }) {
                return (x, topY, alignRight)
            }
        }
        if let visible = NSScreen.main?.visibleFrame {
            // 新弹出的独立大目标窗口错开排列，避免和主窗口完全重叠
            let shiftX = CGFloat(initialOffsetIndex) * 46.0
            let shiftY = CGFloat(initialOffsetIndex) * 34.0
            return (visible.maxX - 16 - shiftX, visible.maxY - 24 - shiftY, true)
        }
        return (1200, 760, true)
    }

    func windowDidMove(_ notification: Notification) {
        guard !isSyncingFrames, let movedWindow = notification.object as? NSWindow else { return }
        let frame = movedWindow.frame
        let screen = movedWindow.screen ?? NSScreen.main
        let alignRight = screen.map { frame.midX >= $0.visibleFrame.midX } ?? true
        instance.widgetAlignRight = alignRight
        let anchorX = alignRight ? frame.maxX : frame.minX
        let anchorTopY = frame.maxY
        UserDefaults.standard.set(anchorX, forKey: anchorXKey)
        UserDefaults.standard.set(anchorTopY, forKey: anchorTopYKey)
        UserDefaults.standard.set(alignRight, forKey: alignRightKey)
    }

    func windowDidResize(_ notification: Notification) {
        guard !isSyncingFrames, let resizedWindow = notification.object as? NSWindow else { return }
        let frame = resizedWindow.frame
        UserDefaults.standard.set(frame.width, forKey: customWidthKey)
        UserDefaults.standard.set(frame.height, forKey: customHeightKey)

        let screen = resizedWindow.screen ?? NSScreen.main
        let alignRight = screen.map { frame.midX >= $0.visibleFrame.midX } ?? true
        instance.widgetAlignRight = alignRight
        UserDefaults.standard.set(alignRight ? frame.maxX : frame.minX, forKey: anchorXKey)
        UserDefaults.standard.set(frame.maxY, forKey: anchorTopYKey)
        UserDefaults.standard.set(alignRight, forKey: alignRightKey)
    }
}

/// 多桌面小组件总管：管理 1 个主组件 + 任意多个大目标独立窗口 + 独立「今日待办」窗口
@MainActor
final class DesktopWidgetManager {
    private let store: GoalStore
    private let mainController: DesktopWidgetWindowController
    private var groupControllers: [UUID: DesktopWidgetWindowController] = [:]
    private var todoController: DesktopWidgetWindowController?
    private var todoItemControllers: [UUID: DesktopWidgetWindowController] = [:]
    private var todoCategoryControllers: [UUID: DesktopWidgetWindowController] = [:]

    init(store: GoalStore) {
        self.store = store
        let mainInstance = DesktopWidgetInstanceState(
            instanceKey: "main",
            pinnedGroupID: nil,
            isPinnedTodoWindow: false,
            defaultLevel: store.windowLevelMode
        )
        self.mainController = DesktopWidgetWindowController(store: store, instance: mainInstance, initialOffsetIndex: 0)
    }

    func start() {
        if store.showDesktopWidget {
            mainController.show()
        }
        syncDetachedGroupWindows(store.detachedGroupWindowIDs)
        syncDetachedTodoWindow(store.detachTodoWindow)
        syncDetachedTodoItemWindows(store.detachedTodoIDs)
        syncDetachedTodoCategoryWindows(store.detachedTodoCategoryIDs)
    }

    func setMainVisible(_ visible: Bool) {
        if visible {
            mainController.show()
        } else {
            mainController.hide()
        }
    }

    func applyMainWindowLevel(_ mode: WidgetWindowLevelMode) {
        mainController.instance.windowLevelMode = mode
    }

    func updateAllLayouts() {
        if store.showDesktopWidget {
            mainController.updatePanelSize(animated: false)
        }
        for controller in groupControllers.values {
            controller.updatePanelSize(animated: false)
        }
        todoController?.updatePanelSize(animated: false)
        for controller in todoItemControllers.values {
            controller.updatePanelSize(animated: false)
        }
        for controller in todoCategoryControllers.values {
            controller.updatePanelSize(animated: false)
        }
    }

    func syncDetachedTodoCategoryWindows(_ categoryIDs: [UUID]) {
        let validIDs = Set(categoryIDs.filter { id in store.todoCategories.contains(where: { $0.id == id }) })

        for (id, controller) in todoCategoryControllers where !validIDs.contains(id) {
            controller.closeAndCleanup()
            todoCategoryControllers.removeValue(forKey: id)
        }

        for (offset, id) in categoryIDs.enumerated() where validIDs.contains(id) {
            if todoCategoryControllers[id] == nil {
                let state = DesktopWidgetInstanceState(
                    instanceKey: "todocat-\(id.uuidString)",
                    pinnedGroupID: nil,
                    isPinnedTodoWindow: false,
                    pinnedTodoID: nil,
                    pinnedTodoCategoryID: id,
                    defaultLevel: .floating
                )
                state.onCloseRequested = { [weak self] in
                    self?.store.toggleDetachedTodoCategoryWindow(id)
                }
                let ctrl = DesktopWidgetWindowController(
                    store: store,
                    instance: state,
                    initialOffsetIndex: groupControllers.count + todoItemControllers.count + offset + 2
                )
                todoCategoryControllers[id] = ctrl
                ctrl.show()
            }
        }
    }

    func syncDetachedTodoItemWindows(_ todoIDs: [UUID]) {
        let validIDs = Set(todoIDs.filter { id in store.todos.contains(where: { $0.id == id }) })

        for (id, controller) in todoItemControllers where !validIDs.contains(id) {
            controller.closeAndCleanup()
            todoItemControllers.removeValue(forKey: id)
        }

        for (offset, id) in todoIDs.enumerated() where validIDs.contains(id) {
            if todoItemControllers[id] == nil {
                let state = DesktopWidgetInstanceState(
                    instanceKey: "todo-\(id.uuidString)",
                    pinnedGroupID: nil,
                    isPinnedTodoWindow: false,
                    pinnedTodoID: id,
                    defaultLevel: .floating
                )
                state.onCloseRequested = { [weak self] in
                    self?.store.toggleDetachedTodoItemWindow(id)
                }
                let ctrl = DesktopWidgetWindowController(
                    store: store,
                    instance: state,
                    initialOffsetIndex: groupControllers.count + (todoController != nil ? 1 : 0) + offset + 1
                )
                todoItemControllers[id] = ctrl
                ctrl.show()
            }
        }
    }

    func syncDetachedTodoWindow(_ shouldShow: Bool) {
        if shouldShow {
            if todoController == nil {
                let state = DesktopWidgetInstanceState(
                    instanceKey: "todos-detached",
                    pinnedGroupID: nil,
                    isPinnedTodoWindow: true,
                    defaultLevel: .floating
                )
                state.onCloseRequested = { [weak self] in
                    self?.store.detachTodoWindow = false
                }
                let ctrl = DesktopWidgetWindowController(
                    store: store,
                    instance: state,
                    initialOffsetIndex: groupControllers.count + 1
                )
                todoController = ctrl
            }
            todoController?.show()
        } else {
            todoController?.closeAndCleanup()
            todoController = nil
        }
    }

    func syncDetachedGroupWindows(_ groupIDs: [UUID]) {
        let validIDs = Set(groupIDs.filter { id in store.groups.contains(where: { $0.id == id }) })

        // 关闭已移除的独立窗口
        for (id, controller) in groupControllers where !validIDs.contains(id) {
            controller.closeAndCleanup()
            groupControllers.removeValue(forKey: id)
        }

        // 打开新增的大目标专属独立窗口
        for (offset, id) in groupIDs.enumerated() where validIDs.contains(id) {
            if groupControllers[id] == nil {
                let state = DesktopWidgetInstanceState(
                    instanceKey: "group-\(id.uuidString)",
                    pinnedGroupID: id,
                    defaultLevel: .floating
                )
                state.onCloseRequested = { [weak self] in
                    self?.store.toggleDetachedGroupWindow(id)
                }
                let ctrl = DesktopWidgetWindowController(
                    store: store,
                    instance: state,
                    initialOffsetIndex: offset + 1
                )
                groupControllers[id] = ctrl
                ctrl.show()
            }
        }
    }
}
