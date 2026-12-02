import SwiftUI

/// 新建 / 编辑上位大目标（极简高颜值卡片式表单）
struct GroupEditorSheet: View {
    let existingGroup: GoalGroup?
    let onSave: (_ title: String, _ icon: String, _ theme: GoalTheme) -> Void
    let onCancel: () -> Void

    @State private var title: String
    @State private var icon: String
    @State private var theme: GoalTheme
    @State private var showIconPicker = false

    private let iconOptions = [
        "character.book.closed.fill", "graduationcap.fill", "folder.fill",
        "figure.run", "laptopcomputer", "book.closed.fill",
        "paintbrush.fill", "music.note", "flame.fill", "star.fill"
    ]

    init(
        existingGroup: GoalGroup? = nil,
        onSave: @escaping (_ title: String, _ icon: String, _ theme: GoalTheme) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.existingGroup = existingGroup
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: existingGroup?.title ?? "")
        _icon = State(initialValue: existingGroup?.icon ?? "graduationcap.fill")
        _theme = State(initialValue: existingGroup?.theme ?? .glacier)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(existingGroup == nil ? "新建大目标" : "编辑大目标")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Spacer()
                Button { onCancel() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // 图标 + 名称一体化输入条
            HStack(spacing: 10) {
                Button {
                    showIconPicker.toggle()
                } label: {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(theme.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: theme.primaryColor.opacity(0.35), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showIconPicker, arrowEdge: .bottom) {
                    IconPickerGrid(selected: $icon, theme: theme, options: iconOptions) {
                        showIconPicker = false
                    }
                }
                .help("点击更换图标")

                TextField("大目标名称（如：雅思、健身）", text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            // 主题色条
            HStack(spacing: 10) {
                Text("配色")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                ForEach(GoalTheme.allCases) { option in
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                            theme = option
                        }
                    } label: {
                        Circle()
                            .fill(option.gradient)
                            .frame(width: 24, height: 24)
                            .overlay(
                                Circle().strokeBorder(Color.white, lineWidth: theme == option ? 2.5 : 0)
                            )
                            .scaleEffect(theme == option ? 1.12 : 1.0)
                            .shadow(color: option.primaryColor.opacity(theme == option ? 0.55 : 0.12), radius: 5)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            HStack(spacing: 8) {
                Spacer()
                Button("取消", action: onCancel)
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)

                Button {
                    onSave(title, icon, theme)
                } label: {
                    Text("完成")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(theme.gradient, in: Capsule())
                        .shadow(color: theme.primaryColor.opacity(0.4), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1.0)
            }
        }
        .padding(18)
        .frame(width: 332)
    }
}

/// 极简高颜值目标编辑器：实时预览 + 核心 3 步 + 高级设置折叠（零滚动条）
struct GoalEditorSheet: View {
    let existingGoal: GoalItem?
    let groups: [GoalGroup]
    let defaultParentGroupID: UUID?
    let onSave: (
        _ parentGroupID: UUID?,
        _ title: String,
        _ unit: String,
        _ icon: String,
        _ currentCount: Int,
        _ targetCount: Int,
        _ stageSize: Int,
        _ stepSize: Int,
        _ dailyTarget: Int,
        _ inputMode: GoalInputMode,
        _ isUnlimited: Bool,
        _ theme: GoalTheme
    ) -> Void
    let onCancel: () -> Void

    @State private var parentGroupID: UUID?
    @State private var title: String
    @State private var unit: String
    @State private var icon: String
    @State private var currentCountText: String
    @State private var targetCountText: String
    @State private var stageSizeText: String
    @State private var stepSizeText: String
    @State private var dailyTargetText: String
    @State private var inputMode: GoalInputMode
    @State private var isUnlimited: Bool
    @State private var theme: GoalTheme

    @State private var showIconPicker = false
    @State private var showAdvanced = false

    private let iconOptions = [
        "arrow.left.arrow.right", "textformat.abc", "pencil.line",
        "character.book.closed.fill", "sparkles", "flame.fill",
        "figure.run", "book.fill", "chevron.left.forwardslash.chevron.right", "star.fill"
    ]

    init(
        existingGoal: GoalItem? = nil,
        groups: [GoalGroup],
        defaultParentGroupID: UUID? = nil,
        recommendedTheme: GoalTheme = .glacier,
        onSave: @escaping (
            _ parentGroupID: UUID?,
            _ title: String,
            _ unit: String,
            _ icon: String,
            _ currentCount: Int,
            _ targetCount: Int,
            _ stageSize: Int,
            _ stepSize: Int,
            _ dailyTarget: Int,
            _ inputMode: GoalInputMode,
            _ isUnlimited: Bool,
            _ theme: GoalTheme
        ) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.existingGoal = existingGoal
        self.groups = groups
        self.defaultParentGroupID = defaultParentGroupID
        self.onSave = onSave
        self.onCancel = onCancel
        _parentGroupID = State(initialValue: existingGoal != nil ? existingGoal?.parentGroupID : defaultParentGroupID)
        _title = State(initialValue: existingGoal?.title ?? "")
        _unit = State(initialValue: existingGoal?.unit ?? "次")
        _icon = State(initialValue: existingGoal?.icon ?? "sparkles")
        _currentCountText = State(initialValue: "\(existingGoal?.currentCount ?? 0)")
        _targetCountText = State(initialValue: "\(existingGoal?.targetCount ?? 400)")
        _stageSizeText = State(initialValue: "\(existingGoal?.stageSize ?? 10)")
        _stepSizeText = State(initialValue: "\(existingGoal?.stepSize ?? 1)")
        _dailyTargetText = State(initialValue: "\(existingGoal?.dailyTarget ?? 0)")
        _inputMode = State(initialValue: existingGoal?.inputMode ?? .quickStep)
        _isUnlimited = State(initialValue: existingGoal?.isUnlimited ?? false)
        _theme = State(initialValue: existingGoal?.theme ?? recommendedTheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 顶部标题栏
            HStack {
                Text(existingGoal == nil ? "新建目标" : "编辑目标")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Spacer()
                Button { onCancel() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // 1. 实时效果预览条（所见即所得）
            livePreviewCard

            // 2. 核心信息组（图标 + 名称 + 归属）
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        showIconPicker.toggle()
                    } label: {
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(theme.gradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .shadow(color: theme.primaryColor.opacity(0.35), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showIconPicker, arrowEdge: .bottom) {
                        IconPickerGrid(selected: $icon, theme: theme, options: iconOptions) {
                            showIconPicker = false
                        }
                    }
                    .help("点击更换图标")

                    TextField("目标名称（如：回译、单词、写作）", text: $title)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                // 归属 + 目标数量 + 单位（一行利落排布）
                HStack(spacing: 8) {
                    Menu {
                        Button("独立目标") { parentGroupID = nil }
                        if !groups.isEmpty {
                            Divider()
                            ForEach(groups) { g in
                                Button(g.title) { parentGroupID = g.id }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.primaryColor)
                            Text(selectedGroupName)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    if !isUnlimited {
                        HStack(spacing: 4) {
                            Text("目标")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            TextField("400", text: $targetCountText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .multilineTextAlignment(.center)
                                .frame(minWidth: 44)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        Text("∞ 无限累计")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(theme.primaryColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(theme.primaryColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    TextField("次", text: $unit)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .multilineTextAlignment(.center)
                        .frame(width: 44)
                        .padding(.vertical, 7)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            // 3. 主题色球（极简一行）
            HStack(spacing: 10) {
                Text("配色")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                ForEach(GoalTheme.allCases) { option in
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                            theme = option
                        }
                    } label: {
                        Circle()
                            .fill(option.gradient)
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle().strokeBorder(Color.white, lineWidth: theme == option ? 2.4 : 0)
                            )
                            .scaleEffect(theme == option ? 1.14 : 1.0)
                            .shadow(color: option.primaryColor.opacity(theme == option ? 0.55 : 0.12), radius: 5)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            // 4. 高级选项（默认折叠，摘要一目了然，展开也极干净）
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        showAdvanced.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.primaryColor)
                        Text("更多设定")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                        Text(advancedSummary)
                            .font(.system(size: 10.5, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showAdvanced ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showAdvanced {
                    VStack(spacing: 10) {
                        // 快捷步长 vs 自由累计 + 无限开关
                        HStack(spacing: 8) {
                            Picker("", selection: $inputMode) {
                                ForEach(GoalInputMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)

                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                    isUnlimited.toggle()
                                }
                            } label: {
                                Text("无限累计")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(isUnlimited ? .white : .secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule().fill(isUnlimited ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)))
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        // 2x2 整齐参数网格
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            compactNumberField(
                                label: inputMode == .quickStep ? "每次步长" : "默认增量",
                                text: $stepSizeText
                            )
                            compactNumberField(label: "今日小目标", text: $dailyTargetText)
                            compactNumberField(label: "每级阶段", text: $stageSizeText)
                            if existingGoal != nil {
                                compactNumberField(label: "当前进度", text: $currentCountText)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            // 5. 底部操作按钮
            HStack(spacing: 8) {
                Spacer()
                Button("取消", action: onCancel)
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)

                Button {
                    saveAndClose()
                } label: {
                    Text(existingGoal == nil ? "创建目标" : "保存修改")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(theme.gradient, in: Capsule())
                        .shadow(color: theme.primaryColor.opacity(0.42), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1.0)
            }
            .padding(.top, 2)
        }
        .padding(18)
        .frame(width: 348)
    }

    private var selectedGroupName: String {
        if let gid = parentGroupID, let found = groups.first(where: { $0.id == gid }) {
            return found.title
        }
        return "独立目标"
    }

    private var advancedSummary: String {
        let step = max(1, Int(stepSizeText) ?? 1)
        let daily = max(0, Int(dailyTargetText) ?? 0)
        let modePart = inputMode == .quickStep ? "+\(step)" : "自由累计"
        let dailyPart = daily > 0 ? " · 今日\(daily)" : ""
        return "(\(modePart)\(dailyPart))"
    }

    private var livePreviewCard: some View {
        let previewTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "目标预览" : title
        let previewTarget = max(1, Int(targetCountText) ?? 400)
        let previewCurrent = max(0, Int(currentCountText) ?? 0)
        let previewStep = max(1, Int(stepSizeText) ?? 1)
        let previewUnit = unit.isEmpty ? "次" : unit

        return HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.primaryColor)
                .frame(width: 28, height: 28)
                .background(theme.primaryColor.opacity(0.16), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(previewTitle)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(isUnlimited ? "已累计 \(previewCurrent) \(previewUnit)" : "\(previewCurrent) / \(previewTarget) \(previewUnit)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(inputMode == .accumulate ? "+ 累计" : "+\(previewStep)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5.5)
                .background(theme.gradient, in: Capsule())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(theme.primaryColor.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(theme.primaryColor.opacity(0.22), lineWidth: 0.8)
                )
        )
    }

    @ViewBuilder
    private func compactNumberField(label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            TextField("0", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(width: 48)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func saveAndClose() {
        let target = max(1, Int(targetCountText) ?? 400)
        let stage = max(1, Int(stageSizeText) ?? 10)
        let step = max(1, Int(stepSizeText) ?? 1)
        let daily = max(0, Int(dailyTargetText) ?? 0)
        let rawCurrent = max(0, Int(currentCountText) ?? 0)
        let current = isUnlimited ? rawCurrent : min(target, rawCurrent)
        onSave(parentGroupID, title, unit, icon, current, target, stage, step, daily, inputMode, isUnlimited, theme)
    }
}

private struct IconPickerGrid: View {
    @Binding var selected: String
    let theme: GoalTheme
    let options: [String]
    let onPicked: () -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 6), count: 5), spacing: 6) {
            ForEach(options, id: \.self) { symbol in
                Button {
                    selected = symbol
                    onPicked()
                } label: {
                    Image(systemName: symbol)
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selected == symbol ? theme.primaryColor.opacity(0.24) : Color.primary.opacity(0.06))
                        )
                        .foregroundStyle(selected == symbol ? theme.primaryColor : .primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
    }
}
