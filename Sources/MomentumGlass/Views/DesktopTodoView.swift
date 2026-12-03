import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 桌面组件「待办」Tab 与「今日待办独立窗」共用视图（待办专属分类 + 可折叠速记框 + 单任务独立成窗 + 子任务智能提醒）
struct DesktopTodoView: View {
    @ObservedObject var store: GoalStore
    @Binding var selectedFilter: TodoCategoryFilter
    var isDetachedWindow: Bool = false
    var pinnedCategoryID: UUID? = nil
    @Environment(\.colorScheme) private var colorScheme

    @State private var localShowQuickAdd = false
    @State private var newTodoText = ""
    @FocusState private var isNewTodoFocused: Bool

    @State private var isAddingCategory = false
    @State private var newCategoryName = ""
    @FocusState private var isCategoryFocused: Bool

    @State private var showCompleted = false
    @State private var shimmerID: UUID?
    @State private var draggingTodoID: UUID?

    private var effectiveFilter: TodoCategoryFilter {
        if let cid = pinnedCategoryID {
            return .category(cid)
        }
        return selectedFilter
    }

    private var isQuickAddVisible: Bool {
        isDetachedWindow ? localShowQuickAdd : store.showTodoQuickAdd
    }

    private func setQuickAddVisible(_ visible: Bool) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
            if isDetachedWindow {
                localShowQuickAdd = visible
            } else {
                store.showTodoQuickAdd = visible
            }
        }
        if visible {
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                isNewTodoFocused = true
            }
        } else {
            isNewTodoFocused = false
        }
    }

    private var activeFilterCategory: TodoCategory? {
        if case .category(let cid) = effectiveFilter {
            return store.todoCategory(for: cid)
        }
        return nil
    }

    private var summary: (done: Int, total: Int, progress: Double, remaining: Int) {
        store.todoProgressSummary(matching: effectiveFilter)
    }

    private var filteredActiveTodos: [TodoItem] {
        store.activeTodos(matching: effectiveFilter)
    }

    private var filteredCompletedTodos: [TodoItem] {
        store.completedTodos(matching: effectiveFilter)
    }

    private var activeTheme: GoalTheme {
        activeFilterCategory?.theme ?? .glacier
    }

    var body: some View {
        let accent = activeTheme.readableAccent(for: colorScheme)

        VStack(alignment: .leading, spacing: 9) {
            // 1. 顶部「今日清空进度条」+ 展开速记框 (+) + 弹出独立窗口
            HStack(spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: summary.total > 0 && summary.remaining == 0 ? "checkmark.seal.fill" : "checklist")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(summary.total > 0 && summary.remaining == 0 ? Color.green : accent)
                    Text(activeFilterCategory.map { "\($0.name) · 待办" } ?? (selectedFilter == .uncategorized ? "未分类" : "今日待办"))
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    if summary.total > 0 {
                        Text("\(summary.done)/\(summary.total)")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(summary.remaining == 0 ? .white : accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill(
                                    summary.remaining == 0
                                        ? AnyShapeStyle(GoalTheme.emerald.gradient)
                                        : AnyShapeStyle(activeTheme.primaryColor.opacity(0.15))
                                )
                            )
                    }
                }
                .layoutPriority(1)

                LiquidProgressBar(
                    progress: summary.progress,
                    theme: summary.remaining == 0 && summary.total > 0 ? .emerald : activeTheme,
                    height: 7.5,
                    shimmerTrigger: shimmerID
                )

                if summary.remaining == 1 && summary.total >= 2 {
                    Text("差1项")
                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(colorScheme == .dark ? .orange : Color(red: 0.78, green: 0.38, blue: 0.02))
                        .layoutPriority(1)
                } else {
                    Text("\(Int(round(summary.progress * 100)))%")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(summary.remaining == 0 && summary.total > 0 ? GoalTheme.emerald.readableAccent(for: colorScheme) : accent)
                        .layoutPriority(1)
                }

                // 若正在查看具体分类且有其他分类/未分类的进行中任务，提供一键「归入已有任务」小菜单
                if let cat = activeFilterCategory {
                    let pullable = store.activeTodos.filter { $0.categoryID != cat.id }
                    if !pullable.isEmpty {
                        Menu {
                            ForEach(pullable) { item in
                                Button {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                                        store.setTodoCategory(todoID: item.id, categoryID: cat.id)
                                    }
                                } label: {
                                    Label("归入「\(item.title)」", systemImage: "tray.and.arrow.down")
                                }
                            }
                        } label: {
                            Image(systemName: "tray.and.arrow.down")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(accent)
                                .frame(width: 22, height: 22)
                                .background(activeTheme.primaryColor.opacity(0.14), in: Circle())
                                .contentShape(Circle())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("将已有任务归入「\(cat.name)」")
                    }
                }

                // 折叠/展开添加任务框按钮
                Button {
                    setQuickAddVisible(!isQuickAddVisible)
                } label: {
                    Image(systemName: isQuickAddVisible ? "xmark" : "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isQuickAddVisible ? .white : accent)
                        .frame(width: 22, height: 22)
                        .background(
                            isQuickAddVisible
                                ? AnyShapeStyle(activeTheme.gradient)
                                : AnyShapeStyle(activeTheme.primaryColor.opacity(0.15)),
                            in: Circle()
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(isQuickAddVisible ? "收起添加待办框" : "添加待办任务")

                if !isDetachedWindow {
                    Button {
                        store.detachTodoWindow.toggle()
                    } label: {
                        Image(systemName: store.detachTodoWindow ? "macwindow.on.rectangle" : "macwindow.badge.plus")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(store.detachTodoWindow ? accent : .secondary)
                            .frame(width: 22, height: 22)
                            .background(
                                (store.detachTodoWindow ? activeTheme.primaryColor.opacity(0.16) : Color.primary.opacity(0.07)),
                                in: Circle()
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(store.detachTodoWindow ? "关闭独立待办总窗口" : "独立弹出「今日待办」桌面窗口")
                }
            }
            .padding(.horizontal, 4)

            // 1.5 待办专属分类条（固定单分类窗口时自动隐藏，保持纯粹）
            if pinnedCategoryID == nil {
                categoryFilterStrip
            }

            // 2. 可隐藏的液态玻璃胶囊速记栏（默认收起，支持自然语言智能日期实时高亮预览！）
            if isQuickAddVisible {
                let parsedPreview = SmartDateParser.parse(newTodoText)
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 19, height: 19)
                        .background(activeTheme.gradient, in: Circle())
                        .help("支持智能日期（如：明天下午3点 交报告 / 周五开会 / 30分钟后）")

                    TextField(quickAddPlaceholder, text: $newTodoText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .focused($isNewTodoFocused)
                        .onSubmit {
                            submitNewTodo()
                        }
                        .onTapGesture {
                            NSApp.activate(ignoringOtherApps: true)
                            isNewTodoFocused = true
                        }

                    if let parsed = parsedPreview {
                        HStack(spacing: 3) {
                            Image(systemName: "calendar.badge.clock")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(SmartDateParser.formatSmartTag(for: parsed.date, compact: true))
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(colorScheme == .dark ? Color.orange : Color(red: 0.78, green: 0.36, blue: 0.02))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(Color.orange.opacity(0.16), in: Capsule())
                        .transition(.scale.combined(with: .opacity))
                    }

                    if !newTodoText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            submitNewTodo()
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(activeTheme.gradient, in: Circle())
                                .shadow(color: activeTheme.primaryColor.opacity(0.35), radius: 4, y: 1)
                        }
                        .buttonStyle(.plain)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            colorScheme == .dark
                                ? Color.white.opacity(0.11)
                                : Color.white.opacity(0.56)
                        )
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(activeTheme.primaryColor.opacity(0.45), lineWidth: 0.9)
                )
                .shadow(color: activeTheme.primaryColor.opacity(0.14), radius: 6, y: 1)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // 3. 待办清单滚动区（100% 无黑滚动条）
            NoBarScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if filteredActiveTodos.isEmpty && filteredCompletedTodos.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(activeTheme.primaryColor.opacity(0.75))
                            Text(activeFilterCategory.map { "「\($0.name)」暂无待办" } ?? "今日待办清单为空")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary.opacity(0.78))

                            if !isQuickAddVisible {
                                Button {
                                    setQuickAddVisible(true)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "plus")
                                            .font(.system(size: 10, weight: .bold))
                                        Text("记一件待办")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                    }
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5.5)
                                    .background(activeTheme.primaryColor.opacity(0.14), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        if filteredActiveTodos.isEmpty && !filteredCompletedTodos.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "party.popper.fill")
                                    .foregroundStyle(.orange)
                                Text(activeFilterCategory.map { "「\($0.name)」待办已全部清零！🎉" } ?? "今日待办已全部清零！太爽了 🎉")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(.primary.opacity(0.85))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(GoalTheme.emerald.primaryColor.opacity(0.10))
                            )
                        }

                        ForEach(filteredActiveTodos) { todo in
                            TodoRowCard(
                                todo: todo,
                                showCategoryBadge: selectedFilter == .all,
                                isFinalRemainingUnit: summary.remaining == 1 && !todo.hasSubtasks,
                                store: store
                            )
                            .opacity(draggingTodoID == todo.id ? 0.55 : 1.0)
                            .onDrag {
                                draggingTodoID = todo.id
                                return NSItemProvider(object: todo.id.uuidString as NSString)
                            }
                            .onDrop(
                                of: [UTType.plainText],
                                delegate: TodoReorderDropDelegate(
                                    targetID: todo.id,
                                    draggingID: $draggingTodoID,
                                    onMove: { fromID, toID in
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                            store.moveTodo(fromID: fromID, toID: toID)
                                        }
                                    }
                                )
                            )
                            .onHover { _ in
                                if NSEvent.pressedMouseButtons == 0 && draggingTodoID != nil {
                                    draggingTodoID = nil
                                }
                            }
                        }

                        // 已完成折叠区
                        if !filteredCompletedTodos.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Button {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                            showCompleted.toggle()
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: showCompleted ? "chevron.down" : "chevron.right")
                                                .font(.system(size: 9, weight: .bold))
                                            Text("已完成 (\(filteredCompletedTodos.count))")
                                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        }
                                        .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    Button {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                            store.clearCompletedTodos()
                                        }
                                    } label: {
                                        Text("清理已完成")
                                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(Color.primary.opacity(0.06), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.top, 4)
                                .padding(.horizontal, 2)

                                if showCompleted {
                                    ForEach(filteredCompletedTodos) { todo in
                                        CompletedTodoRow(todo: todo, store: store)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 6)
            }
        }
        .onChange(of: store.lastCelebration) { _, event in
            guard let event else { return }
            shimmerID = event.id
        }
        .onChange(of: store.showTodoQuickAdd) { _, visible in
            if !isDetachedWindow && visible {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    isNewTodoFocused = true
                }
            }
        }
    }

    private var quickAddPlaceholder: String {
        if let cat = activeFilterCategory {
            return "记一件「\(cat.name)」待办…"
        }
        return "记一件今日待办…"
    }

    // MARK: - 待办专属分类胶囊条（完全不混入长期大目标）

    private var categoryFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                filterChip(
                    title: "全部",
                    theme: .glacier,
                    count: store.activeTodos(matching: .all).count,
                    isSelected: selectedFilter == .all
                ) {
                    selectedFilter = .all
                }

                ForEach(store.todoCategories) { cat in
                    let filter: TodoCategoryFilter = .category(cat.id)
                    filterChip(
                        title: cat.name,
                        theme: cat.theme,
                        count: store.activeTodos(matching: filter).count,
                        isSelected: selectedFilter == filter
                    ) {
                        selectedFilter = filter
                    }
                    .contextMenu {
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                                selectedFilter = filter
                            }
                            setQuickAddVisible(true)
                        } label: {
                            Label("在「\(cat.name)」中新建任务", systemImage: "plus.circle")
                        }

                        let pullable = store.activeTodos.filter { $0.categoryID != cat.id }
                        if !pullable.isEmpty {
                            Menu("归入已有任务") {
                                ForEach(pullable) { item in
                                    Button(item.title) {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                                            store.setTodoCategory(todoID: item.id, categoryID: cat.id)
                                        }
                                    }
                                }
                            }
                        }

                        Divider()

                        let isCatDetached = store.isTodoCategoryWindowDetached(cat.id)
                        Button {
                            store.toggleDetachedTodoCategoryWindow(cat.id)
                        } label: {
                            Label(
                                isCatDetached ? "关闭「\(cat.name)」独立窗口" : "独立弹出「\(cat.name)」小窗口",
                                systemImage: isCatDetached ? "macwindow.on.rectangle" : "macwindow.badge.plus"
                            )
                        }
                        Divider()
                        Button("删除分类「\(cat.name)」", role: .destructive) {
                            if selectedFilter == filter {
                                selectedFilter = .all
                            }
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                                store.deleteTodoCategory(id: cat.id)
                            }
                        }
                    }
                }

                if !store.todoCategories.isEmpty && store.activeTodos(matching: .uncategorized).count > 0 {
                    filterChip(
                        title: "未分类",
                        theme: .aurora,
                        count: store.activeTodos(matching: .uncategorized).count,
                        isSelected: selectedFilter == .uncategorized
                    ) {
                        selectedFilter = .uncategorized
                    }
                }

                // 快捷内联新建分类
                if isAddingCategory {
                    HStack(spacing: 4) {
                        TextField("分类名…", text: $newCategoryName)
                            .textFieldStyle(.plain)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .frame(width: 58)
                            .focused($isCategoryFocused)
                            .onSubmit {
                                submitNewCategory()
                            }

                        Button {
                            submitNewCategory()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: 14, height: 14)
                                .background(GoalTheme.glacier.gradient, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.60))
                    )
                    .overlay(
                        Capsule().strokeBorder(GoalTheme.glacier.primaryColor.opacity(0.45), lineWidth: 0.75)
                    )
                } else {
                    Button {
                        NSApp.activate(ignoringOtherApps: true)
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                            isAddingCategory = true
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            isCategoryFocused = true
                        }
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: "plus")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("分类")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3.5)
                        .background(Color.primary.opacity(0.045), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 0.6, dash: [2.5, 2]))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("新建待办专属分类（如：科研 / 工作 / 生活）")
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func filterChip(
        title: String,
        theme: GoalTheme,
        count: Int,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let accent = theme.readableAccent(for: colorScheme)
        return Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                action()
            }
        } label: {
            HStack(spacing: 3.5) {
                if isSelected || title != "全部" {
                    Circle()
                        .fill(theme.primaryColor)
                        .frame(width: 5, height: 5)
                }
                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .bold : .medium, design: .rounded))
                    .lineLimit(1)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .opacity(0.80)
                }
            }
            .foregroundStyle(isSelected ? accent : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                Capsule().fill(
                    isSelected
                        ? theme.primaryColor.opacity(colorScheme == .dark ? 0.24 : 0.16)
                        : Color.primary.opacity(0.05)
                )
            )
            .overlay(
                Capsule().strokeBorder(
                    isSelected ? theme.primaryColor.opacity(0.45) : .clear,
                    lineWidth: 0.7
                )
            )
        }
        .buttonStyle(.plain)
    }

    private func submitNewCategory() {
        let trimmed = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, let created = store.addTodoCategory(name: trimmed) {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                selectedFilter = .category(created.id)
            }
        }
        newCategoryName = ""
        withAnimation(.easeOut(duration: 0.16)) {
            isAddingCategory = false
        }
    }

    private func submitNewTodo() {
        let text = newTodoText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            setQuickAddVisible(false)
            return
        }
        let categoryID: UUID? = {
            if case .category(let cid) = effectiveFilter { return cid }
            return nil
        }()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            _ = store.addTodo(rawInput: text, theme: activeFilterCategory?.theme, categoryID: categoryID)
        }
        newTodoText = ""
    }
}

// MARK: - 单条待办专属独立桌面小组件视图（添加子任务框默认隐藏，点 + 丝滑展开）

struct SingleTodoWindowView: View {
    let todo: TodoItem
    @ObservedObject var store: GoalStore

    @Environment(\.colorScheme) private var colorScheme
    @State private var isEditingTitle = false
    @State private var titleDraft = ""
    @FocusState private var isTitleFocused: Bool

    @State private var showAddSubtask = false
    @State private var isScheduleOpen = false
    @State private var newSubtaskText = ""
    @FocusState private var isSubtaskFocused: Bool
    @State private var shimmerID: UUID?
    @State private var draggingSubtaskID: UUID?

    var body: some View {
        let accent = todo.theme.readableAccent(for: colorScheme)

        VStack(alignment: .leading, spacing: 8) {
            // 顶部任务标题（点文字直接编辑）+ 勾选完成 + 展开加子任务(+) + 智能提醒
            HStack(spacing: 7) {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                        store.toggleTodo(id: todo.id)
                    }
                } label: {
                    ZStack {
                        Color.white.opacity(0.001)
                            .frame(width: 24, height: 24)
                        if todo.isCompleted {
                            Circle()
                                .fill(todo.theme.gradient)
                                .frame(width: 19, height: 19)
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .heavy))
                                .foregroundStyle(.white)
                        } else {
                            Circle()
                                .strokeBorder(todo.theme.primaryColor.opacity(0.85), lineWidth: 1.9)
                                .frame(width: 19, height: 19)
                                .background(Circle().fill(todo.theme.primaryColor.opacity(0.08)))
                        }
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(todo.isCompleted ? "还原为未完成" : "勾选完成整项任务")

                HStack(spacing: 5) {
                    if isEditingTitle {
                        TextField("任务名称", text: $titleDraft)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                            .focused($isTitleFocused)
                            .onSubmit { commitTitleEdit() }
                            .onChange(of: isTitleFocused) { _, focused in
                                if !focused && isEditingTitle { commitTitleEdit() }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                            )
                    } else {
                        Text(todo.title)
                            .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                            .strikethrough(todo.isCompleted, color: .secondary)
                            .foregroundStyle(todo.isCompleted ? .secondary : .primary)
                            .lineLimit(1)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                beginTitleEdit()
                            }
                            .help("点击直接编辑标题")
                    }

                    if !isEditingTitle && todo.hasSubtasks {
                        Text("\(todo.completedSubtaskCount)/\(todo.totalSubtaskLeafCount)")
                            .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(todo.isOneSubtaskAway ? Color.orange : accent)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(
                                (todo.isOneSubtaskAway ? Color.orange.opacity(0.16) : todo.theme.primaryColor.opacity(0.15)),
                                in: Capsule()
                            )
                    }

                    if !isEditingTitle, let cat = store.todoCategory(for: todo.categoryID) {
                        Text(cat.name)
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(cat.theme.readableAccent(for: colorScheme))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(cat.theme.primaryColor.opacity(0.15), in: Capsule())
                    }
                }

                Spacer(minLength: 4)

                // 折叠/展开添加子任务框
                Button {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                        showAddSubtask.toggle()
                    }
                    if showAddSubtask {
                        NSApp.activate(ignoringOtherApps: true)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            isSubtaskFocused = true
                        }
                    }
                } label: {
                    Image(systemName: showAddSubtask ? "xmark" : "plus")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(showAddSubtask ? .white : accent)
                        .frame(width: 21, height: 21)
                        .background(
                            showAddSubtask
                                ? AnyShapeStyle(todo.theme.gradient)
                                : AnyShapeStyle(todo.theme.primaryColor.opacity(0.15)),
                            in: Circle()
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(showAddSubtask ? "收起添加子任务框" : "添加子任务")

                TodoReminderMenuButton(
                    isPopoverPresented: $isScheduleOpen,
                    hasActive: todo.hasActiveReminder,
                    currentDate: todo.remindAt,
                    accent: accent,
                    onScheduleDate: { date in
                        store.scheduleTodoReminder(todoID: todo.id, remindAt: date, smartIdle: false)
                    },
                    onSmartIdle: {
                        store.scheduleTodoReminder(todoID: todo.id, remindAt: nil, smartIdle: true)
                    },
                    onStartSprint: {
                        store.startTodoMicroSprint(todo: todo, subtask: todo.nextUnfinishedSubtask, seconds: 120)
                    },
                    onRemindNow: {
                        store.triggerImmediateTodoReminder(todoID: todo.id, subtaskID: todo.nextUnfinishedSubtask?.id)
                    },
                    onClear: {
                        store.scheduleTodoReminder(todoID: todo.id, remindAt: nil, smartIdle: false)
                    }
                )
            }

            // 进度条 / 分段条
            if todo.hasSubtasks {
                StageSegmentBar(
                    stageCount: todo.completedSubtaskCount,
                    stageSize: todo.totalSubtaskLeafCount,
                    stepSize: 1,
                    theme: todo.isCompleted ? .emerald : todo.theme,
                    isAlmostFull: todo.isOneSubtaskAway,
                    isPreviewingFill: false
                )
            } else {
                LiquidProgressBar(
                    progress: todo.isCompleted ? 1.0 : 0.0,
                    theme: todo.isCompleted ? .emerald : todo.theme,
                    height: 6,
                    shimmerTrigger: shimmerID
                )
            }

            // 可隐藏的快捷添加子任务液态玻璃胶囊（默认隐藏，支持自然语言智能日期预览）
            if showAddSubtask {
                let parsedSub = SmartDateParser.parse(newSubtaskText)
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(todo.theme.gradient, in: Circle())

                    TextField("添加子任务（如：明天下午3点 汇报）…", text: $newSubtaskText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .focused($isSubtaskFocused)
                        .onSubmit {
                            submitSubtask()
                        }
                        .onTapGesture {
                            NSApp.activate(ignoringOtherApps: true)
                            isSubtaskFocused = true
                        }

                    if let parsed = parsedSub {
                        Text(SmartDateParser.formatSmartTag(for: parsed.date, compact: true))
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(colorScheme == .dark ? Color.orange : Color(red: 0.78, green: 0.36, blue: 0.02))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                    }

                    if !newSubtaskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            submitSubtask()
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 9.5, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: 19, height: 19)
                                .background(todo.theme.gradient, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.11) : Color.white.opacity(0.56))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(todo.theme.primaryColor.opacity(0.45), lineWidth: 0.85)
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // 子任务列表（无多余空状态提示文字，支持拖拽排序）
            if !todo.subtasks.isEmpty {
                NoBarScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(todo.subtasks) { sub in
                            TodoSubtaskRow(
                                todo: todo,
                                subtask: sub,
                                isFinalSubtask: todo.isOneSubtaskAway && !sub.isCompleted && !sub.hasChildren,
                                draggingSubtaskID: $draggingSubtaskID,
                                store: store
                            )
                        }
                    }
                    .padding(.bottom, 2)
                }
            }
        }
        .onChange(of: store.lastCelebration) { _, event in
            guard let event else { return }
            shimmerID = event.id
        }
    }

    private func beginTitleEdit() {
        NSApp.activate(ignoringOtherApps: true)
        titleDraft = todo.title
        isEditingTitle = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            isTitleFocused = true
        }
    }

    private func commitTitleEdit() {
        store.renameTodo(id: todo.id, title: titleDraft)
        isEditingTitle = false
    }

    private func submitSubtask() {
        let trimmed = newSubtaskText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            withAnimation(.easeOut(duration: 0.18)) {
                showAddSubtask = false
            }
            return
        }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
            _ = store.addSubtask(to: todo.id, title: trimmed)
        }
        newSubtaskText = ""
        isSubtaskFocused = true
    }
}

// MARK: - 单个待办卡片（支持待办专属分类 + 单任务独立弹窗 + 快捷子任务 + 智能提醒）

private struct TodoRowCard: View {
    let todo: TodoItem
    let showCategoryBadge: Bool
    let isFinalRemainingUnit: Bool
    @ObservedObject var store: GoalStore

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    @State private var isScheduleOpen = false
    @State private var isExpanded = true
    @State private var isEditingTitle = false
    @State private var titleDraft = ""
    @FocusState private var isTitleFocused: Bool
    @State private var isAddingSubtask = false
    @State private var newSubtaskText = ""
    @FocusState private var isSubtaskFieldFocused: Bool
    @State private var finalPulse = false
    @State private var draggingSubtaskID: UUID?

    var body: some View {
        let accent = todo.theme.readableAccent(for: colorScheme)
        let isDetached = store.isTodoWindowDetached(todo.id)

        VStack(alignment: .leading, spacing: 7) {
            // 主任务行
            HStack(spacing: 6) {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.74)) {
                        store.toggleTodo(id: todo.id)
                    }
                } label: {
                    ZStack {
                        Color.white.opacity(0.001)
                            .frame(width: 24, height: 24)
                        Circle()
                            .strokeBorder(
                                isFinalRemainingUnit
                                    ? Color.orange.opacity(finalPulse ? 0.95 : 0.45)
                                    : todo.theme.primaryColor.opacity(0.80),
                                lineWidth: isFinalRemainingUnit ? 2.0 : 1.7
                            )
                            .frame(width: 18, height: 18)
                            .background(
                                Circle().fill(
                                    isFinalRemainingUnit
                                        ? Color.orange.opacity(finalPulse ? 0.20 : 0.05)
                                        : todo.theme.primaryColor.opacity(0.09)
                                )
                            )
                    }
                    .scaleEffect(isFinalRemainingUnit && finalPulse ? 1.1 : 1.0)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("勾选完成该待办")

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if isEditingTitle {
                            TextField("待办名称", text: $titleDraft)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .focused($isTitleFocused)
                                .onSubmit {
                                    store.renameTodo(id: todo.id, title: titleDraft)
                                    isEditingTitle = false
                                }
                                .onChange(of: isTitleFocused) { _, focused in
                                    if !focused && isEditingTitle {
                                        store.renameTodo(id: todo.id, title: titleDraft)
                                        isEditingTitle = false
                                    }
                                }
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                                )
                        } else {
                            Text(todo.title)
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    NSApp.activate(ignoringOtherApps: true)
                                    titleDraft = todo.title
                                    isEditingTitle = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                                        isTitleFocused = true
                                    }
                                }
                                .help("点击直接编辑标题")
                        }

                        if !isEditingTitle && showCategoryBadge, let cat = store.todoCategory(for: todo.categoryID) {
                            Text(cat.name)
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(cat.theme.readableAccent(for: colorScheme))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(cat.theme.primaryColor.opacity(colorScheme == .dark ? 0.22 : 0.14), in: Capsule())
                        }

                        if !isEditingTitle && todo.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(accent)
                        }
                    }

                    // 副信息：子任务进度 / 主任务智能提醒标签
                    if todo.hasSubtasks || todo.remindAt != nil || todo.smartRemindIdle {
                        HStack(spacing: 6) {
                            if todo.hasSubtasks {
                                Text(todo.isOneSubtaskAway
                                     ? "✨ 差最后 1 步 (\(todo.completedSubtaskCount)/\(todo.totalSubtaskLeafCount))"
                                     : "子任务 \(todo.completedSubtaskCount)/\(todo.totalSubtaskLeafCount)")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(todo.isOneSubtaskAway ? (colorScheme == .dark ? .orange : Color(red: 0.78, green: 0.36, blue: 0.02)) : accent)
                            }
                            if let remindLabel = reminderTagText(remindAt: todo.remindAt, smartIdle: todo.smartRemindIdle) {
                                reminderTagPill(text: remindLabel, isOverdue: todo.remindAt.map { SmartDateParser.isOverdue($0) } ?? false)
                            }
                        }
                    }
                }

                Spacer(minLength: 4)

                // 悬停动作条（打开日程浮层时强制常驻，避免鼠标移进浮层导致弹窗消失！）
                if isHovering || isAddingSubtask || isScheduleOpen {
                    HStack(spacing: 4) {
                        Button {
                            NSApp.activate(ignoringOtherApps: true)
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                                isExpanded = true
                                isAddingSubtask.toggle()
                            }
                            if isAddingSubtask {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                    isSubtaskFieldFocused = true
                                }
                            }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(isAddingSubtask ? .white : accent)
                                .frame(width: 20, height: 20)
                                .background(
                                    isAddingSubtask
                                        ? AnyShapeStyle(todo.theme.gradient)
                                        : AnyShapeStyle(todo.theme.primaryColor.opacity(0.15)),
                                    in: Circle()
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("快捷添加子任务")

                        Button {
                            store.toggleDetachedTodoItemWindow(todo.id)
                        } label: {
                            Image(systemName: isDetached ? "macwindow.on.rectangle" : "macwindow.badge.plus")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(isDetached ? .white : accent)
                                .frame(width: 20, height: 20)
                                .background(
                                    isDetached
                                        ? AnyShapeStyle(todo.theme.gradient)
                                        : AnyShapeStyle(Color.primary.opacity(0.08)),
                                    in: Circle()
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(isDetached ? "关闭此任务独立窗口" : "独立弹出此任务到桌面")

                        TodoReminderMenuButton(
                            isPopoverPresented: $isScheduleOpen,
                            hasActive: todo.remindAt != nil || todo.smartRemindIdle,
                            currentDate: todo.remindAt,
                            accent: accent,
                            onScheduleDate: { date in
                                store.scheduleTodoReminder(todoID: todo.id, remindAt: date, smartIdle: false)
                            },
                            onSmartIdle: {
                                store.scheduleTodoReminder(todoID: todo.id, remindAt: nil, smartIdle: true)
                            },
                            onStartSprint: {
                                store.startTodoMicroSprint(todo: todo, subtask: todo.nextUnfinishedSubtask, seconds: 120)
                            },
                            onRemindNow: {
                                store.triggerImmediateTodoReminder(todoID: todo.id, subtaskID: todo.nextUnfinishedSubtask?.id)
                            },
                            onClear: {
                                store.scheduleTodoReminder(todoID: todo.id, remindAt: nil, smartIdle: false)
                            }
                        )

                        if !store.todoCategories.isEmpty {
                            Menu {
                                Button {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                                        store.setTodoCategory(todoID: todo.id, categoryID: nil)
                                    }
                                } label: {
                                    Label("未分类", systemImage: todo.categoryID == nil ? "checkmark" : "tray")
                                }
                                Divider()
                                ForEach(store.todoCategories) { cat in
                                    Button {
                                        withAnimation(.spring(response: 0.25, dampingFraction: 0.80)) {
                                            store.setTodoCategory(todoID: todo.id, categoryID: cat.id)
                                        }
                                    } label: {
                                        Label(cat.name, systemImage: todo.categoryID == cat.id ? "checkmark" : "tag.fill")
                                    }
                                }
                            } label: {
                                Image(systemName: todo.categoryID != nil ? "tag.fill" : "tag")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(todo.categoryID != nil ? accent : .secondary)
                                    .frame(width: 20, height: 20)
                                    .background(Color.primary.opacity(0.08), in: Circle())
                                    .contentShape(Circle())
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .help("设置待办分类")
                        }

                        Button {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                                store.toggleTodoPin(id: todo.id)
                            }
                        } label: {
                            Image(systemName: todo.isPinned ? "pin.slash.fill" : "pin")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(todo.isPinned ? accent : .secondary)
                                .frame(width: 20, height: 20)
                                .background(Color.primary.opacity(0.08), in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(todo.isPinned ? "取消置顶" : "置顶该待办")

                        Button {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                                store.deleteTodo(id: todo.id)
                            }
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 20, height: 20)
                                .background(Color.primary.opacity(0.08), in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("删除待办")
                    }
                }

                // 折叠/展开按钮常驻最右侧，永不被悬停功能键顶掉或冲突！
                if todo.hasSubtasks {
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(isHovering ? 0.08 : 0.04), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(isExpanded ? "收起子任务" : "展开子任务")
                }
            }

            // 子任务迷你分段进度条（只差 1 步时呼吸召唤！）
            if todo.hasSubtasks {
                StageSegmentBar(
                    stageCount: todo.completedSubtaskCount,
                    stageSize: todo.totalSubtaskLeafCount,
                    stepSize: 1,
                    theme: todo.theme,
                    isAlmostFull: todo.isOneSubtaskAway,
                    isPreviewingFill: false
                )
                .padding(.leading, 28)
            }

            // 子任务列表（默认展开，整行支持嵌套子任务 + 拖拽换序 + 独立智能提醒）
            if isExpanded && todo.hasSubtasks {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(todo.subtasks) { sub in
                        TodoSubtaskRow(
                            todo: todo,
                            subtask: sub,
                            isFinalSubtask: todo.isOneSubtaskAway && !sub.isCompleted && !sub.hasChildren,
                            draggingSubtaskID: $draggingSubtaskID,
                            store: store
                        )
                    }
                }
                .padding(.leading, 22)
                .padding(.top, 1)
            }

            // 快捷连续添加子任务液态玻璃输入框（支持智能日期预览）
            if isAddingSubtask {
                let parsedSub = SmartDateParser.parse(newSubtaskText)
                HStack(spacing: 6) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(accent)

                    TextField("添加子任务，支持智能日期…", text: $newSubtaskText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .focused($isSubtaskFieldFocused)
                        .onSubmit {
                            submitSubtask()
                        }

                    if let parsed = parsedSub {
                        Text(SmartDateParser.formatSmartTag(for: parsed.date, compact: true))
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(colorScheme == .dark ? Color.orange : Color(red: 0.78, green: 0.36, blue: 0.02))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                    }

                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            isAddingSubtask = false
                            newSubtaskText = ""
                        }
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("收起")
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.50))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(todo.theme.primaryColor.opacity(0.42), lineWidth: 0.75)
                )
                .padding(.leading, 24)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9.5)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03))
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(todo.theme.primaryColor.opacity(colorScheme == .dark ? 0.08 : 0.055))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    todo.isOneSubtaskAway || isFinalRemainingUnit
                        ? Color.orange.opacity(0.40)
                        : todo.theme.primaryColor.opacity(colorScheme == .dark ? 0.20 : 0.14),
                    lineWidth: 0.7
                )
                .allowsHitTesting(false)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
        .task(id: isFinalRemainingUnit) {
            if !isFinalRemainingUnit {
                finalPulse = false
                return
            }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                finalPulse = true
            }
        }
    }

    private func submitSubtask() {
        let trimmed = newSubtaskText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            withAnimation(.easeOut(duration: 0.18)) {
                isAddingSubtask = false
            }
            return
        }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
            _ = store.addSubtask(to: todo.id, title: trimmed)
        }
        newSubtaskText = ""
        isSubtaskFieldFocused = true
    }
}

// MARK: - 递归子任务行（支持无限层级嵌套子任务 + 点圆圈打钩 + 点文字编辑 + 独立提醒 + 完成时间）

private struct TodoSubtaskRow: View {
    let todo: TodoItem
    let subtask: TodoSubtask
    let isFinalSubtask: Bool
    @Binding var draggingSubtaskID: UUID?
    @ObservedObject var store: GoalStore
    var depth: Int = 0

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    @State private var isScheduleOpen = false
    @State private var isEditing = false
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    @State private var isExpanded = true
    @State private var isAddingChild = false
    @State private var childDraft = ""
    @FocusState private var isChildFieldFocused: Bool
    @State private var breathe = false

    var body: some View {
        let accent = todo.theme.readableAccent(for: colorScheme)

        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                // 22×22 实心透明热区勾选圆圈，一点即打钩
                Button {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) {
                        store.toggleSubtask(todoID: todo.id, subtaskID: subtask.id)
                    }
                } label: {
                    ZStack {
                        Color.white.opacity(0.001)
                            .frame(width: 22, height: 22)
                        if subtask.isCompleted {
                            Circle()
                                .fill(todo.theme.gradient)
                                .frame(width: 15, height: 15)
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(.white)
                        } else {
                            Circle()
                                .strokeBorder(
                                    isFinalSubtask
                                        ? Color.orange.opacity(breathe ? 0.95 : 0.45)
                                        : todo.theme.primaryColor.opacity(0.75),
                                    lineWidth: isFinalSubtask ? 1.75 : 1.45
                                )
                                .frame(width: 15, height: 15)
                                .background(
                                    Circle().fill(
                                        isFinalSubtask
                                            ? Color.orange.opacity(breathe ? 0.22 : 0.06)
                                            : todo.theme.primaryColor.opacity(0.06)
                                    )
                                )
                        }
                    }
                    .scaleEffect(isFinalSubtask && breathe ? 1.12 : 1.0)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(subtask.isCompleted ? "取消完成" : "勾选完成")

                // 点击文字直接原位编辑子任务
                if isEditing {
                    TextField("子任务内容", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .focused($isFocused)
                        .onSubmit { commitEdit() }
                        .onChange(of: isFocused) { _, focused in
                            if !focused && isEditing { commitEdit() }
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                        )
                } else {
                    HStack(spacing: 4.5) {
                        Text(subtask.title)
                            .font(.system(size: depth == 0 ? 11.5 : 11, weight: subtask.isCompleted ? .regular : .medium, design: .rounded))
                            .strikethrough(subtask.isCompleted, color: .secondary)
                            .foregroundStyle(subtask.isCompleted ? .secondary : .primary)
                            .lineLimit(1)

                        if subtask.hasChildren {
                            Text("\(subtask.leafCompletedCount)/\(subtask.leafTotalCount)")
                                .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(subtask.isOneChildAway ? Color.orange : accent)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(
                                    (subtask.isOneChildAway ? Color.orange.opacity(0.15) : todo.theme.primaryColor.opacity(0.13)),
                                    in: Capsule()
                                )
                        }

                        if !subtask.isCompleted,
                           let tag = reminderTagText(remindAt: subtask.remindAt, smartIdle: subtask.smartRemindIdle) {
                            reminderTagPill(text: tag, isOverdue: subtask.remindAt.map { SmartDateParser.isOverdue($0) } ?? false)
                        }

                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        NSApp.activate(ignoringOtherApps: true)
                        draft = subtask.title
                        isEditing = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                            isFocused = true
                        }
                    }
                    .help("点击直接编辑子任务")
                }

                // 已完成子任务在静默态展示完成时间
                if subtask.isCompleted && !isHovering && !isEditing, let doneAt = subtask.completedAt {
                    Text(formatCompletedTimestamp(doneAt, compact: true))
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }

                // 悬停动作：+ 添加下级子任务 / 🔔 智能提醒 / × 删除
                if (isHovering || isScheduleOpen || isAddingChild) && !isEditing {
                    if !subtask.isCompleted {
                        Button {
                            NSApp.activate(ignoringOtherApps: true)
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                                isExpanded = true
                                isAddingChild.toggle()
                            }
                            if isAddingChild {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                    isChildFieldFocused = true
                                }
                            }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(isAddingChild ? .white : accent)
                                .frame(width: 18, height: 18)
                                .background(
                                    isAddingChild
                                        ? AnyShapeStyle(todo.theme.gradient)
                                        : AnyShapeStyle(todo.theme.primaryColor.opacity(0.14)),
                                    in: Circle()
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("为此子任务添加下级子任务")

                        TodoReminderMenuButton(
                            isPopoverPresented: $isScheduleOpen,
                            hasActive: subtask.hasActiveReminder,
                            currentDate: subtask.remindAt,
                            accent: accent,
                            compact: true,
                            onScheduleDate: { date in
                                store.scheduleSubtaskReminder(todoID: todo.id, subtaskID: subtask.id, remindAt: date, smartIdle: false)
                            },
                            onSmartIdle: {
                                store.scheduleSubtaskReminder(todoID: todo.id, subtaskID: subtask.id, remindAt: nil, smartIdle: true)
                            },
                            onStartSprint: {
                                store.startTodoMicroSprint(todo: todo, subtask: subtask, seconds: 120)
                            },
                            onRemindNow: {
                                store.triggerImmediateTodoReminder(todoID: todo.id, subtaskID: subtask.id)
                            },
                            onClear: {
                                store.scheduleSubtaskReminder(todoID: todo.id, subtaskID: subtask.id, remindAt: nil, smartIdle: false)
                            }
                        )
                    }

                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                            store.deleteSubtask(todoID: todo.id, subtaskID: subtask.id)
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                            .background(Color.primary.opacity(0.07), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("删除子任务")
                }

                // 独立常驻折叠按钮（固定在最右侧，绝不与悬停功能键冲突）
                if subtask.hasChildren && !isEditing {
                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.80)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(isHovering ? .primary : .secondary)
                            .frame(width: 20, height: 20)
                            .background(
                                isHovering ? Color.primary.opacity(0.07) : Color.clear,
                                in: Circle()
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(isExpanded ? "收起下级子任务" : "展开下级子任务")
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovering ? Color.primary.opacity(0.055) : Color.clear)
            )
            .opacity(draggingSubtaskID == subtask.id ? 0.45 : 1.0)
            .onDrag {
                draggingSubtaskID = subtask.id
                return NSItemProvider(object: subtask.id.uuidString as NSString)
            }
            .onDrop(
                of: [UTType.plainText],
                delegate: SubtaskReorderDropDelegate(
                    targetID: subtask.id,
                    draggingID: $draggingSubtaskID,
                    onMove: { fromID, toID in
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                            store.moveSubtask(in: todo.id, fromSubtaskID: fromID, toSubtaskID: toID)
                        }
                    }
                )
            )
            .onHover { hovering in
                if NSEvent.pressedMouseButtons == 0 && draggingSubtaskID != nil {
                    draggingSubtaskID = nil
                }
                withAnimation(.easeInOut(duration: 0.12)) {
                    isHovering = hovering
                }
            }

            // 递归渲染下级子任务（用 overlay 绘制左侧竖向引导线，绝不拉伸卡片高度）
            if isExpanded && subtask.hasChildren {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(subtask.subtasks) { child in
                        TodoSubtaskRow(
                            todo: todo,
                            subtask: child,
                            isFinalSubtask: (subtask.isOneChildAway || todo.isOneSubtaskAway) && !child.isCompleted && !child.hasChildren,
                            draggingSubtaskID: $draggingSubtaskID,
                            store: store,
                            depth: depth + 1
                        )
                    }
                }
                .padding(.leading, 8)
                .overlay(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(todo.theme.primaryColor.opacity(0.24))
                        .frame(width: 1.5)
                        .padding(.vertical, 4)
                }
                .padding(.leading, depth < 3 ? 13 : 6)
            }

            // 快捷添加下级子任务胶囊输入框（支持智能日期实时预览）
            if isAddingChild {
                let parsedChild = SmartDateParser.parse(childDraft)
                HStack(spacing: 6) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(accent)

                    TextField("添加下级子任务…", text: $childDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .focused($isChildFieldFocused)
                        .onSubmit {
                            submitChildSubtask()
                        }

                    if let parsed = parsedChild {
                        Text(SmartDateParser.formatSmartTag(for: parsed.date, compact: true))
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(colorScheme == .dark ? Color.orange : Color(red: 0.78, green: 0.36, blue: 0.02))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                    }

                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            isAddingChild = false
                            childDraft = ""
                        }
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.52))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(todo.theme.primaryColor.opacity(0.42), lineWidth: 0.75)
                )
                .padding(.leading, depth < 3 ? 18 : 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .task(id: isFinalSubtask) {
            if !isFinalSubtask {
                breathe = false
                return
            }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                breathe = true
            }
        }
    }

    private func commitEdit() {
        store.renameSubtask(todoID: todo.id, subtaskID: subtask.id, title: draft)
        isEditing = false
    }

    private func submitChildSubtask() {
        let trimmed = childDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            withAnimation(.easeOut(duration: 0.16)) {
                isAddingChild = false
            }
            return
        }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
            _ = store.addSubtask(to: todo.id, parentSubtaskID: subtask.id, title: trimmed)
        }
        childDraft = ""
        isChildFieldFocused = true
    }
}

// MARK: - 已完成紧凑行（显示精确完成日期与时间）

private struct CompletedTodoRow: View {
    let todo: TodoItem
    @ObservedObject var store: GoalStore

    var body: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                    store.toggleTodo(id: todo.id)
                }
            } label: {
                ZStack {
                    Color.white.opacity(0.001)
                        .frame(width: 22, height: 22)
                    Circle()
                        .fill(todo.theme.gradient.opacity(0.75))
                        .frame(width: 16, height: 16)
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundStyle(.white)
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("还原为未完成")

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(todo.title)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .strikethrough(true, color: .secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if todo.hasSubtasks {
                        Text("\(todo.totalSubtaskLeafCount) 步")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                }

                if let doneAt = todo.completedAt {
                    HStack(spacing: 3) {
                        Image(systemName: "clock")
                            .font(.system(size: 8, weight: .semibold))
                        Text("完成于 \(formatCompletedTimestamp(doneAt, compact: false))")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 4)

            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    store.deleteTodo(id: todo.id)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 18, height: 18)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
    }
}

private func formatCompletedTimestamp(_ date: Date, compact: Bool) -> String {
    let cal = Calendar.current
    let hmFmt = DateFormatter()
    hmFmt.dateFormat = "HH:mm"
    let hm = hmFmt.string(from: date)

    if cal.isDateInToday(date) {
        return compact ? hm : "今天 \(hm)"
    }
    if cal.isDateInYesterday(date) {
        return compact ? "昨 \(hm)" : "昨天 \(hm)"
    }
    let fullFmt = DateFormatter()
    fullFmt.dateFormat = compact ? "M/d HH:mm" : "M月d日 HH:mm"
    return fullFmt.string(from: date)
}

// MARK: - 子任务 & 主任务共用智能日期与倒计时选择浮层（倒计时 + 智能日期速选 + 完整日历时间选择器）

private struct TodoReminderMenuButton: View {
    @Binding var isPopoverPresented: Bool
    let hasActive: Bool
    let currentDate: Date?
    let accent: Color
    var compact: Bool = false
    let onScheduleDate: (Date) -> Void
    let onSmartIdle: () -> Void
    let onStartSprint: () -> Void
    let onRemindNow: () -> Void
    let onClear: () -> Void

    @State private var pickedDate = Date().addingTimeInterval(1800)

    var body: some View {
        Button {
            pickedDate = currentDate ?? Date().addingTimeInterval(1800)
            NSApp.activate(ignoringOtherApps: true)
            isPopoverPresented.toggle()
        } label: {
            Image(systemName: hasActive ? "bell.badge.fill" : "bell")
                .font(.system(size: compact ? 8.5 : 9, weight: .semibold))
                .foregroundStyle(hasActive || isPopoverPresented ? Color.orange : accent)
                .frame(width: compact ? 18 : 20, height: compact ? 18 : 20)
                .background(
                    (hasActive || isPopoverPresented ? Color.orange.opacity(0.18) : Color.primary.opacity(0.08)),
                    in: Circle()
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("设置提醒日期 / 倒计时")
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            TodoSchedulePopoverView(
                hasActive: hasActive,
                accent: accent,
                pickedDate: $pickedDate,
                onScheduleDate: { date in
                    onScheduleDate(date)
                    isPopoverPresented = false
                },
                onSmartIdle: {
                    onSmartIdle()
                    isPopoverPresented = false
                },
                onStartSprint: {
                    onStartSprint()
                    isPopoverPresented = false
                },
                onRemindNow: {
                    onRemindNow()
                    isPopoverPresented = false
                },
                onClear: {
                    onClear()
                    isPopoverPresented = false
                }
            )
        }
    }
}

private struct TodoSchedulePopoverView: View {
    let hasActive: Bool
    let accent: Color
    @Binding var pickedDate: Date
    let onScheduleDate: (Date) -> Void
    let onSmartIdle: () -> Void
    let onStartSprint: () -> Void
    let onRemindNow: () -> Void
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 1. 倒计时速选
            VStack(alignment: .leading, spacing: 5) {
                Text("快速倒计时")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    presetChip("15分钟后", icon: "timer") {
                        onScheduleDate(Date().addingTimeInterval(15 * 60))
                    }
                    presetChip("30分钟后", icon: "timer") {
                        onScheduleDate(Date().addingTimeInterval(30 * 60))
                    }
                    presetChip("1小时后", icon: "timer") {
                        onScheduleDate(Date().addingTimeInterval(60 * 60))
                    }
                }
            }

            // 2. 智能日期速选
            VStack(alignment: .leading, spacing: 5) {
                Text("智能日期")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                    presetChip("今晚 20:00", icon: "moon.stars.fill") {
                        onScheduleDate(smartPresetDate(dayOffset: 0, hour: 20))
                    }
                    presetChip("明早 09:00", icon: "sunrise.fill") {
                        onScheduleDate(smartPresetDate(dayOffset: 1, hour: 9))
                    }
                    presetChip("后天 09:00", icon: "calendar") {
                        onScheduleDate(smartPresetDate(dayOffset: 2, hour: 9))
                    }
                    presetChip("下周一 09:00", icon: "calendar.badge.clock") {
                        onScheduleDate(nextMondayNineAM())
                    }
                }
            }

            Divider().opacity(0.35)

            // 3. 自定义日期 + 时间选择器
            VStack(alignment: .leading, spacing: 6) {
                Text("自定义日期与时间")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    DatePicker(
                        "",
                        selection: $pickedDate,
                        in: Date()...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .controlSize(.small)

                    Spacer(minLength: 4)

                    Button {
                        onScheduleDate(pickedDate)
                    } label: {
                        Text("设定")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(GoalTheme.glacier.gradient, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().opacity(0.35)

            // 4. 快捷操作行
            HStack(spacing: 6) {
                presetChip("空闲提醒", icon: "sparkles") { onSmartIdle() }
                presetChip("2分冲刺", icon: "bolt.fill") { onStartSprint() }
                presetChip("试看", icon: "bell.fill") { onRemindNow() }
            }

            if hasActive {
                Button(role: .destructive) {
                    onClear()
                } label: {
                    HStack {
                        Spacer()
                        Label("清除提醒时间", systemImage: "bell.slash")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .background(Color.red.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 248)
    }

    private func presetChip(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func smartPresetDate(dayOffset: Int, hour: Int) -> Date {
        let cal = Calendar.current
        let now = Date()
        let base = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: now)) ?? now
        var comps = cal.dateComponents([.year, .month, .day], from: base)
        comps.hour = hour
        comps.minute = 0
        let candidate = cal.date(from: comps) ?? now.addingTimeInterval(3600)
        // 若“今晚 20:00”已过，自动顺延 1 小时
        if dayOffset == 0 && candidate <= now {
            return now.addingTimeInterval(3600)
        }
        return candidate
    }

    private func nextMondayNineAM() -> Date {
        let cal = Calendar.current
        let now = Date()
        let todayStart = cal.startOfDay(for: now)
        let wd = cal.component(.weekday, from: todayStart) // Sun=1, Mon=2
        let daysUntilNextMon = wd == 1 ? 1 : (9 - wd)
        let mon = cal.date(byAdding: .day, value: daysUntilNextMon, to: todayStart) ?? todayStart
        var comps = cal.dateComponents([.year, .month, .day], from: mon)
        comps.hour = 9
        comps.minute = 0
        return cal.date(from: comps) ?? now.addingTimeInterval(86400)
    }
}

private func reminderTagText(remindAt: Date?, smartIdle: Bool) -> String? {
    if smartIdle {
        return "空闲提醒"
    }
    guard let date = remindAt else { return nil }
    return SmartDateParser.formatSmartTag(for: date)
}

private func reminderTagPill(text: String, isOverdue: Bool = false) -> some View {
    let tint: Color = isOverdue ? Color(red: 0.92, green: 0.24, blue: 0.26) : Color.orange
    return HStack(spacing: 2.5) {
        Image(systemName: isOverdue ? "exclamationmark.circle.fill" : "calendar.badge.clock")
            .font(.system(size: 7.5, weight: .bold))
        Text(text)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .monospacedDigit()
    }
    .foregroundStyle(tint)
    .padding(.horizontal, 5.5)
    .padding(.vertical, 1.5)
    .background(tint.opacity(0.14), in: Capsule())
}

// MARK: - 丝滑拖拽换序 DropDelegate（支持主待办 & 任意层级子任务实时重排）

private struct TodoReorderDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingID: UUID?
    let onMove: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        draggingID != nil
    }

    func dropEntered(info: DropInfo) {
        guard let fromID = draggingID, fromID != targetID else { return }
        onMove(fromID, targetID)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard draggingID != nil else { return DropProposal(operation: .forbidden) }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }
}

private struct SubtaskReorderDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingID: UUID?
    let onMove: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        draggingID != nil
    }

    func dropEntered(info: DropInfo) {
        guard let fromID = draggingID, fromID != targetID else { return }
        onMove(fromID, targetID)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard draggingID != nil else { return DropProposal(operation: .forbidden) }
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }
}
