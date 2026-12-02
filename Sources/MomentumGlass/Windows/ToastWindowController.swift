import AppKit
import SwiftUI

@MainActor
final class ToastWindowController {
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?

    func show(event: CelebrationEvent) {
        hideWorkItem?.cancel()

        let toastSize = NSSize(width: 348, height: 96)
        let origin = topRightOrigin(for: toastSize)

        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(origin: origin, size: toastSize),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = .statusBar
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            self.panel = p
        }

        guard let panel else { return }
        let hosting = NSHostingView(rootView: ToastOverlayView(event: event))
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting

        var startFrame = NSRect(origin: origin, size: toastSize)
        startFrame.origin.y += 14
        panel.setFrame(startFrame, display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(NSRect(origin: origin, size: toastSize), display: true)
        }

        let stayTime: Double = {
            switch event.kind {
            case .increment: return 2.1
            case .criticalHit: return 2.8
            case .dailyGoalAchieved, .stageClear: return 3.2
            case .rankPromoted, .majorMilestone, .goalCompleted: return 4.0
            }
        }()

        let work = DispatchWorkItem { [weak self] in
            guard let panel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.28
                panel.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    panel.orderOut(nil)
                }
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + stayTime, execute: work)
    }

    private func topRightOrigin(for size: NSSize) -> NSPoint {
        guard let screen = NSScreen.main else { return NSPoint(x: 900, y: 700) }
        let visible = screen.visibleFrame
        return NSPoint(
            x: visible.maxX - size.width - 18,
            y: visible.maxY - size.height - 14
        )
    }
}
