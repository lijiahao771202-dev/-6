import AppKit
import SwiftUI

/// 原生窗口拖拽区域：放在卡片背景层，按住任意空白处即可调用 macOS 原生 120Hz 窗口拖动，不影响上层按钮点击
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableHostView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableHostView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

/// 真正可交互的窗口右下角拖拽缩放把手（保持顶部锚点不动，120Hz 实时改变宽高并自动触发保存）
struct WindowResizeHandle: NSViewRepresentable {
    let minSize: NSSize
    let maxSize: NSSize

    init(minSize: NSSize = NSSize(width: 316, height: 196), maxSize: NSSize = NSSize(width: 560, height: 960)) {
        self.minSize = minSize
        self.maxSize = maxSize
    }

    func makeNSView(context: Context) -> NSView {
        let view = ResizeHandleNSView()
        view.minSize = minSize
        view.maxSize = maxSize
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let v = nsView as? ResizeHandleNSView {
            v.minSize = minSize
            v.maxSize = maxSize
        }
    }

    private final class ResizeHandleNSView: NSView {
        var minSize = NSSize(width: 316, height: 196)
        var maxSize = NSSize(width: 560, height: 960)

        private var initialMouse: NSPoint = .zero
        private var initialFrame: NSRect = .zero

        override var mouseDownCanMoveWindow: Bool { false }

        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            initialMouse = NSEvent.mouseLocation
            initialFrame = window.frame
            NSCursor.closedHand.push()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            let currentMouse = NSEvent.mouseLocation
            let dx = currentMouse.x - initialMouse.x
            let dy = initialMouse.y - currentMouse.y // 往下拖为增高

            let newW = max(minSize.width, min(maxSize.width, initialFrame.width + dx))
            let newH = max(minSize.height, min(maxSize.height, initialFrame.height + dy))

            // 锁定左上角锚点（minX 与 maxY 不变），向右下自然拉伸
            let newOriginY = initialFrame.maxY - newH
            let newFrame = NSRect(x: initialFrame.origin.x, y: newOriginY, width: newW, height: newH)
            window.setFrame(newFrame, display: true, animate: false)
        }

        override func mouseUp(with event: NSEvent) {
            NSCursor.pop()
            if let window {
                NotificationCenter.default.post(name: NSWindow.didResizeNotification, object: window)
            }
        }
    }
}

/// 100% 纯 SwiftUI 无滚动条容器（零 NSScrollView 嵌套，原生响应触控板惯性滑动与鼠标滚轮，绝不错位）
struct NoBarScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    @State private var scrollOffset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var currentViewportH: CGFloat = 0
    @State private var isMouseInside = false
    @State private var wheelMonitor: Any?

    var body: some View {
        GeometryReader { geo in
            let viewportH = geo.size.height
            let maxOffset = max(0, contentHeight - viewportH)

            ZStack(alignment: .topLeading) {
                content()
                    .background(
                        GeometryReader { contentGeo in
                            Color.clear
                                .onAppear {
                                    contentHeight = contentGeo.size.height
                                    scrollOffset = min(scrollOffset, max(0, contentGeo.size.height - viewportH))
                                }
                                .onChange(of: contentGeo.size.height) { _, newH in
                                    contentHeight = newH
                                    let limit = max(0, newH - currentViewportH)
                                    if scrollOffset > limit {
                                        scrollOffset = limit
                                    }
                                }
                        }
                    )
                    .offset(y: -min(scrollOffset, maxOffset))
            }
            .frame(width: geo.size.width, height: viewportH, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .onHover { hovering in
                isMouseInside = hovering
            }
            .onAppear {
                currentViewportH = viewportH
                installWheelMonitor()
            }
            .onDisappear {
                if let wheelMonitor {
                    NSEvent.removeMonitor(wheelMonitor)
                    self.wheelMonitor = nil
                }
            }
            .onChange(of: viewportH) { _, newVP in
                currentViewportH = newVP
                let limit = max(0, contentHeight - newVP)
                if scrollOffset > limit {
                    scrollOffset = limit
                }
            }
        }
    }

    private func installWheelMonitor() {
        if let wheelMonitor {
            NSEvent.removeMonitor(wheelMonitor)
        }
        wheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard isMouseInside else { return event }
            let limit = max(0, contentHeight - currentViewportH)
            guard limit > 0 else {
                scrollOffset = 0
                return event
            }
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 14.0
            let next = max(0, min(limit, scrollOffset - delta))
            scrollOffset = next
            return nil
        }
    }
}

/// 纯正原生 macOS 26+ Liquid Glass 卡片容器（不叠加多余 Material，保持最纯净光学折射）
struct LiquidGlassCard<Content: View>: View {
    let cornerRadius: CGFloat
    let tintColor: Color?
    let interactive: Bool
    let draggable: Bool
    @ViewBuilder let content: () -> Content

    init(
        cornerRadius: CGFloat = 26,
        tintColor: Color? = nil,
        interactive: Bool = false,
        draggable: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.tintColor = tintColor
        self.interactive = interactive
        self.draggable = draggable
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let inner = content()
            .background {
                if draggable {
                    WindowDragArea()
                }
            }

        if #available(macOS 26.0, *) {
            inner
                .glassEffect(resolvedGlass, in: shape)
        } else {
            inner
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
                )
        }
    }

    @available(macOS 26.0, *)
    private var resolvedGlass: Glass {
        // 使用原生内置 tint（同管线零闪烁），保持任意尺寸下都通透温润不突然变透明
        let baseTint = tintColor ?? Color(nsColor: .windowBackgroundColor).opacity(0.20)
        var glass: Glass = .regular.tint(baseTint)
        if interactive {
            glass = glass.interactive()
        }
        return glass
    }
}

/// 原生 Liquid Glass 圆形图标按钮（悬停/按下具备苹果原生液态折射交互）
struct LiquidIconButton: View {
    let systemName: String
    let tint: Color?
    let helpText: String
    let action: () -> Void

    init(systemName: String, tint: Color? = nil, help: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.tint = tint
        self.helpText = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint ?? .primary.opacity(0.78))
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .modifier(NativeGlassCircleModifier(tint: tint?.opacity(0.18)))
        .help(helpText)
    }
}

private struct NativeGlassCircleModifier: ViewModifier {
    let tint: Color?

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if let tint {
                content.glassEffect(.regular.tint(tint).interactive(), in: .circle)
            } else {
                content.glassEffect(.regular.interactive(), in: .circle)
            }
        } else {
            content.background(.thinMaterial, in: Circle())
        }
    }
}

/// 原生 Liquid Glass 胶囊主按钮（支持自定义步长 +1 / +20 / +50，以及临门一脚呼吸光晕与流光召唤）
struct LiquidPlusButton: View {
    let theme: GoalTheme
    let step: Int
    let compact: Bool
    let isBeckoning: Bool
    let onHoverChange: ((Bool) -> Void)?
    let action: () -> Void

    @State private var isPressed = false
    @State private var isHovering = false
    @State private var auraPulse = false
    @State private var shimmerPhase: CGFloat = -1.3

    init(
        theme: GoalTheme,
        step: Int = 1,
        compact: Bool = true,
        isBeckoning: Bool = false,
        onHoverChange: ((Bool) -> Void)? = nil,
        action: @escaping () -> Void
    ) {
        self.theme = theme
        self.step = max(1, step)
        self.compact = compact
        self.isBeckoning = isBeckoning
        self.onHoverChange = onHoverChange
        self.action = action
    }

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.16, dampingFraction: 0.55)) {
                isPressed = true
            }
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.65)) {
                    isPressed = false
                }
            }
        } label: {
            HStack(spacing: 2.5) {
                Image(systemName: "plus")
                    .font(.system(size: compact ? 11.5 : 13, weight: .bold))
                Text("\(step)")
                    .font(.system(size: compact ? 13 : 14.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 6.5 : 8.5)
            .overlay {
                if isBeckoning {
                    GeometryReader { geo in
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.52), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(width: max(22, geo.size.width * 0.45))
                        .offset(x: shimmerPhase * geo.size.width)
                    }
                    .clipShape(Capsule())
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(NativeGlassProminentCapsule(theme: theme))
        .overlay(
            Capsule()
                .strokeBorder(
                    Color.white.opacity(isBeckoning ? (isHovering ? 0.72 : (auraPulse ? 0.45 : 0.15)) : 0),
                    lineWidth: 1.0
                )
                .allowsHitTesting(false)
        )
        .shadow(
            color: isBeckoning ? theme.primaryColor.opacity(isHovering ? 0.62 : (auraPulse ? 0.48 : 0.16)) : .clear,
            radius: isHovering ? 10 : (auraPulse ? 8 : 3)
        )
        .scaleEffect(isPressed ? 0.91 : (isHovering && isBeckoning ? 1.055 : (isBeckoning && auraPulse ? 1.022 : 1.0)))
        .animation(.spring(response: 0.24, dampingFraction: 0.62), value: isHovering)
        .onHover { hovering in
            isHovering = hovering
            onHoverChange?(hovering)
        }
        .task(id: isBeckoning) {
            if !isBeckoning {
                auraPulse = false
                shimmerPhase = -1.3
                return
            }
            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                auraPulse = true
            }
            while !Task.isCancelled && isBeckoning {
                shimmerPhase = -1.2
                withAnimation(.easeInOut(duration: 0.72)) {
                    shimmerPhase = 1.5
                }
                try? await Task.sleep(for: .seconds(2.7))
            }
        }
    }
}

/// 自由累计输入按钮：平时显示「+ 累计」，点击原位展开极简数字输入框，输入任意增量回车即累加
struct LiquidAccumulateControl: View {
    let theme: GoalTheme
    let defaultStep: Int
    let onCommit: (Int) -> Void

    @State private var isEditing = false
    @State private var inputText = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if isEditing {
            HStack(spacing: 4) {
                TextField("\(defaultStep)", text: $inputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .frame(width: 46)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.10), in: Capsule())
                    .focused($isFocused)
                    .onSubmit { commit() }

                Button {
                    commit()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .modifier(NativeGlassProminentCapsule(theme: theme))

                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
                        isEditing = false
                        inputText = ""
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .onAppear {
                inputText = "\(defaultStep)"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isFocused = true
                }
            }
        } else {
            Button {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                    isEditing = true
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("累计")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6.5)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .modifier(NativeGlassProminentCapsule(theme: theme))
        }
    }

    private func commit() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = Int(trimmed) ?? defaultStep
        if value > 0 {
            onCommit(value)
        }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
            isEditing = false
            inputText = ""
        }
    }
}

private struct NativeGlassProminentCapsule: ViewModifier {
    let theme: GoalTheme

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .background(theme.gradient.opacity(0.92), in: Capsule())
                .glassEffect(.regular.tint(theme.primaryColor.opacity(0.55)).interactive(), in: .capsule)
        } else {
            content
                .background(theme.gradient, in: Capsule())
        }
    }
}

/// 极简苹果风液态进度条（克制高透玻璃槽 + 丝滑液体填充 + 触发流光）
struct LiquidProgressBar: View {
    let progress: Double
    let theme: GoalTheme
    let height: CGFloat
    let shimmerTrigger: UUID?

    @State private var shimmerOffset: CGFloat = -1.2

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let clamped = max(0.0, min(1.0, progress))
            let fillWidth = clamped > 0 ? max(height, width * clamped) : 0
            let capsule = Capsule(style: .continuous)

            ZStack(alignment: .leading) {
                // 清透玻璃凹槽（自适应亮/暗背景）
                capsule
                    .fill(Color.primary.opacity(0.09))

                if fillWidth > 0 {
                    capsule
                        .fill(theme.gradient)
                        .overlay(
                            // 极克制的顶部高光折射
                            capsule
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.38),
                                            Color.clear
                                        ],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                        )
                        .overlay(
                            // 每次 +1 触发的一道细光扫过
                            GeometryReader { fillGeo in
                                LinearGradient(
                                    colors: [
                                        Color.clear,
                                        Color.white.opacity(0.55),
                                        Color.clear
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: max(32, fillGeo.size.width * 0.32))
                                .offset(x: shimmerOffset * fillGeo.size.width)
                            }
                            .clipShape(capsule)
                        )
                        .frame(width: fillWidth, height: height)
                        .animation(.spring(response: 0.42, dampingFraction: 0.80), value: progress)
                }
            }
        }
        .frame(height: height)
        .onChange(of: shimmerTrigger) { _, newValue in
            guard newValue != nil else { return }
            shimmerOffset = -0.6
            withAnimation(.easeInOut(duration: 0.55)) {
                shimmerOffset = 1.4
            }
        }
    }
}

/// 小阶段微光分段条（支持按步长分组显示 +「差一格就满」呼吸空槽 + 悬停 +1 预填满诱惑）
struct StageSegmentBar: View {
    let stageCount: Int
    let stageSize: Int
    let stepSize: Int
    let theme: GoalTheme
    let isAlmostFull: Bool
    let isPreviewingFill: Bool

    @State private var slotBreathe = false

    init(
        stageCount: Int,
        stageSize: Int,
        stepSize: Int = 1,
        theme: GoalTheme,
        isAlmostFull: Bool = false,
        isPreviewingFill: Bool = false
    ) {
        self.stageCount = stageCount
        self.stageSize = stageSize
        self.stepSize = max(1, stepSize)
        self.theme = theme
        self.isAlmostFull = isAlmostFull
        self.isPreviewingFill = isPreviewingFill
    }

    /// 当 stageSize 能按 stepSize 整除且组数 <= 12 时，按“组”渲染分段（例如 +5 一组、15 个一阶 → 3 格）
    private var displaySegmentTotal: Int {
        if stageSize <= 12 {
            return max(1, stageSize)
        }
        if stepSize > 1 && stageSize % stepSize == 0 && (stageSize / stepSize) <= 12 {
            return stageSize / stepSize
        }
        return stageSize
    }

    private var displayFilledCount: Int {
        if stageSize <= 12 {
            return stageCount
        }
        if stepSize > 1 && stageSize % stepSize == 0 && (stageSize / stepSize) <= 12 {
            return stageCount / stepSize
        }
        return stageCount
    }

    var body: some View {
        let segTotal = displaySegmentTotal
        let segFilled = displayFilledCount

        if segTotal <= 12 {
            HStack(spacing: 4) {
                ForEach(0..<segTotal, id: \.self) { index in
                    let isFilled = index < segFilled
                    let isFinalTargetSlot = isAlmostFull && !isFilled

                    Capsule(style: .continuous)
                        .fill(slotFill(isFilled: isFilled, isFinalTargetSlot: isFinalTargetSlot))
                        .overlay {
                            if isFinalTargetSlot {
                                if isPreviewingFill {
                                    Capsule(style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.88), lineWidth: 0.95)
                                } else {
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            theme.primaryColor.opacity(slotBreathe ? 0.88 : 0.34),
                                            style: StrokeStyle(lineWidth: 0.9, dash: [3.5, 2.5])
                                        )
                                }
                            }
                        }
                        .frame(height: 4.5)
                        .shadow(
                            color: slotShadowColor(isFilled: isFilled, isFinalTargetSlot: isFinalTargetSlot),
                            radius: isPreviewingFill && isFinalTargetSlot ? 5 : (isAlmostFull ? 3 : 0)
                        )
                        .scaleEffect(y: slotScaleY(isFilled: isFilled, isFinalTargetSlot: isFinalTargetSlot))
                        .animation(.spring(response: 0.26, dampingFraction: 0.68), value: segFilled)
                        .animation(.spring(response: 0.22, dampingFraction: 0.66), value: isPreviewingFill)
                }
            }
            .task(id: isAlmostFull) {
                if !isAlmostFull {
                    slotBreathe = false
                    return
                }
                withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: true)) {
                    slotBreathe = true
                }
            }
        } else {
            let baseProgress = Double(stageCount) / Double(max(1, stageSize))
            let displayProgress = (isAlmostFull && isPreviewingFill) ? 1.0 : baseProgress
            LiquidProgressBar(
                progress: displayProgress,
                theme: theme,
                height: 4.5,
                shimmerTrigger: nil
            )
            .shadow(
                color: isAlmostFull ? theme.primaryColor.opacity(isPreviewingFill ? 0.55 : (slotBreathe ? 0.38 : 0.12)) : .clear,
                radius: isPreviewingFill ? 5 : 3
            )
        }
    }

    private func slotFill(isFilled: Bool, isFinalTargetSlot: Bool) -> AnyShapeStyle {
        if isFilled {
            return AnyShapeStyle(theme.gradient)
        }
        if isFinalTargetSlot {
            if isPreviewingFill {
                return AnyShapeStyle(theme.gradient.opacity(0.76))
            }
            return AnyShapeStyle(theme.primaryColor.opacity(slotBreathe ? 0.30 : 0.11))
        }
        return AnyShapeStyle(Color.primary.opacity(0.11))
    }

    private func slotShadowColor(isFilled: Bool, isFinalTargetSlot: Bool) -> Color {
        if isFinalTargetSlot {
            if isPreviewingFill { return theme.primaryColor.opacity(0.68) }
            return theme.primaryColor.opacity(slotBreathe ? 0.42 : 0.08)
        }
        if isFilled && isAlmostFull {
            return theme.primaryColor.opacity(isPreviewingFill ? 0.50 : 0.32)
        }
        return .clear
    }

    private func slotScaleY(isFilled: Bool, isFinalTargetSlot: Bool) -> CGFloat {
        if isFinalTargetSlot {
            if isPreviewingFill { return 1.18 }
            return slotBreathe ? 1.06 : 0.92
        }
        return isFilled ? (isAlmostFull && isPreviewingFill ? 1.08 : 1.0) : 0.85
    }
}
