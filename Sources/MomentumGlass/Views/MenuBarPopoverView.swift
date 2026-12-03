import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var store: GoalStore
    @ObservedObject private var launchManager = LaunchAtLoginManager.shared
    let onPreviewReminder: (Bool) -> Void

    @State private var isCreatingGroup = false
    @State private var editingGroup: GoalGroup?
    @State private var isCreatingGoal = false
    @State private var newGoalDefaultParentID: UUID?
    @State private var editingGoal: GoalItem?
    @State private var showHeatmap = false
    @State private var showSettings = false

    var body: some View {
        Group {
            if isCreatingGroup {
                GroupEditorSheet(
                    existingGroup: nil,
                    onSave: { title, icon, theme in
                        store.addGroup(title: title, icon: icon, theme: theme)
                        isCreatingGroup = false
                    },
                    onCancel: { isCreatingGroup = false }
                )
            } else if let groupToEdit = editingGroup {
                GroupEditorSheet(
                    existingGroup: groupToEdit,
                    onSave: { title, icon, theme in
                        var updated = groupToEdit
                        updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        updated.icon = icon
                        updated.theme = theme
                        store.updateGroup(updated)
                        editingGroup = nil
                    },
                    onCancel: { editingGroup = nil }
                )
            } else if isCreatingGoal {
                GoalEditorSheet(
                    existingGoal: nil,
                    groups: store.groups,
                    defaultParentGroupID: newGoalDefaultParentID,
                    recommendedTheme: store.recommendedDistinctTheme(forParentGroupID: newGoalDefaultParentID),
                    onSave: { parentID, title, unit, icon, _, target, stage, step, daily, inputMode, isUnlimited, theme in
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
                        isCreatingGoal = false
                    },
                    onCancel: { isCreatingGoal = false }
                )
            } else if let goalToEdit = editingGoal {
                GoalEditorSheet(
                    existingGoal: goalToEdit,
                    groups: store.groups,
                    defaultParentGroupID: goalToEdit.parentGroupID,
                    onSave: { parentID, title, unit, icon, current, target, stage, step, daily, inputMode, isUnlimited, theme in
                        var updated = goalToEdit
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
                        editingGoal = nil
                    },
                    onCancel: { editingGoal = nil }
                )
            } else {
                mainContent
            }
        }
        .frame(width: 360)
    }

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 顶部标题与双新建按钮
            HStack(spacing: 6) {
                Image(systemName: "drop.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(store.activeGoal?.theme.primaryColor ?? GoalTheme.glacier.primaryColor)
                Text("Momentum")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))

                Spacer()

                actionPillButton(title: "质变图", icon: "chart.xyaxis.line") {
                    CompoundEffectWindowController.shared.open(store: store, goalID: store.activeGoalID)
                }

                actionPillButton(title: "大目标", icon: "folder.badge.plus") {
                    isCreatingGroup = true
                }

                actionPillButton(title: "目标", icon: "plus") {
                    newGoalDefaultParentID = store.activeGroup?.id
                    isCreatingGoal = true
                }
            }

            // 努力足迹热力图（可折叠）
            if showHeatmap {
                heatmapSection
            }

            // 设置面板（可折叠）
            if showSettings {
                settingsSection
            } else {
                // 分层目标管理区
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(store.groups) { group in
                            groupSection(group)
                        }

                        if !store.standaloneGoals.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("独立目标 (\(store.standaloneGoals.count))")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                ForEach(store.standaloneGoals) { item in
                                    goalRow(item)
                                }
                            }
                        }

                        if store.groups.isEmpty && store.goals.isEmpty {
                            Text("还没有目标，点击右上角创建「大目标」或「目标」吧")
                                .font(.system(size: 12, design: .rounded))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: min(320, max(120, estimatedListHeight)))
            }

            Divider().opacity(0.3)

            controlsSection
        }
        .padding(14)
    }

    private var estimatedListHeight: CGFloat {
        let groupHeaderH = CGFloat(store.groups.count * 52)
        let goalRowH = CGFloat(store.goals.count * 48)
        let extra = store.standaloneGoals.isEmpty ? 0 : CGFloat(24)
        return groupHeaderH + goalRowH + extra + 20
    }

    // MARK: - 28 天努力足迹热力图

    private var heatmapSection: some View {
        let days = store.heatmapDays(count: 28)
        let maxCount = max(1, days.map(\.count).max() ?? 1)
        let accent = store.activeGoal?.theme.primaryColor ?? GoalTheme.glacier.primaryColor
        let activeDays = days.filter { $0.count > 0 }.count

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("近 28 天努力足迹")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                Spacer()
                Text("活跃 \(activeDays) 天 · 今日 +\(store.totalTodayAllGoals)")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 14), spacing: 4) {
                ForEach(days) { day in
                    let intensity = day.count == 0 ? 0.0 : max(0.25, min(1.0, Double(day.count) / Double(maxCount)))
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(day.count == 0 ? Color.primary.opacity(0.08) : accent.opacity(intensity))
                        .frame(height: 15)
                        .help("\(formatDate(day.date))：推进 \(day.count)")
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func formatDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "M月d日"
        return fmt.string(from: date)
    }

    // MARK: - 设置抽屉（音效包 / 提醒 / 开机自启 / 备份 / 快捷键）

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 1. 音效包选择
            VStack(alignment: .leading, spacing: 6) {
                Text("正反馈音效包（点击试听）")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(SoundPack.allCases) { pack in
                        let selected = store.soundPack == pack
                        Button {
                            store.soundPack = pack
                            if store.soundEnabled {
                                SoundEngine.shared.preview(pack: pack)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: pack.iconName)
                                    .font(.system(size: 10.5))
                                Text(pack.displayName)
                                    .font(.system(size: 11.5, weight: selected ? .bold : .medium, design: .rounded))
                                Spacer()
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                            )
                            .foregroundStyle(selected ? Color.accentColor : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 1.5 成长称号体系选择（大师 / 修仙 / 段位）+ 一键智能区分配色
            HStack(spacing: 6) {
                Text("称号体系")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Picker("", selection: $store.titleRankPack) {
                    ForEach(TitleRankPack.allCases) { pack in
                        Text(pack.displayName).tag(pack)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)

                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        store.smartDistributeColors(onlyResolveDuplicates: false)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "paintpalette.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("智能配色")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3.5)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("自动为同组子目标分配高区分度不撞色主题")
            }

            Divider().opacity(0.25)

            // 2. 智能提醒设置（样式 / 语气 / 开局卡 / 停手空档 / 定时 + 试看）
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle(isOn: $store.reminderEnabled) {
                        Text("智能提醒引擎")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    Spacer()

                    Button("试看") {
                        onPreviewReminder(false)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())

                    Button("开局卡") {
                        onPreviewReminder(true)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.orange)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.14), in: Capsule())
                }

                if store.reminderEnabled {
                    // 视觉样式选择
                    HStack(spacing: 6) {
                        Text("样式")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $store.reminderStyle) {
                            ForEach(ReminderVisualStyle.allCases) { s in
                                Text(s.displayName).tag(s)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                    }

                    // 语气人格选择
                    HStack(spacing: 6) {
                        Text("语气")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $store.reminderPersona) {
                            ForEach(ReminderPersona.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                    }

                    // 开局唤醒卡 + 停手空档防打扰
                    HStack(spacing: 12) {
                        Toggle("每日开局卡", isOn: $store.wakeUpReminderEnabled)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11))
                        Toggle("打字时暂缓", isOn: $store.smartIdleWaitEnabled)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11))
                    }

                    HStack(spacing: 8) {
                        Text("定时提醒")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Stepper(value: $store.reminderHour, in: 0...23) {
                            Text(String(format: "%02d 时", store.reminderHour))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        }
                        .controlSize(.small)
                        Stepper(value: $store.reminderMinute, in: 0...55, step: 5) {
                            Text(String(format: "%02d 分", store.reminderMinute))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        }
                        .controlSize(.small)
                    }
                }
            }

            Divider().opacity(0.25)

            // 3. 开机自启 & 备份
            HStack {
                Toggle(isOn: Binding(
                    get: { launchManager.isEnabled },
                    set: { _ in launchManager.toggle() }
                )) {
                    Text("开机自动启动")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Spacer()

                Button("导出备份") {
                    store.exportBackupJSON()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())

                Button("导入") {
                    store.importBackupJSON()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())
            }

            // 4. 全局快捷键速查
            HStack {
                Text("全局快捷键：⌥⇧= 当前目标 · ⌥⇧1/2/3 前三个目标")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - 分组与目标行

    @ViewBuilder
    private func groupSection(_ group: GoalGroup) -> some View {
        let children = store.childGoals(of: group.id)
        let isActiveGroup = group.id == store.activeGroup?.id

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Button {
                    store.selectGroup(group.id)
                    store.displayMode = .focusGroup
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: group.icon)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(group.theme.primaryColor)
                        Text(group.title)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Text(store.groupPercentageText(for: group.id))
                            .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(group.theme.primaryColor)
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                let isDetached = store.isGroupDetached(group.id)
                Button {
                    store.toggleDetachedGroupWindow(group.id)
                } label: {
                    Image(systemName: isDetached ? "macwindow" : "macwindow.badge.plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isDetached ? group.theme.primaryColor : .secondary)
                        .frame(width: 22, height: 20)
                        .background(
                            (isDetached ? group.theme.primaryColor.opacity(0.16) : Color.primary.opacity(0.06)),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .help(isDetached ? "关闭「\(group.title)」独立桌面组件" : "为「\(group.title)」弹出独立桌面小组件/小胶囊")

                Button {
                    newGoalDefaultParentID = group.id
                    isCreatingGoal = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("在「\(group.title)」下添加子目标")

                Button {
                    editingGroup = group
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("编辑大目标")

                Button {
                    store.deleteGroup(group.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("删除大目标（子目标会保留为独立目标）")
            }

            LiquidProgressBar(
                progress: store.groupProgress(for: group.id),
                theme: group.theme,
                height: 6,
                shimmerTrigger: nil
            )

            if children.isEmpty {
                Text("点击右侧 + 添加子目标")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 3)
            } else {
                VStack(spacing: 5) {
                    ForEach(children) { item in
                        goalRow(item)
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(isActiveGroup ? group.theme.primaryColor.opacity(0.08) : Color.primary.opacity(0.035))
        )
    }

    @ViewBuilder
    private func goalRow(_ item: GoalItem) -> some View {
        let isActive = item.id == store.activeGoal?.id
        HStack(spacing: 7) {
            Button {
                store.selectGoal(item.id)
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(item.theme.primaryColor)
                        .frame(width: 7, height: 7)
                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 4) {
                            Text(item.title)
                                .font(.system(size: 12, weight: isActive ? .semibold : .regular, design: .rounded))
                                .lineLimit(1)
                            if item.inputMode == .accumulate {
                                Text("累计")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                            }
                            if item.dailyTarget > 0 {
                                Text(item.isDailyTargetMet ? "✓" : "🎯\(item.todayCount)/\(item.dailyTarget)")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(item.isDailyTargetMet ? .green : .secondary)
                            }
                        }
                        Text(
                            item.isUnlimited
                                ? "已累计 \(item.currentCount) \(item.unit) · Lv.\(item.currentLevel)"
                                : "\(item.currentCount)/\(item.targetCount) \(item.unit) (\(item.percentageText))" + (item.estimatedCompletionText.map { " · \($0)" } ?? "")
                        )
                        .font(.system(size: 10.2, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                store.togglePin(goalID: item.id)
            } label: {
                Image(systemName: item.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 10))
                    .foregroundStyle(item.isPinned ? item.theme.primaryColor : .secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help(item.isPinned ? "取消置顶" : "置顶目标")

            Button {
                editingGoal = item
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("编辑目标")

            Button {
                store.deleteGoal(item.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("删除目标")

            if item.inputMode == .accumulate {
                LiquidAccumulateControl(theme: item.theme, defaultStep: item.stepSize) { delta in
                    store.increment(goalID: item.id, by: delta, showToast: false)
                }
            } else {
                Button {
                    store.increment(goalID: item.id, by: item.stepSize, showToast: false)
                } label: {
                    Text("+\(item.stepSize)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3.5)
                        .background(item.theme.gradient, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isActive ? Color.primary.opacity(0.08) : Color.primary.opacity(0.03))
        )
    }

    private var controlsSection: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                toggleChip(
                    title: "桌面组件",
                    icon: "macwindow",
                    isOn: store.showDesktopWidget
                ) {
                    store.showDesktopWidget.toggle()
                }

                toggleChip(
                    title: "独立待办",
                    icon: "checklist",
                    isOn: store.detachTodoWindow
                ) {
                    store.detachTodoWindow.toggle()
                }

                toggleChip(
                    title: "足迹",
                    icon: "square.grid.3x3.fill",
                    isOn: showHeatmap
                ) {
                    showHeatmap.toggle()
                }

                toggleChip(
                    title: "设置",
                    icon: "gearshape.fill",
                    isOn: showSettings
                ) {
                    showSettings.toggle()
                }
            }

            HStack {
                Button {
                    store.soundEnabled.toggle()
                } label: {
                    Label(store.soundEnabled ? store.soundPack.displayName : "静音", systemImage: store.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Text("·").foregroundStyle(.tertiary)

                Button {
                    store.hapticsEnabled.toggle()
                } label: {
                    Label(store.hapticsEnabled ? "震动开" : "震动关", systemImage: "hand.tap.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Text("⌥⇧= / 1~3")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)

                Button("退出") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 6)
            }
        }
    }

    @ViewBuilder
    private func actionPillButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        if #available(macOS 26.0, *) {
            Button(action: action) {
                Label(title, systemImage: icon)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .buttonStyle(.glass)
            .controlSize(.small)
        } else {
            Button(action: action) {
                Label(title, systemImage: icon)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func toggleChip(title: String, icon: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        if #available(macOS 26.0, *) {
            Button(action: action) {
                HStack(spacing: 3.5) {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5.5)
                .foregroundStyle(isOn ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .glassEffect(
                isOn ? .regular.tint(Color.accentColor.opacity(0.22)).interactive() : .regular.interactive(),
                in: .capsule
            )
        } else {
            Button(action: action) {
                HStack(spacing: 3.5) {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5.5)
                .background(
                    Capsule()
                        .fill(isOn ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                )
                .foregroundStyle(isOn ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
        }
    }
}
