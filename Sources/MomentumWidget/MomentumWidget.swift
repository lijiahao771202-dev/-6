import Foundation
import SwiftUI
import WidgetKit

// MARK: - 共享数据模型与读写（与主 App 共享 state.json）

enum SharedGoalTheme: String, Codable {
    case glacier, emerald, amber, aurora, coral

    var primaryColor: Color {
        switch self {
        case .glacier: return Color(red: 0.22, green: 0.74, blue: 0.98)
        case .emerald: return Color(red: 0.16, green: 0.84, blue: 0.62)
        case .amber:   return Color(red: 0.98, green: 0.72, blue: 0.22)
        case .aurora:  return Color(red: 0.68, green: 0.48, blue: 0.99)
        case .coral:   return Color(red: 0.99, green: 0.44, blue: 0.46)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .glacier: return Color(red: 0.42, green: 0.91, blue: 1.00)
        case .emerald: return Color(red: 0.46, green: 0.96, blue: 0.78)
        case .amber:   return Color(red: 1.00, green: 0.87, blue: 0.44)
        case .aurora:  return Color(red: 0.93, green: 0.56, blue: 0.98)
        case .coral:   return Color(red: 1.00, green: 0.65, blue: 0.46)
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [primaryColor, secondaryColor], startPoint: .leading, endPoint: .trailing)
    }
}

struct SharedCheckInLog: Codable, Identifiable {
    let id: UUID
    let timestamp: Date
    let delta: Int

    init(id: UUID = UUID(), timestamp: Date = Date(), delta: Int) {
        self.id = id
        self.timestamp = timestamp
        self.delta = delta
    }
}

struct SharedGoalItem: Codable, Identifiable {
    let id: UUID
    var title: String
    var unit: String
    var icon: String
    var currentCount: Int
    var targetCount: Int
    var stageSize: Int
    var theme: SharedGoalTheme
    var createdAt: Date
    var logs: [SharedCheckInLog]

    var overallProgress: Double {
        guard targetCount > 0 else { return 0 }
        return min(1.0, Double(currentCount) / Double(targetCount))
    }

    var percentageText: String {
        let pct = overallProgress * 100.0
        if pct == 0 || pct >= 100 { return String(format: "%.0f%%", pct) }
        return String(format: "%.1f%%", pct)
    }

    var currentLevel: Int {
        (currentCount / max(1, stageSize)) + 1
    }

    var stageCount: Int {
        if currentCount > 0 && currentCount >= targetCount { return stageSize }
        return currentCount % max(1, stageSize)
    }

    var todayCount: Int {
        let cal = Calendar.current
        let sum = logs.filter { cal.isDateInToday($0.timestamp) }.reduce(0) { $0 + $1.delta }
        return max(0, sum)
    }
}

struct SharedPersistedState: Codable {
    var goals: [SharedGoalItem]
    var activeGoalID: UUID?
    var soundEnabled: Bool
    var hapticsEnabled: Bool
    var showDesktopWidget: Bool
    var widgetSizeMode: String
    var windowLevelMode: String
}

enum WidgetDataStore {
    static let storageURL: URL = {
        // 沙盒内 FileManager.homeDirectoryForCurrentUser 指向 Container，
        // 用 getpwuid 获取真实用户主目录以与主 App 共享 state.json
        let realHomePath: String = {
            if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
                return String(cString: dir)
            }
            return FileManager.default.homeDirectoryForCurrentUser.path
        }()
        let dir = URL(fileURLWithPath: realHomePath, isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("MomentumGlass", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("state.json")
    }()

    static func loadState() -> SharedPersistedState {
        if let data = try? Data(contentsOf: storageURL),
           let state = try? JSONDecoder().decode(SharedPersistedState.self, from: data),
           !state.goals.isEmpty {
            return state
        }
        let sample = SharedGoalItem(
            id: UUID(),
            title: "英语回译练习",
            unit: "次",
            icon: "character.book.closed.fill",
            currentCount: 0,
            targetCount: 1000,
            stageSize: 10,
            theme: .glacier,
            createdAt: Date(),
            logs: []
        )
        return SharedPersistedState(
            goals: [sample],
            activeGoalID: sample.id,
            soundEnabled: true,
            hapticsEnabled: true,
            showDesktopWidget: false,
            widgetSizeMode: "expanded",
            windowLevelMode: "desktop"
        )
    }

    static func incrementURL(for goalID: UUID) -> URL {
        URL(string: "momentumglass://increment/\(goalID.uuidString)")!
    }
}

// MARK: - Timeline Provider

struct MomentumEntry: TimelineEntry {
    let date: Date
    let goals: [SharedGoalItem]
    let activeGoalID: UUID?

    var activeGoal: SharedGoalItem? {
        if let activeGoalID, let found = goals.first(where: { $0.id == activeGoalID }) {
            return found
        }
        return goals.first
    }
}

struct MomentumProvider: TimelineProvider {
    func placeholder(in context: Context) -> MomentumEntry {
        let state = WidgetDataStore.loadState()
        return MomentumEntry(date: Date(), goals: state.goals, activeGoalID: state.activeGoalID)
    }

    func getSnapshot(in context: Context, completion: @escaping (MomentumEntry) -> Void) {
        let state = WidgetDataStore.loadState()
        completion(MomentumEntry(date: Date(), goals: state.goals, activeGoalID: state.activeGoalID))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MomentumEntry>) -> Void) {
        let state = WidgetDataStore.loadState()
        let entry = MomentumEntry(date: Date(), goals: state.goals, activeGoalID: state.activeGoalID)
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

// MARK: - 小组件 UI（原生适配小 / 中 / 大三种尺寸 & 系统液态玻璃背景）

struct MomentumWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MomentumEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .systemMedium:
                mediumView
            case .systemLarge:
                largeView
            default:
                mediumView
            }
        }
        .containerBackground(.clear, for: .widget)
    }

    @ViewBuilder
    private var smallView: some View {
        if let goal = entry.activeGoal {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: goal.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(goal.theme.primaryColor)
                    Text(goal.title)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }

                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(goal.currentCount)")
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                        Text("/\(goal.targetCount)")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Text("Lv.\(goal.currentLevel) · \(goal.percentageText)")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(goal.theme.primaryColor)
                }

                widgetProgressBar(progress: goal.overallProgress, theme: goal.theme, height: 7)

                HStack {
                    if goal.todayCount > 0 {
                        Text("今日 +\(goal.todayCount)")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("阶段 \(goal.stageCount)/\(goal.stageSize)")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Link(destination: WidgetDataStore.incrementURL(for: goal.id)) {
                        Text("+1")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 4)
                            .background(goal.theme.gradient, in: Capsule())
                    }
                }
            }
            .padding(2)
            .widgetURL(WidgetDataStore.incrementURL(for: goal.id))
        }
    }

    @ViewBuilder
    private var mediumView: some View {
        if entry.goals.count <= 1, let goal = entry.activeGoal {
            // 单目标精致双层视图
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: goal.icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(goal.theme.primaryColor)
                        .frame(width: 24, height: 24)
                        .background(goal.theme.primaryColor.opacity(0.15), in: Circle())
                    Text(goal.title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    Spacer()
                    Text("Lv.\(goal.currentLevel)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(goal.theme.primaryColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(goal.theme.primaryColor.opacity(0.14), in: Capsule())
                }

                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(goal.currentCount)")
                                .font(.system(size: 32, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                            Text("/ \(goal.targetCount) \(goal.unit)")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Text("\(goal.percentageText) · 今日 +\(goal.todayCount) · 阶段 \(goal.stageCount)/\(goal.stageSize)")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Link(destination: WidgetDataStore.incrementURL(for: goal.id)) {
                        HStack(spacing: 3) {
                            Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                            Text("1").font(.system(size: 14, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(goal.theme.gradient, in: Capsule())
                    }
                }

                VStack(spacing: 5) {
                    widgetProgressBar(progress: goal.overallProgress, theme: goal.theme, height: 9)
                    widgetStageBar(stageCount: goal.stageCount, stageSize: goal.stageSize, theme: goal.theme)
                }
            }
            .padding(2)
        } else {
            // 多目标（2~3 个并排展示）
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(entry.goals.prefix(3))) { goal in
                    compactGoalRow(goal)
                }
                Spacer(minLength: 0)
            }
            .padding(2)
        }
    }

    @ViewBuilder
    private var largeView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "drop.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(entry.activeGoal?.theme.primaryColor ?? SharedGoalTheme.glacier.primaryColor)
                Text("激励进度条")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                Spacer()
                Text("\(entry.goals.count) 个目标")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            ForEach(Array(entry.goals.prefix(4))) { goal in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: goal.icon)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(goal.theme.primaryColor)
                        Text(goal.title)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                        Text("Lv.\(goal.currentLevel)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(goal.theme.primaryColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(goal.theme.primaryColor.opacity(0.14), in: Capsule())
                        Spacer()
                        Text("\(goal.currentCount)/\(goal.targetCount)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Link(destination: WidgetDataStore.incrementURL(for: goal.id)) {
                            Text("+1")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3.5)
                                .background(goal.theme.gradient, in: Capsule())
                        }
                    }
                    widgetProgressBar(progress: goal.overallProgress, theme: goal.theme, height: 7)
                    widgetStageBar(stageCount: goal.stageCount, stageSize: goal.stageSize, theme: goal.theme)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Spacer(minLength: 0)
        }
        .padding(2)
    }

    @ViewBuilder
    private func compactGoalRow(_ goal: SharedGoalItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: goal.icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(goal.theme.primaryColor)
                Text(goal.title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(goal.currentCount)/\(goal.targetCount)")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(goal.percentageText)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(goal.theme.primaryColor)
                    .monospacedDigit()
                Link(destination: WidgetDataStore.incrementURL(for: goal.id)) {
                    Text("+1")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(goal.theme.gradient, in: Capsule())
                }
            }
            widgetProgressBar(progress: goal.overallProgress, theme: goal.theme, height: 6)
        }
    }

    @ViewBuilder
    private func widgetProgressBar(progress: Double, theme: SharedGoalTheme, height: CGFloat) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let clamped = max(0, min(1, progress))
            let fillW = clamped > 0 ? max(height, w * clamped) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                if fillW > 0 {
                    Capsule()
                        .fill(theme.gradient)
                        .frame(width: fillW, height: height)
                }
            }
        }
        .frame(height: height)
    }

    @ViewBuilder
    private func widgetStageBar(stageCount: Int, stageSize: Int, theme: SharedGoalTheme) -> some View {
        if stageSize <= 12 {
            HStack(spacing: 3) {
                ForEach(0..<stageSize, id: \.self) { idx in
                    Capsule()
                        .fill(idx < stageCount ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(Color.primary.opacity(0.11)))
                        .frame(height: 3.5)
                }
            }
        } else {
            widgetProgressBar(progress: Double(stageCount) / Double(max(1, stageSize)), theme: theme, height: 3.5)
        }
    }
}

// MARK: - Widget 入口

struct MomentumProgressWidget: Widget {
    let kind: String = "MomentumProgressWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MomentumProvider()) { entry in
            MomentumWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("激励进度条")
        .description("随时查看你的目标进度，点击 +1 立即推进并触发激励反馈。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct MomentumWidgetBundle: WidgetBundle {
    var body: some Widget {
        MomentumProgressWidget()
    }
}
