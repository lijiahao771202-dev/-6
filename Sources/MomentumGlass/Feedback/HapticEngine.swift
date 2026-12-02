import AppKit

/// MacBook Force Touch 触控板原生微震动反馈
enum HapticEngine {
    static func trigger(for kind: CelebrationKind) {
        let performer = NSHapticFeedbackManager.defaultPerformer
        switch kind {
        case .increment:
            performer.perform(.levelChange, performanceTime: .now)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
                performer.perform(.alignment, performanceTime: .now)
            }
        case .criticalHit:
            for delay in [0.0, 0.045, 0.10] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    performer.perform(.levelChange, performanceTime: .now)
                }
            }
        case .dailyGoalAchieved, .stageClear:
            for (idx, delay) in [0.0, 0.065, 0.13, 0.20].enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    performer.perform(idx == 3 ? .levelChange : .generic, performanceTime: .now)
                }
            }
        case .majorMilestone, .goalCompleted, .rankPromoted:
            for delay in [0.0, 0.06, 0.12, 0.18, 0.26] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    performer.perform(.levelChange, performanceTime: .now)
                }
            }
        }
    }

    static func triggerUndo() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}
