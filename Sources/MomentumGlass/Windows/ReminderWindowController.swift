import AppKit
import CoreGraphics
import SwiftUI

enum ReminderTriggerReason {
    case wakeUpOpening      // 每日首次唤醒/解锁开局卡
    case dailyScheduled     // 每日定时提醒
    case learnedPeakTime    // 自动学习到的黄金时段提醒
    case lastMileNudge      // 临门一脚（差 1~2 步升级/达标）
    case snoozeFollowUp     // 稍后提醒到期接力
    case sprintCompleted    // 2 分钟微冲刺完成
    case todoSubtaskSmart   // 待办/子任务定时或空闲智能提醒
    case preview            // 手动试看
}

enum ReminderActionTarget {
    case goal(GoalItem)
    case todo(todoID: UUID, subtaskID: UUID?, itemTitle: String, parentTitle: String?, theme: GoalTheme)

    var theme: GoalTheme {
        switch self {
        case .goal(let g): return g.theme
        case .todo(_, _, _, _, let theme): return theme
        }
    }

    var icon: String {
        switch self {
        case .goal(let g): return g.icon
        case .todo(_, let subID, _, _, _): return subID != nil ? "checklist.checked" : "checkmark.circle.fill"
        }
    }

    var primaryButtonLabel: String {
        switch self {
        case .goal(let g): return "+\(g.stepSize)"
        case .todo: return "完成"
        }
    }

    var primaryButtonIcon: String {
        switch self {
        case .goal: return "bolt.fill"
        case .todo: return "checkmark"
        }
    }

    var displayTitle: String {
        switch self {
        case .goal(let g): return g.title
        case .todo(_, _, let title, _, _): return title
        }
    }
}

struct ReminderPrompt {
    let reason: ReminderTriggerReason
    let title: String
    let subtitle: String
    let target: ReminderActionTarget
    let showSprintButton: Bool

    init(reason: ReminderTriggerReason, title: String, subtitle: String, goal: GoalItem, showSprintButton: Bool) {
        self.reason = reason
        self.title = title
        self.subtitle = subtitle
        self.target = .goal(goal)
        self.showSprintButton = showSprintButton
    }

    init(reason: ReminderTriggerReason, title: String, subtitle: String, target: ReminderActionTarget, showSprintButton: Bool) {
        self.reason = reason
        self.title = title
        self.subtitle = subtitle
        self.target = target
        self.showSprintButton = showSprintButton
    }
}

enum SnoozeChoice {
    case minutes(Int)
    case tomorrowMorning
    case nextIdle
}

/// 4 种轮换防忽略提醒特效与样式（纯 120fps TimelineView + Canvas 驱动，零动画卡顿、零厚重丑边框）
enum ReminderFXVariant: CaseIterable {
    case auroraCard     // 1. 极光星尘卡（顶部弹性下落 + 极细 2pt 流动极光丝带 + 上浮微光星尘）
    case sonarSlide     // 2. 声呐波纹浮条（右上角优雅滑入 + 3 层同心玻璃声呐波纹）
    case spotlightPill  // 3. 镜面聚光胶囊（顶部居中弹性缩放弹现 + 斜向液态镜面光束流扫）
    case sparkleCorner  // 4. 星火跃起卡（右下角灵动跃起 + 轻盈礼花星火环绕）
}

// MARK: - 样式 1：长期目标 · 顶部灵动岛液态玻璃横条（纯 120fps TimelineView 特效，清爽克制）

private struct DynamicIslandReminderView: View {
    let prompt: ReminderPrompt
    let fx: ReminderFXVariant
    let onIncrement: () -> Void
    let onStartSprint: () -> Void
    let onSnooze: (SnoozeChoice) -> Void
    let onDismiss: () -> Void

    @State private var appeared = false
    @State private var startTime = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let t = max(0, timeline.date.timeIntervalSince(startTime))
            let shimmerPhase = CGFloat((t.truncatingRemainder(dividingBy: 2.6)) / 2.6)
            let wiggleCycle = t.truncatingRemainder(dividingBy: 3.0)
            let iconWiggle: Double = (fx == .sparkleCorner && wiggleCycle < 0.45)
                ? sin(wiggleCycle * 28.0) * 11.0 * (1.0 - wiggleCycle / 0.45)
                : 0.0

            LiquidGlassCard(cornerRadius: 30, tintColor: prompt.target.theme.primaryColor.opacity(0.14)) {
                HStack(spacing: 11) {
                    // 左侧实心发光图标球 + 120fps Canvas 同心声呐波纹（零裁剪、零布局抖动）
                    ZStack {
                        if fx == .sonarSlide || fx == .auroraCard {
                            Canvas { ctx, sz in
                                let center = CGPoint(x: sz.width / 2, y: sz.height / 2)
                                for wave in 0..<2 {
                                    let p = (t * 0.62 + Double(wave) * 0.5).truncatingRemainder(dividingBy: 1.0)
                                    let r = 16.0 + p * 12.0
                                    let alpha = (1.0 - p) * (1.0 - p) * 0.55
                                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                                    ctx.stroke(Path(ellipseIn: rect), with: .color(prompt.target.theme.primaryColor.opacity(alpha)), lineWidth: 1.4)
                                }
                            }
                            .frame(width: 56, height: 56)
                            .allowsHitTesting(false)
                        }

                        Circle()
                            .fill(prompt.target.theme.gradient)
                            .frame(width: 34, height: 34)
                            .shadow(color: prompt.target.theme.primaryColor.opacity(0.45), radius: 6, y: 1)

                        Image(systemName: iconForReason(prompt.reason, fallback: prompt.target.icon))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .rotationEffect(.degrees(iconWiggle))
                    }
                    .frame(width: 40, height: 40)

                    // 中间标题 + 副标题
                    VStack(alignment: .leading, spacing: 3) {
                        Text(prompt.title)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(prompt.subtitle)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .layoutPriority(1)

                    Spacer(minLength: 4)

                    // 右侧动作胶囊组
                    HStack(spacing: 6) {
                        if prompt.showSprintButton {
                            Button(action: onStartSprint) {
                                HStack(spacing: 3) {
                                    Image(systemName: "timer")
                                        .font(.system(size: 10.5, weight: .bold))
                                    Text("2分")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.09), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("先做 2 分钟微启动，降低拖延门槛")
                        }

                        Button(action: onIncrement) {
                            HStack(spacing: 3) {
                                Image(systemName: prompt.target.primaryButtonIcon)
                                    .font(.system(size: 10, weight: .bold))
                                Text(prompt.target.primaryButtonLabel)
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(prompt.target.theme.gradient, in: Capsule())
                            .shadow(color: prompt.target.theme.primaryColor.opacity(0.42), radius: 5, y: 2)
                        }
                        .buttonStyle(.plain)
                        .help("立刻完成并触发庆祝")

                        Menu {
                            Button("10 分钟后再提醒") { onSnooze(.minutes(10)) }
                            Button("30 分钟后再提醒") { onSnooze(.minutes(30)) }
                            Button("明早 09:00 再提醒") { onSnooze(.tomorrowMorning) }
                            Button("下次空闲停手时提醒") { onSnooze(.nextIdle) }
                            Divider()
                            Button("今天先不了", action: onDismiss)
                        } label: {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 26, height: 26)
                                .background(Color.primary.opacity(0.08), in: Circle())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("稍后提醒")

                        Button(action: onDismiss) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                                .background(Color.primary.opacity(0.07), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .overlay {
                    if fx == .spotlightPill {
                        GeometryReader { geo in
                            LinearGradient(
                                colors: [.clear, Color.white.opacity(0.28), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .frame(width: 84)
                            .offset(x: (shimmerPhase * 1.8 - 0.4) * geo.size.width)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                        .allowsHitTesting(false)
                    }
                }
            }
            .padding(18)
            .frame(width: 604)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : -24)
            .scaleEffect(appeared ? 1.0 : 0.94)
            .animation(.spring(response: 0.42, dampingFraction: 0.76), value: appeared)
        }
        .onAppear {
            startTime = Date()
            appeared = true
        }
    }

    private func iconForReason(_ reason: ReminderTriggerReason, fallback: String) -> String {
        switch reason {
        case .wakeUpOpening: return "sun.max.fill"
        case .sprintCompleted: return "checkmark.seal.fill"
        case .lastMileNudge: return "flame.fill"
        case .snoozeFollowUp: return "clock.badge.checkmark.fill"
        case .todoSubtaskSmart: return "checklist.checked"
        default: return fallback
        }
    }
}

// MARK: - 样式 1B：待办 / 子任务专属 4 套高质感 Liquid Glass 提醒样式（彻底区别于长期目标，纯 120fps TimelineView 驱动）

private struct TodoReminderCardView: View {
    let prompt: ReminderPrompt
    let fx: ReminderFXVariant
    let onComplete: () -> Void
    let onStartSprint: () -> Void
    let onSnooze: (SnoozeChoice) -> Void
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var appeared = false
    @State private var startTime = Date()

    private var parentTitle: String? {
        if case .todo(_, _, _, let parent, _) = prompt.target {
            return parent
        }
        return nil
    }

    private var isSubtask: Bool {
        if case .todo(_, let subID, _, _, _) = prompt.target {
            return subID != nil
        }
        return false
    }

    private var cardCornerRadius: CGFloat {
        switch fx {
        case .spotlightPill: return 30
        case .sonarSlide: return 24
        case .auroraCard, .sparkleCorner: return 22
        }
    }

    private var cardWidth: CGFloat {
        switch fx {
        case .spotlightPill: return 468
        case .sonarSlide: return 420
        case .auroraCard: return 432
        case .sparkleCorner: return 392
        }
    }

    private var entranceOffset: CGSize {
        guard !appeared else { return .zero }
        switch fx {
        case .auroraCard: return CGSize(width: 0, height: -28)
        case .sonarSlide: return CGSize(width: 48, height: 0)
        case .spotlightPill: return CGSize(width: 0, height: -14)
        case .sparkleCorner: return CGSize(width: 0, height: 34)
        }
    }

    private var entranceScale: CGFloat {
        guard !appeared else { return 1.0 }
        switch fx {
        case .spotlightPill: return 0.84
        case .sparkleCorner: return 0.90
        case .auroraCard, .sonarSlide: return 0.95
        }
    }

    var body: some View {
        let accent = prompt.target.theme.readableAccent(for: colorScheme)
        let primary = prompt.target.theme.primaryColor
        let secondary = prompt.target.theme.secondaryColor

        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let t = max(0, timeline.date.timeIntervalSince(startTime))
            let shimmerPhase = CGFloat((t.truncatingRemainder(dividingBy: 2.4)) / 2.4)
            let bellCycle = t.truncatingRemainder(dividingBy: 2.8)
            let bellAngle: Double = bellCycle < 0.42
                ? sin(bellCycle * 32.0) * 12.0 * (1.0 - bellCycle / 0.42)
                : 0.0

            ZStack {
                // 特效层（卡片外围柔光星火，绝不喧宾夺主）
                if fx == .sparkleCorner || fx == .auroraCard {
                    Canvas { ctx, sz in
                        let seedCount = fx == .sparkleCorner ? 14 : 9
                        for i in 0..<seedCount {
                            let fi = Double(i)
                            if fx == .sparkleCorner {
                                // 进场 0.9s 绽放轻盈星火 + 随后柔光漂浮
                                let angle = (fi / Double(seedCount)) * .pi * 2.0 + 0.3
                                let burst = min(1.0, t / 0.85)
                                let eased = 1.0 - pow(1.0 - burst, 3.0)
                                let drift = sin(t * 1.6 + fi) * 4.0
                                let rx = (sz.width * 0.42) * eased + drift
                                let ry = (sz.height * 0.40) * eased + cos(t * 1.4 + fi) * 3.0
                                let px = sz.width / 2 + cos(angle) * rx
                                let py = sz.height / 2 + sin(angle) * ry
                                let fade = t < 0.9 ? (1.0 - burst * 0.45) : (0.35 + 0.25 * sin(t * 2.2 + fi))
                                let r = (i % 3 == 0) ? 2.6 : 1.7
                                let col: Color = (i % 2 == 0) ? primary : Color.orange
                                ctx.fill(
                                    Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                                    with: .color(col.opacity(max(0, fade * 0.85)))
                                )
                            } else {
                                // 极光星尘缓缓上浮
                                let life = (t * 0.28 + fi * 0.13).truncatingRemainder(dividingBy: 1.0)
                                let px = sz.width * (0.12 + 0.76 * ((sin(fi * 3.7) + 1) * 0.5))
                                let py = sz.height * (0.85 - life * 0.72)
                                let alpha = sin(life * .pi) * 0.55
                                let r = (i % 2 == 0) ? 2.1 : 1.4
                                ctx.fill(
                                    Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                                    with: .color(secondary.opacity(alpha))
                                )
                            }
                        }
                    }
                    .allowsHitTesting(false)
                }

                LiquidGlassCard(
                    cornerRadius: cardCornerRadius,
                    tintColor: primary.opacity(fx == .spotlightPill ? 0.17 : 0.12)
                ) {
                    VStack(alignment: .leading, spacing: 0) {
                        // 极光样式顶部 2pt 丝滑流光细丝（优雅克制，绝不厚重！）
                        if fx == .auroraCard {
                            Canvas { ctx, sz in
                                let shift = CGFloat((sin(t * 1.4) + 1) * 0.5)
                                let grad = Gradient(colors: [
                                    primary.opacity(0.25),
                                    primary,
                                    secondary,
                                    Color.orange.opacity(0.85),
                                    primary.opacity(0.25)
                                ])
                                ctx.fill(
                                    Path(CGRect(origin: .zero, size: sz)),
                                    with: .linearGradient(
                                        grad,
                                        startPoint: CGPoint(x: -sz.width * 0.3 + shift * sz.width * 0.6, y: 0),
                                        endPoint: CGPoint(x: sz.width * 0.8 + shift * sz.width * 0.5, y: 0)
                                    )
                                )
                            }
                            .frame(height: 2.5)
                            .clipShape(Capsule())
                            .padding(.horizontal, 24)
                            .padding(.top, 2)
                        }

                        HStack(spacing: 11) {
                            // 左侧：120fps 声呐波纹 / 轻晃图标球
                            ZStack {
                                if fx == .sonarSlide || fx == .spotlightPill {
                                    Canvas { ctx, sz in
                                        let center = CGPoint(x: sz.width / 2, y: sz.height / 2)
                                        let waveCount = fx == .sonarSlide ? 3 : 2
                                        for w in 0..<waveCount {
                                            let p = (t * 0.55 + Double(w) / Double(waveCount)).truncatingRemainder(dividingBy: 1.0)
                                            let r = 16.0 + p * 14.0
                                            let alpha = pow(1.0 - p, 2.0) * 0.58
                                            ctx.stroke(
                                                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                                                with: .color(primary.opacity(alpha)),
                                                lineWidth: 1.4
                                            )
                                        }
                                    }
                                    .frame(width: 60, height: 60)
                                    .allowsHitTesting(false)
                                }

                                Circle()
                                    .fill(prompt.target.theme.gradient)
                                    .frame(width: 34, height: 34)
                                    .shadow(color: primary.opacity(0.42), radius: 6, y: 2)

                                Image(systemName: isSubtask ? "checklist.checked" : "bell.fill")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .rotationEffect(.degrees(bellAngle))
                            }
                            .frame(width: 40, height: 40)

                            // 中间：极简清透层级（面包屑小标签 + 醒目任务标题）
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 5) {
                                    Text(isSubtask ? "子任务" : "待办")
                                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                                        .foregroundStyle(accent)
                                        .padding(.horizontal, 5.5)
                                        .padding(.vertical, 1.5)
                                        .background(primary.opacity(colorScheme == .dark ? 0.24 : 0.15), in: Capsule())

                                    if let parent = parentTitle {
                                        Text(parent)
                                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }

                                Text(prompt.target.displayTitle)
                                    .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                if fx != .spotlightPill {
                                    Text(prompt.subtitle)
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .layoutPriority(1)

                            Spacer(minLength: 4)

                            // 右侧：高质感极简动作组（✓ 完成 + 2分 + 稍后 + 关闭）
                            HStack(spacing: 5) {
                                if prompt.showSprintButton {
                                    Button(action: onStartSprint) {
                                        Image(systemName: "timer")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(.primary.opacity(0.85))
                                            .frame(width: 28, height: 28)
                                            .background(Color.primary.opacity(0.08), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("先做 2 分钟微启动")
                                }

                                Button(action: onComplete) {
                                    HStack(spacing: 3.5) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10.5, weight: .heavy))
                                        Text("完成")
                                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(GoalTheme.emerald.gradient, in: Capsule())
                                    .shadow(color: GoalTheme.emerald.primaryColor.opacity(0.38), radius: 6, y: 2)
                                }
                                .buttonStyle(.plain)
                                .help("立刻勾选完成")

                                Menu {
                                    Button("10 分钟后再提醒") { onSnooze(.minutes(10)) }
                                    Button("30 分钟后再提醒") { onSnooze(.minutes(30)) }
                                    Button("1 小时后再提醒") { onSnooze(.minutes(60)) }
                                    Button("明早 09:00 再提醒") { onSnooze(.tomorrowMorning) }
                                    Button("下次空闲停手时提醒") { onSnooze(.nextIdle) }
                                } label: {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 26, height: 26)
                                        .background(Color.primary.opacity(0.075), in: Circle())
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                                .help("稍后提醒")

                                Button(action: onDismiss) {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 22, height: 22)
                                        .background(Color.primary.opacity(0.065), in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, fx == .spotlightPill ? 11 : 13)
                    }
                    .overlay {
                        if fx == .spotlightPill || fx == .sonarSlide {
                            GeometryReader { geo in
                                LinearGradient(
                                    colors: [.clear, Color.white.opacity(0.30), .clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                .frame(width: 78)
                                .offset(x: (shimmerPhase * 1.9 - 0.45) * geo.size.width)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous))
                            .allowsHitTesting(false)
                        }
                    }
                }
                .frame(width: cardWidth)
            }
            .padding(22)
            .opacity(appeared ? 1 : 0)
            .offset(entranceOffset)
            .scaleEffect(entranceScale)
            .animation(.spring(response: 0.44, dampingFraction: 0.72), value: appeared)
        }
        .onAppear {
            startTime = Date()
            appeared = true
        }
    }
}

// MARK: - 样式 2：右下角浮光卡片

private struct CornerReminderCardView: View {
    let prompt: ReminderPrompt
    let onIncrement: () -> Void
    let onStartSprint: () -> Void
    let onSnooze: (SnoozeChoice) -> Void
    let onDismiss: () -> Void

    var body: some View {
        LiquidGlassCard(cornerRadius: 22, tintColor: prompt.target.theme.primaryColor.opacity(0.14)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(prompt.target.theme.gradient)
                            .frame(width: 28, height: 28)
                        Image(systemName: prompt.target.icon)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(prompt.title)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(prompt.subtitle)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 4)

                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 6) {
                    Menu {
                        Button("10 分钟后") { onSnooze(.minutes(10)) }
                        Button("30 分钟后") { onSnooze(.minutes(30)) }
                        Button("下次空闲时") { onSnooze(.nextIdle) }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "clock")
                                .font(.system(size: 10))
                            Text("稍后")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Spacer()

                    if prompt.showSprintButton {
                        Button(action: onStartSprint) {
                            Text("⏱ 先做 2 分钟")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.09), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button(action: onIncrement) {
                        HStack(spacing: 3) {
                            Image(systemName: prompt.target.primaryButtonIcon)
                                .font(.system(size: 10, weight: .bold))
                            Text("立刻\(prompt.target.primaryButtonLabel)")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(prompt.target.theme.gradient, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .padding(14)
        .frame(width: 364)
    }
}

// MARK: - 智能提醒调度引擎

@MainActor
final class ReminderManager {
    private let store: GoalStore
    private var tickTimer: Timer?
    private var panel: NSPanel?

    private var lastDailyDayKey: String = ""
    private var lastWakeUpDayKey: String = ""
    private var lastPeakDayKey: String = ""
    private var lastLastMileDate: Date = .distantPast

    // 聪明稍后 & 停手空档队列
    private var pendingPromptForIdle: ReminderPrompt?
    private var snoozeCountToday: Int = 0
    private var snoozeGoalID: UUID?
    private var snoozeTodoID: UUID?
    private var snoozeSubtaskID: UUID?
    private var snoozeTriggerDate: Date?
    private var snoozeWaitForIdle: Bool = false
    private var snoozeIdleArmedAt: Date?
    private var lastAutoSubtaskNudgeDate: Date = .distantPast
    private var fxCursor: Int = 0

    init(store: GoalStore) {
        self.store = store
        self.store.onMicroSprintFinished = { [weak self] goal in
            self?.presentSprintCompleted(for: goal)
        }
        self.store.onTodoMicroSprintFinished = { [weak self] todo, sub in
            self?.presentTodoSprintCompleted(todo: todo, subtask: sub)
        }
        self.store.onTodoImmediateReminderRequested = { [weak self] todo, sub in
            self?.presentTodoReminder(todo: todo, subtask: sub, forceVisual: true)
        }
    }

    func start() {
        tickTimer?.invalidate()
        // 每 10 秒轻量检测一次（兼顾 Snooze 精确度、停手空档检测与极低耗电）
        tickTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateTick()
            }
        }

        // 监听电脑唤醒 & 屏幕解锁，触发「每日首次开局欢迎卡」
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSystemWakeOrUnlock()
            }
        }

        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSystemWakeOrUnlock()
            }
        }
    }

    // MARK: - 手动预览（普通提醒 / 开局欢迎卡）

    func showPreview(openingCard: Bool = false) {
        let goal = pickBestGoalForReminder() ?? sampleGoal()
        let reason: ReminderTriggerReason = openingCard ? .wakeUpOpening : .preview
        let prompt = buildPrompt(for: goal, reason: reason)
        if store.soundEnabled {
            SoundEngine.shared.preview(pack: store.soundPack)
        }
        deliver(prompt: prompt, forceVisual: true)
    }

    /// 供 Antigravity Agent 通过 momentumglass://remind 直接推送个性化灵动岛提醒
    func showAgentReminder(title: String, subtitle: String, goalIDString: String?) {
        let targetGoal: GoalItem = {
            if let idStr = goalIDString, let uuid = UUID(uuidString: idStr),
               let found = store.goals.first(where: { $0.id == uuid }) {
                return found
            }
            if let name = goalIDString, !name.isEmpty,
               let byTitle = store.goals.first(where: { $0.title.localizedCaseInsensitiveContains(name) }) {
                return byTitle
            }
            return pickBestGoalForReminder() ?? sampleGoal()
        }()

        let prompt = ReminderPrompt(
            reason: .dailyScheduled,
            title: title.isEmpty ? "✨ AI 教练提醒 · \(targetGoal.title)" : title,
            subtitle: subtitle.isEmpty ? "顺手推进一小步，保持节奏！" : subtitle,
            goal: targetGoal,
            showSprintButton: true
        )
        deliver(prompt: prompt, forceVisual: true)
    }

    // MARK: - 每日首次开局欢迎卡

    private func handleSystemWakeOrUnlock() {
        guard store.reminderEnabled, store.wakeUpReminderEnabled else { return }
        let key = todayKey()
        guard lastWakeUpDayKey != key else { return }
        lastWakeUpDayKey = key
        snoozeCountToday = 0

        // 延迟 5 秒等用户坐稳再优雅滑出开局卡
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            guard let self, self.store.reminderEnabled, self.store.wakeUpReminderEnabled else { return }
            guard let goal = self.pickBestGoalForReminder() else { return }
            let prompt = self.buildPrompt(for: goal, reason: .wakeUpOpening)
            self.deliver(prompt: prompt, forceVisual: false)
        }
    }

    private func presentSprintCompleted(for goal: GoalItem) {
        let prompt = ReminderPrompt(
            reason: .sprintCompleted,
            title: "🎉 2 分钟微启动完成！",
            subtitle: "「\(goal.title)」已经成功起步，顺手点一次 +\(goal.stepSize) 拿下奖励？",
            goal: goal,
            showSprintButton: false
        )
        deliver(prompt: prompt, forceVisual: true)
    }

    private func presentTodoSprintCompleted(todo: TodoItem, subtask: TodoSubtask?) {
        let itemTitle = subtask?.title ?? todo.title
        let parentName = subtask.map { todo.parentTitle(forSubtaskID: $0.id) }
        let subtitle = subtask != nil
            ? "子任务「\(itemTitle)」（来自 \(parentName ?? todo.title)）已顺利开动，直接点 ✓ 勾掉拿下庆祝？"
            : "「\(todo.title)」已经顺利开动，直接点 ✓ 勾掉拿下庆祝？"
        let prompt = ReminderPrompt(
            reason: .sprintCompleted,
            title: "🎉 2 分钟微启动完成！",
            subtitle: subtitle,
            target: .todo(todoID: todo.id, subtaskID: subtask?.id, itemTitle: itemTitle, parentTitle: parentName, theme: todo.theme),
            showSprintButton: false
        )
        deliver(prompt: prompt, forceVisual: true)
    }

    /// 推送待办或子任务的智能灵动岛提醒
    func presentTodoReminder(
        todo: TodoItem,
        subtask: TodoSubtask?,
        customTitle: String? = nil,
        customSubtitle: String? = nil,
        forceVisual: Bool = false
    ) {
        let targetSub = subtask ?? todo.nextUnfinishedSubtask
        let prompt = buildTodoPrompt(
            todo: todo,
            subtask: targetSub,
            customTitle: customTitle,
            customSubtitle: customSubtitle
        )
        if forceVisual {
            deliver(prompt: prompt, forceVisual: true)
        } else {
            enqueueOrDeliver(prompt)
        }
    }

    /// 供 URL Scheme / AI 教练直接推送指定待办/子任务的灵动岛提醒
    func showAgentTodoReminder(title: String, subtitle: String, todoQuery: String?, subtaskQuery: String?) {
        let matchedTodo: TodoItem? = {
            if let q = todoQuery, let uuid = UUID(uuidString: q) {
                return store.todos.first(where: { $0.id == uuid })
            }
            if let q = todoQuery, !q.isEmpty {
                return store.activeTodos.first(where: { $0.title.localizedCaseInsensitiveContains(q) })
                    ?? store.todos.first(where: { $0.title.localizedCaseInsensitiveContains(q) })
            }
            return store.activeTodos.first
        }()

        guard let todo = matchedTodo else {
            showAgentReminder(title: title, subtitle: subtitle, goalIDString: nil)
            return
        }

        let matchedSub: TodoSubtask? = {
            if let sq = subtaskQuery, let uuid = UUID(uuidString: sq) {
                return todo.findSubtask(id: uuid)
            }
            if let sq = subtaskQuery, !sq.isEmpty {
                return todo.allUnfinishedSubtasks().first(where: { $0.subtask.title.localizedCaseInsensitiveContains(sq) })?.subtask
            }
            return todo.nextUnfinishedSubtask
        }()

        presentTodoReminder(
            todo: todo,
            subtask: matchedSub,
            customTitle: title.isEmpty ? nil : title,
            customSubtitle: subtitle.isEmpty ? nil : subtitle,
            forceVisual: true
        )
    }

    private func buildTodoPrompt(
        todo: TodoItem,
        subtask: TodoSubtask?,
        customTitle: String? = nil,
        customSubtitle: String? = nil
    ) -> ReminderPrompt {
        let itemTitle = subtask?.title ?? todo.title
        let parentName = subtask.map { todo.parentTitle(forSubtaskID: $0.id) }
        let defaultTitle: String
        let defaultSubtitle: String

        if let sub = subtask {
            let parentLabel = parentName ?? todo.title
            if todo.isOneSubtaskAway {
                defaultTitle = "✨ 差最后 1 个子任务 · \(sub.title)"
                defaultSubtitle = "来自「\(parentLabel)」（\(todo.completedSubtaskCount)/\(todo.totalSubtaskLeafCount)），顺手勾掉直接完成整项任务！"
            } else {
                defaultTitle = "📌 子任务提醒 · \(sub.title)"
                defaultSubtitle = "来自「\(parentLabel)」（已完成 \(todo.completedSubtaskCount)/\(todo.totalSubtaskLeafCount)），先花 2 分钟推进这一小步？"
            }
        } else {
            let summary = store.todoProgressSummary
            defaultTitle = summary.remaining == 1 ? "🔥 今日最后 1 件待办 · \(todo.title)" : "📌 待办提醒 · \(todo.title)"
            defaultSubtitle = summary.remaining == 1
                ? "搞定这一件今天待办直接 100% 清零放烟花！"
                : "趁现在有空顺手勾掉，或先开 2 分钟微启动？"
        }

        return ReminderPrompt(
            reason: .todoSubtaskSmart,
            title: customTitle ?? defaultTitle,
            subtitle: customSubtitle ?? defaultSubtitle,
            target: .todo(
                todoID: todo.id,
                subtaskID: subtask?.id,
                itemTitle: itemTitle,
                parentTitle: parentName,
                theme: todo.theme
            ),
            showSprintButton: true
        )
    }

    // MARK: - 核心智能调度心跳

    private func evaluateTick() {
        guard store.reminderEnabled else { return }
        let now = Date()
        let idleSeconds = currentInputIdleSeconds()

        // 1. 检查是否在等待「停手空档」弹出之前排队的提醒
        if let queued = pendingPromptForIdle, idleSeconds >= 6.0 {
            pendingPromptForIdle = nil
            deliver(prompt: queued, forceVisual: false)
            return
        }

        // 1.5 检查待办 & 任意层级子任务的定时 / 空闲智能提醒（最高优先级，精确到具体子任务）
        for todo in store.activeTodos {
            for entry in todo.allUnfinishedSubtasks() {
                let sub = entry.subtask
                if let at = sub.remindAt, now >= at {
                    store.markSubtaskReminded(todoID: todo.id, subtaskID: sub.id)
                    enqueueOrDeliver(buildTodoPrompt(todo: todo, subtask: sub))
                    return
                }
                if sub.smartRemindIdle && idleSeconds >= 8.0 {
                    store.markSubtaskReminded(todoID: todo.id, subtaskID: sub.id)
                    deliver(prompt: buildTodoPrompt(todo: todo, subtask: sub), forceVisual: false)
                    return
                }
            }
            if let at = todo.remindAt, now >= at {
                store.markTodoReminded(todoID: todo.id)
                enqueueOrDeliver(buildTodoPrompt(todo: todo, subtask: todo.nextUnfinishedSubtask))
                return
            }
            if todo.smartRemindIdle && idleSeconds >= 8.0 {
                store.markTodoReminded(todoID: todo.id)
                deliver(prompt: buildTodoPrompt(todo: todo, subtask: todo.nextUnfinishedSubtask), forceVisual: false)
                return
            }
        }

        // 2. 检查「稍后提醒（Snooze）」是否到期
        if let targetDate = snoozeTriggerDate, now >= targetDate {
            let sTodoID = snoozeTodoID
            let sSubID = snoozeSubtaskID
            let sGoalID = snoozeGoalID
            clearSnoozeState()
            if let tid = sTodoID, let todo = store.activeTodos.first(where: { $0.id == tid }) {
                let sub = sSubID.flatMap { todo.findSubtask(id: $0) }.flatMap { $0.isCompleted ? nil : $0 } ?? todo.nextUnfinishedSubtask
                enqueueOrDeliver(buildTodoPrompt(todo: todo, subtask: sub))
                return
            }
            if let g = store.goals.first(where: { $0.id == sGoalID }) ?? pickBestGoalForReminder() {
                enqueueOrDeliver(buildPrompt(for: g, reason: .snoozeFollowUp))
            }
            return
        }

        if snoozeWaitForIdle, let armedAt = snoozeIdleArmedAt, now.timeIntervalSince(armedAt) >= 45, idleSeconds >= 10.0 {
            let sTodoID = snoozeTodoID
            let sSubID = snoozeSubtaskID
            let sGoalID = snoozeGoalID
            clearSnoozeState()
            if let tid = sTodoID, let todo = store.activeTodos.first(where: { $0.id == tid }) {
                let sub = sSubID.flatMap { todo.findSubtask(id: $0) }.flatMap { $0.isCompleted ? nil : $0 } ?? todo.nextUnfinishedSubtask
                deliver(prompt: buildTodoPrompt(todo: todo, subtask: sub), forceVisual: false)
                return
            }
            if let g = store.goals.first(where: { $0.id == sGoalID }) ?? pickBestGoalForReminder() {
                deliver(prompt: buildPrompt(for: g, reason: .snoozeFollowUp), forceVisual: false)
            }
            return
        }

        // 2.5 主动智能提醒子任务（如果某个待办只差最后 1 个子任务，且用户空闲停手 > 12 秒，每 3 小时温和推一把）
        if now.timeIntervalSince(lastAutoSubtaskNudgeDate) > 3 * 3600,
           idleSeconds >= 12.0,
           let almostTodo = store.activeTodos.first(where: {
               $0.isOneSubtaskAway && now.timeIntervalSince($0.createdAt) > 20 * 60
           }),
           let finalSub = almostTodo.nextUnfinishedSubtask {
            lastAutoSubtaskNudgeDate = now
            deliver(prompt: buildTodoPrompt(todo: almostTodo, subtask: finalSub), forceVisual: false)
            return
        }

        // 如果今天所有设置了每日小目标的任务都已达标，晚上自动静默免打扰
        let dailyGoals = store.goals.filter { $0.dailyTarget > 0 }
        if !dailyGoals.isEmpty && dailyGoals.allSatisfy(\.isDailyTargetMet) {
            return
        }

        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let minute = cal.component(.minute, from: now)
        let key = todayKey()

        // 3. 每日定时提醒
        if hour == store.reminderHour && minute == store.reminderMinute && lastDailyDayKey != key {
            lastDailyDayKey = key
            if let goal = pickBestGoalForReminder() {
                enqueueOrDeliver(buildPrompt(for: goal, reason: .dailyScheduled))
                return
            }
        }

        // 4. 自动学习「黄金习惯时段」提醒（过了习惯时段 15 分钟还没开张）
        if let peakHour = store.learnedPeakHour,
           hour == peakHour && minute >= 15 && lastPeakDayKey != key && store.totalTodayAllGoals == 0 {
            lastPeakDayKey = key
            if let goal = pickBestGoalForReminder() {
                enqueueOrDeliver(buildPrompt(for: goal, reason: .learnedPeakTime))
                return
            }
        }

        // 5. 「临门一脚」智能推一把（停顿超过 45 分钟，且只差 1~2 步就能达标或升级）
        if now.timeIntervalSince(lastLastMileDate) > 3 * 3600,
           let lastAct = store.lastActivityDate,
           now.timeIntervalSince(lastAct) > 45 * 60,
           let closeGoal = findCloseToMilestoneGoal() {
            lastLastMileDate = now
            enqueueOrDeliver(buildPrompt(for: closeGoal, reason: .lastMileNudge))
        }
    }

    /// 停手空档防打扰判断：如果用户正在高频敲键盘，先静静排队，等停手 6 秒后再滑出
    private func enqueueOrDeliver(_ prompt: ReminderPrompt) {
        if store.smartIdleWaitEnabled && currentInputIdleSeconds() < 5.0 {
            pendingPromptForIdle = prompt
        } else {
            deliver(prompt: prompt, forceVisual: false)
        }
    }

    private func currentInputIdleSeconds() -> Double {
        let keyIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        let mouseMoveIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved)
        let clickIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        return min(keyIdle, min(mouseMoveIdle, clickIdle))
    }

    // MARK: - Snooze 处理

    private func handleSnooze(_ choice: SnoozeChoice, for target: ReminderActionTarget) {
        dismiss()
        snoozeCountToday += 1
        switch target {
        case .goal(let goal):
            snoozeGoalID = goal.id
            snoozeTodoID = nil
            snoozeSubtaskID = nil
        case .todo(let todoID, let subtaskID, _, _, _):
            snoozeGoalID = nil
            snoozeTodoID = todoID
            snoozeSubtaskID = subtaskID
        }
        store.snoozeGoalTitle = target.displayTitle

        switch choice {
        case .minutes(let mins):
            let targetDate = Date().addingTimeInterval(TimeInterval(mins * 60))
            snoozeTriggerDate = targetDate
            snoozeWaitForIdle = false
            store.snoozeTargetDate = targetDate
            store.snoozeWaitingForIdle = false
        case .tomorrowMorning:
            let cal = Calendar.current
            let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) ?? Date().addingTimeInterval(86400)
            var comps = cal.dateComponents([.year, .month, .day], from: tomorrow)
            comps.hour = 9
            comps.minute = 0
            let targetDate = cal.date(from: comps) ?? tomorrow
            // 若是待办/子任务，直接同步回其 remindAt 字段，方便卡片展示「明天 09:00」！
            if case .todo(let tid, let sid, _, _, _) = target {
                if let subID = sid {
                    store.scheduleSubtaskReminder(todoID: tid, subtaskID: subID, remindAt: targetDate, smartIdle: false)
                } else {
                    store.scheduleTodoReminder(todoID: tid, remindAt: targetDate, smartIdle: false)
                }
                clearSnoozeState()
            } else {
                snoozeTriggerDate = targetDate
                snoozeWaitForIdle = false
                store.snoozeTargetDate = targetDate
                store.snoozeWaitingForIdle = false
            }
        case .nextIdle:
            snoozeTriggerDate = nil
            snoozeWaitForIdle = true
            snoozeIdleArmedAt = Date()
            store.snoozeTargetDate = nil
            store.snoozeWaitingForIdle = true
        }
    }

    private func clearSnoozeState() {
        snoozeTriggerDate = nil
        snoozeWaitForIdle = false
        snoozeIdleArmedAt = nil
        snoozeGoalID = nil
        snoozeTodoID = nil
        snoozeSubtaskID = nil
        store.snoozeTargetDate = nil
        store.snoozeWaitingForIdle = false
        store.snoozeGoalTitle = nil
    }

    // MARK: - 智能文案生成（结合触发原因 × 语气人格 × 连续推迟降门槛）

    private func buildPrompt(for goal: GoalItem, reason: ReminderTriggerReason) -> ReminderPrompt {
        let persona = store.reminderPersona

        // 连续推迟 >= 2 次：自动降门槛暖心模式！
        if reason == .snoozeFollowUp && snoozeCountToday >= 2 {
            return ReminderPrompt(
                reason: reason,
                title: "🫧 降门槛模式 · 只做 2 分钟就好",
                subtitle: "看来今天挺累的，别管「\(goal.title)」总量了，花 2 分钟动一下就放你走",
                goal: goal,
                showSprintButton: true
            )
        }

        switch reason {
        case .wakeUpOpening:
            let yest = store.yesterdayTotalAllGoals
            let yestStr = yest > 0 ? "昨日累计 +\(yest)，" : ""
            switch persona {
            case .gentle:
                return ReminderPrompt(reason: reason, title: "☀️ 早安开局 · \(goal.title)", subtitle: "\(yestStr)趁精力最满，先拿一个今日开门红？", goal: goal, showSprintButton: true)
            case .rpg:
                return ReminderPrompt(reason: reason, title: "⚔️ 今日副本已刷新 · \(goal.title)", subtitle: "\(yestStr)首杀奖励就绪，立刻拿下第 1 步！", goal: goal, showSprintButton: true)
            case .roast:
                return ReminderPrompt(reason: reason, title: "☀️ 电脑都开了 · \(goal.title)", subtitle: "\(yestStr)趁还没开始摸鱼，先把今天第 1 次刷了？", goal: goal, showSprintButton: true)
            }

        case .snoozeFollowUp:
            switch persona {
            case .gentle:
                return ReminderPrompt(reason: reason, title: "⏳ 约定时间到 · \(goal.title)", subtitle: "刚才说好的小约定还算数吗？先试 2 分钟也行 😉", goal: goal, showSprintButton: true)
            case .rpg:
                return ReminderPrompt(reason: reason, title: "⏳ 冷却结束 · \(goal.title)", subtitle: "暂停时间已到，继续推进任务拿经验值！", goal: goal, showSprintButton: true)
            case .roast:
                return ReminderPrompt(reason: reason, title: "⏳ 捉到你啦 · \(goal.title)", subtitle: "说好的稍后就是现在，这次别再点稍后咯", goal: goal, showSprintButton: true)
            }

        case .learnedPeakTime:
            return ReminderPrompt(
                reason: reason,
                title: "🧠 你的黄金习惯时段到了",
                subtitle: "平时这时候你最常推进「\(goal.title)」，今天也顺手开一局？",
                goal: goal,
                showSprintButton: true
            )

        case .lastMileNudge:
            if goal.dailyTarget > 0 && goal.todayCount < goal.dailyTarget {
                let left = goal.dailyTarget - goal.todayCount
                return ReminderPrompt(reason: reason, title: "🎯 临门一脚！今日只差 \(left) \(goal.unit)", subtitle: "「\(goal.title)」马上达成今日胜利，花 2 分钟收尾？", goal: goal, showSprintButton: true)
            }
            return ReminderPrompt(reason: reason, title: "✨ 差 \(goal.remainingToNextStage) \(goal.unit) 晋级 Lv.\(goal.currentLevel + 1)", subtitle: "「\(goal.title)」马上就要升级炸烟花啦！", goal: goal, showSprintButton: true)

        case .dailyScheduled, .preview, .sprintCompleted, .todoSubtaskSmart:
            switch persona {
            case .gentle:
                return ReminderPrompt(reason: reason, title: "🫧 今日轻提醒 · \(goal.title)", subtitle: goal.todayCount == 0 ? "今天还没点亮进度条呢，先做 2 分钟感受一下正反馈？" : "今日已推进 +\(goal.todayCount)，状态很棒，再攒一格？", goal: goal, showSprintButton: true)
            case .rpg:
                return ReminderPrompt(reason: reason, title: "🎮 每日悬赏 · \(goal.title)", subtitle: goal.dailyTarget > 0 ? "进度 \(goal.todayCount)/\(goal.dailyTarget)，完成即领今日胜利礼花！" : "当前 Lv.\(goal.currentLevel)，点击推进积累经验值！", goal: goal, showSprintButton: true)
            case .roast:
                return ReminderPrompt(reason: reason, title: "🔥 进度条盯着你呢 · \(goal.title)", subtitle: goal.todayCount == 0 ? "今天进度还是 0%，这波打算明天再怪自己吗？" : "才推进 +\(goal.todayCount) 就停了？再冲一下触发暴击！", goal: goal, showSprintButton: true)
            }
        }
    }

    // MARK: - 渲染分发（灵动岛横条 / 右下角卡片 / 极静微光）

    private func deliver(prompt: ReminderPrompt, forceVisual: Bool) {
        if store.reminderStyle == .silentGlow && !forceVisual {
            store.silentNudgeMessage = prompt.title
            DispatchQueue.main.asyncAfter(deadline: .now() + 12.0) { [weak self] in
                if self?.store.silentNudgeMessage == prompt.title {
                    self?.store.silentNudgeMessage = nil
                }
            }
            return
        }

        let isTodoTarget: Bool = {
            if case .todo = prompt.target { return true }
            return false
        }()

        if store.soundEnabled {
            if isTodoTarget {
                // 待办到点专属清脆高音双连音效，区别于目标提醒
                SoundEngine.shared.play(for: .criticalHit(stepInStage: 1), pack: store.soundPack)
            } else {
                SoundEngine.shared.preview(pack: store.soundPack)
            }
        }
        if store.hapticsEnabled {
            HapticEngine.trigger(for: isTodoTarget ? .stageClear(newLevel: 2) : .increment(stepInStage: 1, stageSize: 3))
        }

        let style: ReminderVisualStyle = (store.reminderStyle == .silentGlow) ? .dynamicIsland : store.reminderStyle
        presentPanel(prompt: prompt, style: style)
    }

    private func presentPanel(prompt: ReminderPrompt, style: ReminderVisualStyle) {
        let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main
        guard let screen else { return }
        let visible = screen.visibleFrame

        let isTodoTarget: Bool = {
            if case .todo = prompt.target { return true }
            return false
        }()
        let fxVariants = ReminderFXVariant.allCases
        let fx = fxVariants[fxCursor % fxVariants.count]
        fxCursor += 1

        let size: NSSize
        let finalOrigin: NSPoint

        if isTodoTarget {
            // 4 套待办样式搭配不同进场方位（正上极光卡 / 右上声呐滑入 / 正上镜面胶囊 / 右下星火跃起）
            switch fx {
            case .auroraCard:
                size = NSSize(width: 476, height: 156)
                finalOrigin = NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 14)
            case .sonarSlide:
                size = NSSize(width: 464, height: 146)
                finalOrigin = NSPoint(x: visible.maxX - size.width - 14, y: visible.maxY - size.height - 14)
            case .spotlightPill:
                size = NSSize(width: 512, height: 126)
                finalOrigin = NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 12)
            case .sparkleCorner:
                size = NSSize(width: 436, height: 156)
                finalOrigin = NSPoint(x: visible.maxX - size.width - 16, y: visible.minY + 18)
            }
        } else {
            switch style {
            case .dynamicIsland, .silentGlow:
                size = NSSize(width: 640, height: 132)
                finalOrigin = NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 2)
            case .cornerCard:
                size = NSSize(width: 392, height: 146)
                finalOrigin = NSPoint(x: visible.maxX - size.width - 18, y: visible.minY + 20)
            }
        }

        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(origin: finalOrigin, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = .popUpMenu
            p.isFloatingPanel = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            self.panel = p
        }

        guard let panel else { return }
        panel.level = .popUpMenu

        let onInc: () -> Void = { [weak self] in
            self?.clearSnoozeState()
            self?.dismiss()
            guard let store = self?.store else { return }
            switch prompt.target {
            case .goal(let goal):
                if store.goals.contains(where: { $0.id == goal.id }) {
                    store.increment(goalID: goal.id, by: goal.stepSize, showToast: false)
                }
            case .todo(let todoID, let subtaskID, _, _, _):
                if let subID = subtaskID {
                    store.toggleSubtask(todoID: todoID, subtaskID: subID)
                } else {
                    store.toggleTodo(id: todoID)
                }
            }
        }
        let onSprint: () -> Void = { [weak self] in
            self?.clearSnoozeState()
            self?.dismiss()
            guard let store = self?.store else { return }
            switch prompt.target {
            case .goal(let goal):
                store.startMicroSprint(for: goal, seconds: 120)
            case .todo(let todoID, let subtaskID, _, _, _):
                if let todo = store.todos.first(where: { $0.id == todoID }) {
                    let sub = subtaskID.flatMap { todo.findSubtask(id: $0) }
                    store.startTodoMicroSprint(todo: todo, subtask: sub, seconds: 120)
                }
            }
        }
        let onSnooze: (SnoozeChoice) -> Void = { [weak self] choice in
            self?.handleSnooze(choice, for: prompt.target)
        }
        let onDismiss: () -> Void = { [weak self] in
            self?.dismiss()
        }

        let rootView: AnyView
        if isTodoTarget {
            rootView = AnyView(TodoReminderCardView(prompt: prompt, fx: fx, onComplete: onInc, onStartSprint: onSprint, onSnooze: onSnooze, onDismiss: onDismiss))
        } else if style == .cornerCard {
            rootView = AnyView(CornerReminderCardView(prompt: prompt, onIncrement: onInc, onStartSprint: onSprint, onSnooze: onSnooze, onDismiss: onDismiss))
        } else {
            rootView = AnyView(DynamicIslandReminderView(prompt: prompt, fx: fx, onIncrement: onInc, onStartSprint: onSprint, onSnooze: onSnooze, onDismiss: onDismiss))
        }

        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hosting

        // 窗口一步到位定帧，所有进场弹簧位移/缩放完全交由 SwiftUI 120fps GPU 驱动，彻底消除玻璃闪烁与跳帧！
        panel.setFrame(NSRect(origin: finalOrigin, size: size), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
    }

    func dismiss() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                panel.orderOut(nil)
            }
        })
    }

    // MARK: - Helpers

    private func todayKey() -> String {
        let cal = Calendar.current
        let now = Date()
        return "\(cal.component(.year, from: now))-\(cal.component(.month, from: now))-\(cal.component(.day, from: now))"
    }

    private func findCloseToMilestoneGoal() -> GoalItem? {
        if let g = store.goals.first(where: { !$0.isCompleted && $0.dailyTarget > 0 && $0.todayCount > 0 && $0.todayCount < $0.dailyTarget && ($0.dailyTarget - $0.todayCount) <= $0.stepSize * 2 }) {
            return g
        }
        if let g = store.goals.first(where: { !$0.isCompleted && $0.todayCount > 0 && $0.remainingToNextStage > 0 && $0.remainingToNextStage <= $0.stepSize * 2 }) {
            return g
        }
        return nil
    }

    private func pickBestGoalForReminder() -> GoalItem? {
        if let close = findCloseToMilestoneGoal() { return close }
        if let active = store.activeGoal, !active.isCompleted { return active }
        return store.goals.first(where: { !$0.isCompleted }) ?? store.goals.first
    }

    private func sampleGoal() -> GoalItem {
        GoalItem(
            title: "回译练习",
            unit: "次",
            icon: "sparkles",
            currentCount: 5,
            targetCount: 400,
            stageSize: 10,
            stepSize: 1,
            dailyTarget: 5,
            theme: .glacier
        )
    }
}
