import AppKit
import SwiftUI

private final class TransparentWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// 单个桌面小组件实例的独立状态（支持主窗口，也支持任意大目标专属独立窗口）
@MainActor
final class DesktopWidgetInstanceState: ObservableObject {
    let instanceKey: String
    let pinnedGroupID: UUID? // nil = 主桌面组件；非 nil = 某个上位大目标专属独立小组件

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

    var shouldRenderAsMiniPill: Bool {
        isMiniPillMode && !isPillHoverExpanded
    }

    init(instanceKey: String, pinnedGroupID: UUID?, defaultLevel: WidgetWindowLevelMode = .floating) {
        self.instanceKey = instanceKey
        self.pinnedGroupID = pinnedGroupID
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

        if !instance.isPillHoverExpanded {
            let pillW: CGFloat = 216
            let pillH: CGFloat = 50
            let pillX = instance.widgetAlignRight ? (frame.maxX - pad - pillW) : (frame.minX + pad)
            let pillY = frame.maxY - pad - pillH
            let pillRect = NSRect(x: pillX, y: pillY, width: pillW, height: pillH).insetBy(dx: -4, dy: -4)

            if pillRect.contains(mouse) {
                pendingCollapseDate = nil
                instance.isPillHoverExpanded = true
            }
        } else {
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
        return d.double(forKey: customWidthKey) >= 300 && d.double(forKey: customHeightKey) >= 180
    }

    private func loadInitialSize() -> NSSize {
        let d = UserDefaults.standard
        let cw = d.double(forKey: customWidthKey)
        let ch = d.double(forKey: customHeightKey)
        if cw >= 300 && ch >= 180 {
            return NSSize(width: cw, height: ch)
        }
        return desiredDefaultCanvasSize()
    }

    private func desiredDefaultCanvasSize() -> NSSize {
        let baseChrome: CGFloat = 104
        let maxVisibleRows = 3
        let maxHeight: CGFloat = baseChrome + 38 + CGFloat(maxVisibleRows * 110 + (maxVisibleRows - 1) * 8)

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
        p.minSize = NSSize(width: 316, height: 196)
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

/// 多桌面小组件总管：管理 1 个主组件 + 任意多个大目标专属独立小组件/小胶囊
@MainActor
final class DesktopWidgetManager {
    private let store: GoalStore
    private let mainController: DesktopWidgetWindowController
    private var groupControllers: [UUID: DesktopWidgetWindowController] = [:]

    init(store: GoalStore) {
        self.store = store
        let mainInstance = DesktopWidgetInstanceState(
            instanceKey: "main",
            pinnedGroupID: nil,
            defaultLevel: store.windowLevelMode
        )
        self.mainController = DesktopWidgetWindowController(store: store, instance: mainInstance, initialOffsetIndex: 0)
    }

    func start() {
        if store.showDesktopWidget {
            mainController.show()
        }
        syncDetachedGroupWindows(store.detachedGroupWindowIDs)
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
