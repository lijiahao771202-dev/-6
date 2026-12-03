import SwiftUI

/// 曲线视图模式
enum CompoundChartMode: String, CaseIterable, Identifiable {
    case compound   // 复利质变曲线（突出蓄力→破局→起飞→质变）
    case cumulative // 真实累计趋势（客观线性累计 + 未来预测）

    var id: String { rawValue }

    var label: String {
        switch self {
        case .compound: return "复利质变"
        case .cumulative: return "真实累计"
        }
    }
}

/// 预测时间跨度
enum ProjectionHorizon: Int, CaseIterable, Identifiable {
    case days30 = 30
    case days60 = 60
    case full = 90

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .days30: return "30天"
        case .days60: return "60天"
        case .full: return "90天"
        }
    }
}

/// 单个时间点的曲线采样
private struct TrajectoryPoint: Identifiable {
    let id: Int
    let dayOffset: Int          // 负数=过去，0=今天，正数=未来
    let date: Date
    let isFuture: Bool
    let actualCount: Double?    // 过去+今天的真实累计值
    let upperCount: Double      // 未来上沿（理想/每日达标 或 保持当前高配速）
    let lowerCount: Double      // 未来下沿（当前配速 或 放缓对照组）
}

/// 质变区间定义
private struct GrowthPhaseInfo {
    let name: String
    let tagline: String
    let range: ClosedRange<Double>
    let tint: Color

    static let all: [GrowthPhaseInfo] = [
        GrowthPhaseInfo(name: "蓄力潜伏", tagline: "种子扎根，最难熬却最值钱", range: 0.0...0.15, tint: Color(red: 0.35, green: 0.65, blue: 0.96)),
        GrowthPhaseInfo(name: "破局爬坡", tagline: "跨过惯性拐点，逐渐进入顺手区", range: 0.15...0.45, tint: Color(red: 0.16, green: 0.78, blue: 0.58)),
        GrowthPhaseInfo(name: "复利起飞", tagline: "手感与积累共振，加速滚雪球", range: 0.45...0.80, tint: Color(red: 0.64, green: 0.40, blue: 0.96)),
        GrowthPhaseInfo(name: "质变大师", tagline: "量变彻底引爆质变，稳步登顶", range: 0.80...1.0, tint: Color(red: 0.96, green: 0.58, blue: 0.14))
    ]

    static func phase(forRatio ratio: Double) -> GrowthPhaseInfo {
        let clamped = max(0.0, min(1.0, ratio))
        for p in all.reversed() where clamped >= p.range.lowerBound {
            return p
        }
        return all[0]
    }
}

/// 曲线上的称号质变节点
private struct CurveMilestoneNode: Identifiable {
    let id: Int
    let rankName: String
    let tierIndex: Int
    let targetCount: Double
    let dayOffset: Int
    let date: Date
    let isReached: Bool
}

/// 每个子目标的「积累效应与质变曲线」原生液态玻璃主视图
struct CompoundEffectView: View {
    @ObservedObject var store: GoalStore
    @State var selectedGoalID: UUID
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var chartMode: CompoundChartMode = .compound
    @State private var horizon: ProjectionHorizon = .days60
    @State private var hoveredIndex: Int?
    @State private var beaconPulse = false

    private var selectedGoal: GoalItem? {
        store.goals.first(where: { $0.id == selectedGoalID }) ?? store.goals.first
    }

    private var siblingGoals: [GoalItem] {
        guard let goal = selectedGoal else { return store.goals }
        if let gid = goal.parentGroupID {
            return store.childGoals(of: gid)
        }
        return store.standaloneGoals
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topNavigationBar

            if let goal = selectedGoal {
                let analysis = buildAnalysis(for: goal)
                goalHeaderStrip(goal: goal, analysis: analysis)
                curveCanvasCard(goal: goal, analysis: analysis)
                bottomInsightsGrid(goal: goal, analysis: analysis)
            } else {
                Text("暂无目标数据")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 260)
            }
        }
        .padding(18)
        .frame(width: 604)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                beaconPulse = true
            }
        }
    }

    // MARK: - 顶部大目标 & 子目标快速切换条

    private var topNavigationBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(selectedGoal?.theme.readableAccent(for: colorScheme) ?? .accentColor)
                Text("积累效应")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
            }

            // 如果有多个大目标，提供轻量切换菜单
            if store.groups.count > 1 || (!store.groups.isEmpty && !store.standaloneGoals.isEmpty) {
                Menu {
                    ForEach(store.groups) { group in
                        let children = store.childGoals(of: group.id)
                        if !children.isEmpty {
                            Menu(group.title) {
                                ForEach(children) { item in
                                    Button(item.title) {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                            selectedGoalID = item.id
                                            hoveredIndex = nil
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if !store.standaloneGoals.isEmpty {
                        Divider()
                        ForEach(store.standaloneGoals) { item in
                            Button(item.title) {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                    selectedGoalID = item.id
                                    hoveredIndex = nil
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3.5) {
                        Text(currentGroupTitle)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // 当前组内子目标横向胶囊直切
            HStack(spacing: 4) {
                ForEach(siblingGoals) { item in
                    let isSelected = item.id == selectedGoal?.id
                    let accent = item.theme.readableAccent(for: colorScheme)
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                            selectedGoalID = item.id
                            hoveredIndex = nil
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(item.theme.primaryColor)
                                .frame(width: 6, height: 6)
                            Text(item.title)
                                .font(.system(size: 11, weight: isSelected ? .bold : .medium, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? accent : .secondary)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(
                                isSelected
                                    ? item.theme.primaryColor.opacity(colorScheme == .dark ? 0.24 : 0.16)
                                    : Color.primary.opacity(0.05)
                            )
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                isSelected ? item.theme.primaryColor.opacity(0.45) : .clear,
                                lineWidth: 0.75
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 4)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("关闭")
        }
    }

    private var currentGroupTitle: String {
        guard let goal = selectedGoal else { return "全部" }
        if let gid = goal.parentGroupID, let g = store.group(for: gid) {
            return g.title
        }
        return "独立目标"
    }

    // MARK: - 目标概览 + 模式与跨度切换

    private func goalHeaderStrip(goal: GoalItem, analysis: CompoundAnalysis) -> some View {
        let accent = goal.theme.readableAccent(for: colorScheme)
        let rankName = store.rankName(for: goal)

        return HStack(spacing: 10) {
            Image(systemName: goal.icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(goal.theme.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .shadow(color: goal.theme.primaryColor.opacity(0.32), radius: 5, y: 2)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text(goal.title)
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                    Text("\(rankName) · Lv.\(goal.currentLevel)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(goal.theme.primaryColor.opacity(colorScheme == .dark ? 0.22 : 0.14), in: Capsule())
                    Text(analysis.currentPhase.name + "期")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    if goal.isUnlimited {
                        Text("已累计 \(goal.currentCount) \(goal.unit)")
                    } else {
                        Text("\(goal.currentCount) / \(goal.targetCount) \(goal.unit) (\(goal.percentageText))")
                    }
                    Text("·")
                    Text(analysis.currentPhase.tagline)
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 6)

            // 曲线视角切换（复利质变 / 真实累计）
            HStack(spacing: 2) {
                ForEach(CompoundChartMode.allCases) { mode in
                    let active = chartMode == mode
                    Button {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                            chartMode = mode
                        }
                    } label: {
                        Text(mode.label)
                            .font(.system(size: 10.5, weight: active ? .bold : .medium, design: .rounded))
                            .foregroundStyle(active ? .primary : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(active ? Color.primary.opacity(0.11) : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Color.primary.opacity(0.055), in: Capsule())

            // 未来跨度切换（30 / 60 / 90天）
            HStack(spacing: 2) {
                ForEach(ProjectionHorizon.allCases) { h in
                    let active = horizon == h
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            horizon = h
                            hoveredIndex = nil
                        }
                    } label: {
                        Text(h.label)
                            .font(.system(size: 10, weight: active ? .bold : .medium, design: .rounded))
                            .foregroundStyle(active ? accent : .secondary)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 4)
                            .background(active ? goal.theme.primaryColor.opacity(0.15) : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Color.primary.opacity(0.05), in: Capsule())
        }
    }

    // MARK: - 核心液态玻璃曲线画布（过去实线 + 呼吸光点 + 双虚线剪刀差 + 质变分区 + 悬停查值）

    private func curveCanvasCard(goal: GoalItem, analysis: CompoundAnalysis) -> some View {
        let accent = goal.theme.readableAccent(for: colorScheme)
        let goldColor = colorScheme == .dark
            ? Color(red: 1.0, green: 0.78, blue: 0.24)
            : Color(red: 0.86, green: 0.50, blue: 0.04)
        let lowerLineColor = Color.primary.opacity(colorScheme == .dark ? 0.36 : 0.30)

        return VStack(alignment: .leading, spacing: 8) {
            // 图例栏
            HStack(spacing: 12) {
                legendDot(color: goal.theme.primaryColor, dashed: false, text: "已走过的积累")
                legendDot(color: goldColor, dashed: true, text: analysis.upperCurveLabel)
                legendDot(color: lowerLineColor, dashed: true, text: analysis.lowerCurveLabel)

                Spacer()

                if analysis.scissorGapCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .bold))
                        Text("\(horizon.rawValue)天剪刀差 +\(analysis.scissorGapCount) \(goal.unit)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(goldColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(goldColor.opacity(colorScheme == .dark ? 0.18 : 0.12), in: Capsule())
                }
            }

            // 互动曲线画布
            GeometryReader { geo in
                let padL: CGFloat = 40
                let padR: CGFloat = 18
                let padT: CGFloat = 22
                let padB: CGFloat = 24
                let plotW = max(1, geo.size.width - padL - padR)
                let plotH = max(1, geo.size.height - padT - padB)
                let points = analysis.points
                let count = max(1, points.count - 1)

                let xForIndex: (Int) -> CGFloat = { idx in
                    padL + plotW * CGFloat(idx) / CGFloat(count)
                }
                let yForValue: (Double) -> CGFloat = { rawValue in
                    let norm = normalizedY(rawValue: rawValue, analysis: analysis)
                    return padT + plotH * (1.0 - CGFloat(norm))
                }

                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in
                        // 1. 质变 4 区间柔光背景（复利质变模式）
                        if chartMode == .compound {
                            for phase in GrowthPhaseInfo.all {
                                let yTop = padT + plotH * (1.0 - CGFloat(compoundCurve(phase.range.upperBound)))
                                let yBottom = padT + plotH * (1.0 - CGFloat(compoundCurve(phase.range.lowerBound)))
                                let rect = CGRect(x: padL, y: yTop, width: plotW, height: max(1, yBottom - yTop))
                                ctx.fill(Path(rect), with: .color(phase.tint.opacity(colorScheme == .dark ? 0.08 : 0.055)))

                                // 区域顶部分界虚线
                                if phase.range.upperBound < 0.99 {
                                    var div = Path()
                                    div.move(to: CGPoint(x: padL, y: yTop))
                                    div.addLine(to: CGPoint(x: padL + plotW, y: yTop))
                                    ctx.stroke(
                                        div,
                                        with: .color(phase.tint.opacity(colorScheme == .dark ? 0.28 : 0.22)),
                                        style: StrokeStyle(lineWidth: 0.7, dash: [3, 4])
                                    )
                                }
                            }
                        } else {
                            // 真实累计模式：3 条极淡横向网格线
                            for step in 0...3 {
                                let ratio = CGFloat(step) / 3.0
                                let y = padT + plotH * (1.0 - ratio)
                                var line = Path()
                                line.move(to: CGPoint(x: padL, y: y))
                                line.addLine(to: CGPoint(x: padL + plotW, y: y))
                                ctx.stroke(line, with: .color(Color.primary.opacity(0.07)), lineWidth: 0.6)
                            }
                        }

                        // 2. 今日时间分界线
                        let todayIdx = analysis.todayIndex
                        let todayX = xForIndex(todayIdx)
                        var todayLine = Path()
                        todayLine.move(to: CGPoint(x: todayX, y: padT))
                        todayLine.addLine(to: CGPoint(x: todayX, y: padT + plotH))
                        ctx.stroke(
                            todayLine,
                            with: .color(goal.theme.primaryColor.opacity(0.32)),
                            style: StrokeStyle(lineWidth: 1.0, dash: [3, 3])
                        )

                        // 3. 未来双虚线之间的「坚持剪刀差」柔光带
                        if todayIdx < points.count - 1 {
                            let futureRange = todayIdx..<points.count
                            let upperPts = futureRange.map { CGPoint(x: xForIndex($0), y: yForValue(points[$0].upperCount)) }
                            let lowerPts = futureRange.map { CGPoint(x: xForIndex($0), y: yForValue(points[$0].lowerCount)) }

                            if upperPts.count >= 2 {
                                var ribbon = Path()
                                ribbon.move(to: upperPts[0])
                                for p in upperPts.dropFirst() { ribbon.addLine(to: p) }
                                for p in lowerPts.reversed() { ribbon.addLine(to: p) }
                                ribbon.closeSubpath()

                                ctx.fill(
                                    ribbon,
                                    with: .linearGradient(
                                        Gradient(colors: [
                                            goldColor.opacity(colorScheme == .dark ? 0.24 : 0.16),
                                            goal.theme.primaryColor.opacity(colorScheme == .dark ? 0.12 : 0.08)
                                        ]),
                                        startPoint: CGPoint(x: todayX, y: padT),
                                        endPoint: CGPoint(x: padL + plotW, y: padT + plotH)
                                    )
                                )

                                // 下沿虚线（当前配速 / 放缓对照）
                                let lowerPath = smoothPath(points: lowerPts)
                                ctx.stroke(
                                    lowerPath,
                                    with: .color(lowerLineColor),
                                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [4, 4])
                                )

                                // 上沿虚线（每日达标 / 保持高势能）
                                let upperPath = smoothPath(points: upperPts)
                                ctx.stroke(
                                    upperPath,
                                    with: .linearGradient(
                                        Gradient(colors: [goal.theme.primaryColor, goldColor]),
                                        startPoint: CGPoint(x: todayX, y: padT + plotH),
                                        endPoint: CGPoint(x: padL + plotW, y: padT)
                                    ),
                                    style: StrokeStyle(lineWidth: 2.3, lineCap: .round, dash: [5.5, 4])
                                )
                            }
                        }

                        // 4. 过去 + 今天的真实实线曲线 & 底部渐变光雾
                        let pastPts = (0...todayIdx).map { i in
                            CGPoint(x: xForIndex(i), y: yForValue(points[i].actualCount ?? 0))
                        }
                        if pastPts.count >= 2 {
                            let solidCurve = smoothPath(points: pastPts)
                            var area = solidCurve
                            area.addLine(to: CGPoint(x: pastPts.last!.x, y: padT + plotH))
                            area.addLine(to: CGPoint(x: pastPts.first!.x, y: padT + plotH))
                            area.closeSubpath()

                            ctx.fill(
                                area,
                                with: .linearGradient(
                                    Gradient(colors: [
                                        goal.theme.primaryColor.opacity(colorScheme == .dark ? 0.42 : 0.28),
                                        goal.theme.primaryColor.opacity(0.02)
                                    ]),
                                    startPoint: CGPoint(x: padL, y: padT),
                                    endPoint: CGPoint(x: padL, y: padT + plotH)
                                )
                            )

                            ctx.stroke(
                                solidCurve,
                                with: .linearGradient(
                                    Gradient(colors: [goal.theme.primaryColor, goal.theme.secondaryColor]),
                                    startPoint: CGPoint(x: padL, y: padT + plotH),
                                    endPoint: CGPoint(x: todayX, y: padT)
                                ),
                                style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
                            )
                        }

                        // 5. 称号质变节点标记（钉在曲线上）
                        for node in analysis.milestones {
                            guard let idx = points.firstIndex(where: { $0.dayOffset == node.dayOffset }) else { continue }
                            let pt = CGPoint(x: xForIndex(idx), y: yForValue(node.targetCount))
                            let outer = CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9)
                            let inner = CGRect(x: pt.x - 2.5, y: pt.y - 2.5, width: 5, height: 5)
                            ctx.fill(Path(ellipseIn: outer), with: .color(goldColor.opacity(0.28)))
                            ctx.fill(Path(ellipseIn: inner), with: .color(node.isReached ? goal.theme.primaryColor : goldColor))
                        }

                        // 6. 鼠标悬停指示竖线
                        if let hIdx = hoveredIndex, hIdx >= 0, hIdx < points.count {
                            let hx = xForIndex(hIdx)
                            var vLine = Path()
                            vLine.move(to: CGPoint(x: hx, y: padT))
                            vLine.addLine(to: CGPoint(x: hx, y: padT + plotH))
                            ctx.stroke(vLine, with: .color(Color.primary.opacity(0.28)), lineWidth: 0.9)

                            let ptVal = points[hIdx].isFuture ? points[hIdx].upperCount : (points[hIdx].actualCount ?? 0)
                            let hy = yForValue(ptVal)
                            let dotRect = CGRect(x: hx - 4.5, y: hy - 4.5, width: 9, height: 9)
                            ctx.fill(Path(ellipseIn: dotRect), with: .color(points[hIdx].isFuture ? goldColor : goal.theme.primaryColor))
                            ctx.stroke(Path(ellipseIn: dotRect), with: .color(.white), lineWidth: 1.5)
                        }
                    }

                    // Y 轴刻度标签（左）
                    ForEach(0..<4, id: \.self) { step in
                        let ratio = Double(step) / 3.0
                        let y = padT + plotH * (1.0 - CGFloat(ratio))
                        Text(yAxisLabel(step: step, analysis: analysis))
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary.opacity(0.85))
                            .frame(width: padL - 6, alignment: .trailing)
                            .position(x: (padL - 6) / 2, y: y)
                    }

                    // 复利质变 4 区间微标签（右侧极克制显示）
                    if chartMode == .compound {
                        ForEach(Array(GrowthPhaseInfo.all.enumerated()), id: \.offset) { _, phase in
                            let midYRatio = (compoundCurve(phase.range.lowerBound) + compoundCurve(phase.range.upperBound)) * 0.5
                            let y = padT + plotH * (1.0 - CGFloat(midYRatio))
                            Text(phase.name)
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(phase.tint.opacity(colorScheme == .dark ? 0.75 : 0.72))
                                .position(x: padL + 30, y: y)
                                .allowsHitTesting(false)
                        }
                    }

                    // 未来质变称号气泡标签（最多显示 2 个，避免拥挤）
                    ForEach(analysis.milestones.filter { !$0.isReached }.prefix(2)) { node in
                        if let idx = points.firstIndex(where: { $0.dayOffset == node.dayOffset }) {
                            let x = min(padL + plotW - 42, max(padL + 42, xForIndex(idx)))
                            let y = max(padT + 10, yForValue(node.targetCount) - 16)
                            Text("👑 \(node.rankName) · \(shortDate(node.date))")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(goldColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(colorScheme == .dark ? 0.75 : 0.84))
                                )
                                .overlay(Capsule().strokeBorder(goldColor.opacity(0.45), lineWidth: 0.6))
                                .position(x: x, y: y)
                                .allowsHitTesting(false)
                        }
                    }

                    // 📍 当前位置呼吸光点
                    let todayIdx = analysis.todayIndex
                    let todayPt = CGPoint(x: xForIndex(todayIdx), y: yForValue(Double(goal.currentCount)))
                    ZStack {
                        Circle()
                            .fill(goal.theme.primaryColor.opacity(beaconPulse ? 0.16 : 0.36))
                            .frame(width: beaconPulse ? 20 : 12, height: beaconPulse ? 20 : 12)
                        Circle()
                            .fill(goal.theme.primaryColor)
                            .frame(width: 8.5, height: 8.5)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 1.6))
                            .shadow(color: goal.theme.primaryColor.opacity(0.65), radius: 5)
                    }
                    .position(todayPt)
                    .allowsHitTesting(false)

                    // X 轴关键日期标签（起点 / 今天 / 终点）
                    let startLabel = shortDate(points.first?.date ?? Date())
                    let endLabel = "+\(horizon.rawValue)天 (\(shortDate(points.last?.date ?? Date())))"
                    Text(startLabel)
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .position(x: padL + 16, y: geo.size.height - 9)
                    Text("今天")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .position(x: todayPt.x, y: geo.size.height - 9)
                    Text(endLabel)
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .position(x: padL + plotW - 38, y: geo.size.height - 9)

                    // 悬停实时浮层卡片
                    if let hIdx = hoveredIndex, hIdx >= 0, hIdx < points.count {
                        let p = points[hIdx]
                        hoverTooltip(point: p, goal: goal, analysis: analysis, goldColor: goldColor)
                            .position(
                                x: min(padL + plotW - 86, max(padL + 86, xForIndex(hIdx))),
                                y: padT + 26
                            )
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        let normX = (loc.x - padL) / max(1, plotW)
                        let idx = Int(round(normX * CGFloat(count)))
                        if idx >= 0 && idx < points.count {
                            hoveredIndex = idx
                        }
                    case .ended:
                        hoveredIndex = nil
                    }
                }
            }
            .frame(height: 214)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(goal.theme.primaryColor.opacity(colorScheme == .dark ? 0.22 : 0.16), lineWidth: 0.7)
                .allowsHitTesting(false)
        )
    }

    private func legendDot(color: Color, dashed: Bool, text: String) -> some View {
        HStack(spacing: 5) {
            if dashed {
                HStack(spacing: 2) {
                    Capsule().fill(color).frame(width: 5, height: 2.2)
                    Capsule().fill(color).frame(width: 5, height: 2.2)
                }
            } else {
                Capsule().fill(color).frame(width: 12, height: 2.8)
            }
            Text(text)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }

    private func hoverTooltip(point: TrajectoryPoint, goal: GoalItem, analysis: CompoundAnalysis, goldColor: Color) -> some View {
        let accent = goal.theme.readableAccent(for: colorScheme)
        let titleDate: String
        if point.dayOffset == 0 {
            titleDate = "今天 · \(shortDate(point.date))"
        } else if point.dayOffset < 0 {
            titleDate = "\(shortDate(point.date))（\(-point.dayOffset)天前）"
        } else {
            titleDate = "\(shortDate(point.date))（\(point.dayOffset)天后）"
        }

        let mainVal = point.isFuture ? Int(round(point.upperCount)) : Int(round(point.actualCount ?? 0))
        let ratio = analysis.scaleMax > 0 ? min(1.0, Double(mainVal) / analysis.scaleMax) : 0
        let predictedRank = goal.isUnlimited
            ? store.titleRankPack.tiers[store.titleRankPack.tierIndex(forUnlimitedStages: mainVal / max(1, goal.stageSize))]
            : store.titleRankPack.rankName(forProgress: ratio)

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(titleDate)
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(predictedRank)
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(point.isFuture ? goldColor : accent)
            }

            if point.isFuture {
                HStack(spacing: 6) {
                    Text("\(analysis.upperShortLabel)：\(Int(round(point.upperCount))) \(goal.unit)")
                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(goldColor)
                }
                let gap = max(0, Int(round(point.upperCount - point.lowerCount)))
                Text("\(analysis.lowerShortLabel)：\(Int(round(point.lowerCount)))（差 +\(gap)）")
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            } else {
                Text("累计 \(mainVal) \(goal.unit) · 势能 ×\(String(format: "%.2f", compoundMultiplier(ratio)))")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(accent)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(width: 168, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(colorScheme == .dark ? 0.88 : 0.92))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.7)
        )
        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
    }

    // MARK: - 底部 3 张极简质变洞察卡

    private func bottomInsightsGrid(goal: GoalItem, analysis: CompoundAnalysis) -> some View {
        let accent = goal.theme.readableAccent(for: colorScheme)
        let goldColor = colorScheme == .dark
            ? Color(red: 1.0, green: 0.78, blue: 0.24)
            : Color(red: 0.78, green: 0.44, blue: 0.02)

        return HStack(spacing: 8) {
            insightTile(
                icon: "sparkles",
                iconColor: accent,
                label: "当前质变阶段",
                value: analysis.currentPhase.name + "期",
                footnote: analysis.nextInflectionHint
            )

            insightTile(
                icon: "flame.fill",
                iconColor: Color.orange,
                label: "复利积累势能",
                value: "×\(String(format: "%.2f", analysis.currentMultiplier))",
                footnote: "活跃 \(analysis.activeDays) 天 · 连续 \(analysis.streakDays) 天"
            )

            insightTile(
                icon: "arrow.triangle.branch",
                iconColor: goldColor,
                label: "坚持剪刀差",
                value: analysis.scissorHeadline,
                footnote: analysis.scissorSubline
            )
        }
    }

    private func insightTile(icon: String, iconColor: Color, label: String, value: String, footnote: String) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(iconColor)
                Text(label)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Text(value)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text(footnote)
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.04))
        )
    }

    // MARK: - 复利曲线数学模型与数据分析

    private struct CompoundAnalysis {
        let points: [TrajectoryPoint]
        let todayIndex: Int
        let scaleMax: Double
        let currentPhase: GrowthPhaseInfo
        let currentMultiplier: Double
        let activeDays: Int
        let streakDays: Int
        let nextInflectionHint: String
        let upperCurveLabel: String
        let lowerCurveLabel: String
        let upperShortLabel: String
        let lowerShortLabel: String
        let scissorGapCount: Int
        let scissorHeadline: String
        let scissorSubline: String
        let milestones: [CurveMilestoneNode]
    }

    /// 指数复利映射 [0,1] -> [0,1]（前期蓄力平缓，中后期陡峭起飞，直观呈现量变→质变）
    private func compoundCurve(_ progress: Double) -> Double {
        let p = max(0.0, min(1.0, progress))
        let k = 2.35
        return (exp(k * p) - 1.0) / (exp(k) - 1.0)
    }

    private func compoundMultiplier(_ progress: Double) -> Double {
        let p = max(0.0, min(1.0, progress))
        return exp(2.35 * p)
    }

    private func normalizedY(rawValue: Double, analysis: CompoundAnalysis) -> Double {
        let ratio = analysis.scaleMax > 0 ? max(0.0, min(1.0, rawValue / analysis.scaleMax)) : 0
        switch chartMode {
        case .compound:
            return compoundCurve(ratio)
        case .cumulative:
            return ratio
        }
    }

    private func yAxisLabel(step: Int, analysis: CompoundAnalysis) -> String {
        let ratio = Double(step) / 3.0
        if chartMode == .compound {
            switch step {
            case 0: return "×1.0"
            case 1: return "×2.2"
            case 2: return "×4.8"
            default: return "×10.5"
            }
        } else {
            let v = Int(round(analysis.scaleMax * ratio))
            return "\(v)"
        }
    }

    private func smoothPath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }
        for i in 1..<points.count {
            let prev = points[i - 1]
            let curr = points[i]
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
    }

    private func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f.string(from: date)
    }

    private func buildAnalysis(for goal: GoalItem) -> CompoundAnalysis {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        // 1. 按天聚合历史净增量
        var dailyDelta: [Date: Int] = [:]
        for log in goal.logs {
            let day = cal.startOfDay(for: log.timestamp)
            dailyDelta[day, default: 0] += log.delta
        }

        let positiveDays = dailyDelta.filter { $0.value > 0 }.map(\.key).sorted()
        let activeDays = positiveDays.count

        // 计算连续打卡天数（到今天或昨天）
        var streak = 0
        var cursor = today
        if (dailyDelta[today] ?? 0) <= 0 {
            cursor = cal.date(byAdding: .day, value: -1, to: today) ?? today
        }
        while (dailyDelta[cursor] ?? 0) > 0 {
            streak += 1
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }

        // 2. 构建过去窗口（最少展示 7 天，最多 21 天，保证曲线构图舒展）
        let earliestDay = min(cal.startOfDay(for: goal.createdAt), positiveDays.first ?? today)
        let rawPastSpan = cal.dateComponents([.day], from: earliestDay, to: today).day ?? 0
        let pastDays = max(7, min(21, rawPastSpan + 2))

        // 从今日真实 currentCount 倒推过去每一天的累计值（确保终点严格等于 goal.currentCount）
        var pastCounts = Array(repeating: 0.0, count: pastDays + 1)
        pastCounts[pastDays] = Double(goal.currentCount)
        for stepBack in 0..<pastDays {
            let dayIdx = pastDays - stepBack
            let dayDate = cal.date(byAdding: .day, value: -(pastDays - dayIdx), to: today) ?? today
            let delta = max(0, dailyDelta[dayDate] ?? 0)
            pastCounts[dayIdx - 1] = max(0.0, pastCounts[dayIdx] - Double(delta))
        }

        // 3. 计算两条对比配速（剪刀差！）
        let targetDaily = Double(goal.dailyTarget > 0 ? goal.dailyTarget : max(goal.stepSize, goal.stageSize))
        let recentSpan = max(1, min(7, rawPastSpan + 1))
        var recentSum = 0.0
        for offset in 0..<recentSpan {
            let d = cal.date(byAdding: .day, value: -offset, to: today) ?? today
            recentSum += Double(max(0, dailyDelta[d] ?? 0))
        }
        // 避免测试刷数超出 currentCount 造成失真
        let effectiveRecent = min(Double(goal.currentCount), recentSum)
        let currentPace = effectiveRecent / Double(recentSpan)

        let upperPace: Double
        let lowerPace: Double
        let upperLabel: String
        let lowerLabel: String
        let upperShort: String
        let lowerShort: String

        if currentPace < 0.05 {
            // 尚未开动：对比「每天达标」vs「三天打鱼(35%)」
            upperPace = targetDaily
            lowerPace = max(0.2, targetDaily * 0.35)
            upperLabel = "每天达标(\(Int(round(targetDaily)))/天)"
            lowerLabel = "偶尔松懈"
            upperShort = "每天达标"
            lowerShort = "偶尔松懈"
        } else if currentPace < targetDaily * 0.90 {
            // 低于每日小目标：对比「每天达标」vs「保持当前节奏」
            upperPace = targetDaily
            lowerPace = currentPace
            upperLabel = "每天达标(\(Int(round(targetDaily)))/天)"
            lowerLabel = "当前节奏(\(String(format: "%.1f", currentPace))/天)"
            upperShort = "每天达标"
            lowerShort = "当前节奏"
        } else {
            // 已达到/超越目标：对比「稳住当前势能」vs「放缓一半」
            upperPace = currentPace
            lowerPace = max(0.2, currentPace * 0.45)
            upperLabel = "稳住当前势能(\(String(format: "%.1f", currentPace))/天)"
            lowerLabel = "若放缓一半"
            upperShort = "保持势能"
            lowerShort = "放缓一半"
        }

        // 4. 生成完整点列（过去 + 今天 + 未来 horizon 天）
        let futureDays = horizon.rawValue
        let capMax: Double? = goal.isUnlimited ? nil : Double(goal.targetCount)
        var points: [TrajectoryPoint] = []
        var idCounter = 0

        for i in 0...pastDays {
            let offset = i - pastDays
            let date = cal.date(byAdding: .day, value: offset, to: today) ?? today
            let val = pastCounts[i]
            points.append(
                TrajectoryPoint(
                    id: idCounter,
                    dayOffset: offset,
                    date: date,
                    isFuture: false,
                    actualCount: val,
                    upperCount: val,
                    lowerCount: val
                )
            )
            idCounter += 1
        }

        for d in 1...futureDays {
            let date = cal.date(byAdding: .day, value: d, to: today) ?? today
            var up = Double(goal.currentCount) + upperPace * Double(d)
            var lo = Double(goal.currentCount) + lowerPace * Double(d)
            if let cap = capMax {
                up = min(cap, up)
                lo = min(cap, lo)
            }
            points.append(
                TrajectoryPoint(
                    id: idCounter,
                    dayOffset: d,
                    date: date,
                    isFuture: true,
                    actualCount: nil,
                    upperCount: up,
                    lowerCount: lo
                )
            )
            idCounter += 1
        }

        // 5. 计算 Y 轴满刻度
        let maxProjected = points.map(\.upperCount).max() ?? Double(max(1, goal.targetCount))
        let scaleMax: Double
        if goal.isUnlimited {
            scaleMax = max(Double(goal.stageSize * 10), maxProjected * 1.12)
        } else if chartMode == .compound {
            scaleMax = Double(goal.targetCount)
        } else {
            // 真实累计模式：若未来 60 天就能接近总目标则用 targetCount，否则适度缩放让爬坡斜率更清晰
            scaleMax = maxProjected >= Double(goal.targetCount) * 0.55
                ? Double(goal.targetCount)
                : max(Double(goal.stageSize * 3), maxProjected * 1.18)
        }

        // 6. 提取未来曲线上能碰到的称号质变节点
        var milestones: [CurveMilestoneNode] = []
        if !goal.isUnlimited {
            let thresholds = TitleRankPack.progressThresholds
            let tiers = store.titleRankPack.tiers
            let currentTier = store.rankTierIndex(for: goal)
            for t in (currentTier + 1)..<tiers.count {
                let needed = ceil(Double(goal.targetCount) * thresholds[t])
                if let hit = points.first(where: { $0.isFuture && $0.upperCount >= needed }) {
                    milestones.append(
                        CurveMilestoneNode(
                            id: t,
                            rankName: tiers[t],
                            tierIndex: t,
                            targetCount: needed,
                            dayOffset: hit.dayOffset,
                            date: hit.date,
                            isReached: false
                        )
                    )
                }
            }
        }

        // 7. 底部 3 张洞察卡文案
        let currentProgressRatio = goal.isUnlimited
            ? min(1.0, Double(goal.completedStages) / 75.0)
            : goal.overallProgress
        let phase = GrowthPhaseInfo.phase(forRatio: currentProgressRatio)
        let multiplier = compoundMultiplier(currentProgressRatio)

        let nextInflectionHint = store.nextRankHint(for: goal) ?? "已达最高质变境界"

        let endUp = points.last?.upperCount ?? Double(goal.currentCount)
        let endLo = points.last?.lowerCount ?? Double(goal.currentCount)
        let gapCount = max(0, Int(round(endUp - endLo)))

        let scissorHeadline: String
        let scissorSubline: String
        if let firstMilestone = milestones.first {
            let daysUpper = firstMilestone.dayOffset
            let daysLower = lowerPace > 0 ? Int(ceil(max(0, firstMilestone.targetCount - Double(goal.currentCount)) / lowerPace)) : daysUpper + 30
            let saved = max(0, daysLower - daysUpper)
            if saved >= 2 {
                scissorHeadline = "提前 \(saved) 天晋升"
                scissorSubline = "\(shortDate(firstMilestone.date)) 冲入「\(firstMilestone.rankName)」"
            } else {
                scissorHeadline = "+\(gapCount) \(goal.unit)"
                scissorSubline = "\(futureDays)天多攒出的复利红利"
            }
        } else {
            scissorHeadline = "+\(gapCount) \(goal.unit)"
            scissorSubline = "\(futureDays)天坚持与松懈的差距"
        }

        return CompoundAnalysis(
            points: points,
            todayIndex: pastDays,
            scaleMax: max(1, scaleMax),
            currentPhase: phase,
            currentMultiplier: multiplier,
            activeDays: activeDays,
            streakDays: streak,
            nextInflectionHint: nextInflectionHint,
            upperCurveLabel: upperLabel,
            lowerCurveLabel: lowerLabel,
            upperShortLabel: upperShort,
            lowerShortLabel: lowerShort,
            scissorGapCount: gapCount,
            scissorHeadline: scissorHeadline,
            scissorSubline: scissorSubline,
            milestones: milestones
        )
    }
}
