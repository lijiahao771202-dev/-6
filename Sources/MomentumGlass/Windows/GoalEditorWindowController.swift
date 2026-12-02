import AppKit
import SwiftUI

private final class GlassEditorPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// 供桌面小组件直接唤起的原生液态玻璃编辑浮窗（无标题栏丑白框、无滚动条）
@MainActor
final class GoalEditorWindowController {
    static let shared = GoalEditorWindowController()
    private var panel: GlassEditorPanel?

    private init() {}

    func openEditor(
        store: GoalStore,
        existingGoal: GoalItem?,
        defaultParentGroupID: UUID?
    ) {
        close()

        let editorView = LiquidGlassCard(cornerRadius: 24, draggable: true) {
            GoalEditorSheet(
                existingGoal: existingGoal,
                groups: store.groups,
                defaultParentGroupID: existingGoal != nil ? existingGoal?.parentGroupID : defaultParentGroupID,
                recommendedTheme: store.recommendedDistinctTheme(forParentGroupID: defaultParentGroupID),
                onSave: { [weak self] parentID, title, unit, icon, current, target, stage, step, daily, inputMode, isUnlimited, theme in
                    if var updated = existingGoal {
                        updated.parentGroupID = parentID
                        updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        updated.unit = unit.isEmpty ? "次" : unit
                        updated.icon = icon
                        updated.currentCount = current
                        updated.targetCount = target
                        updated.stageSize = stage
                        updated.stepSize = step
                        updated.dailyTarget = daily
                        updated.inputMode = inputMode
                        updated.isUnlimited = isUnlimited
                        updated.theme = theme
                        store.updateGoal(updated)
                    } else {
                        store.addGoal(
                            parentGroupID: parentID,
                            title: title,
                            unit: unit,
                            icon: icon,
                            targetCount: target,
                            stageSize: stage,
                            stepSize: step,
                            dailyTarget: daily,
                            inputMode: inputMode,
                            isUnlimited: isUnlimited,
                            theme: theme
                        )
                    }
                    self?.close()
                },
                onCancel: { [weak self] in
                    self?.close()
                }
            )
        }
        .padding(18)

        let hosting = NSHostingView(rootView: editorView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor

        let fitting = hosting.fittingSize
        let size = NSSize(width: max(384, fitting.width), height: max(420, fitting.height))

        let p = GlassEditorPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.isMovableByWindowBackground = true
        p.level = .popUpMenu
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
