import AppKit
import SwiftUI

private final class GlassCompoundPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// 原生液态玻璃「积累效应与质变曲线」独立浮窗（点击卡片 📈 按钮呼出，不占桌面卡片空间）
@MainActor
final class CompoundEffectWindowController {
    static let shared = CompoundEffectWindowController()
    private var panel: GlassCompoundPanel?

    private init() {}

    func open(store: GoalStore, goalID: UUID?) {
        let targetID = goalID ?? store.activeGoalID ?? store.goals.first?.id
        guard let targetID else { return }

        close()

        let contentView = LiquidGlassCard(cornerRadius: 24, draggable: true) {
            CompoundEffectView(store: store, selectedGoalID: targetID) { [weak self] in
                self?.close()
            }
        }
        .padding(18)

        let hosting = NSHostingView(rootView: contentView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.sizingOptions = []

        let size = NSSize(width: 640, height: 472)
        hosting.frame = NSRect(origin: .zero, size: size)

        let p = GlassCompoundPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = hosting
        p.center()

        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        self.panel = p
    }

    func close() {
        panel?.close()
        panel = nil
    }
}
