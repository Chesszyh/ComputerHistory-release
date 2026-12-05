import SwiftUI
import AppKit
import ComputerHistoryCore

// MenuBarExtra may retain its SwiftUI hierarchy while its window is ordered out.
private struct PanelVisibility: NSViewRepresentable {
    let model: StatusModel
    final class Observer: NSView {
        weak var model: StatusModel?
        private var visibility: NSKeyValueObservation?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            visibility = window?.observe(\.isVisible, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in self?.updateVisibility() }
            }
            if window == nil { updateVisibility() }
        }

        private func updateVisibility() {
            model?.setPanelVisible(window?.isVisible == true)
        }
    }
    func makeNSView(context: Context) -> Observer {
        let view = Observer()
        view.model = model
        return view
    }
    func updateNSView(_ view: Observer, context: Context) {}
}

/// 菜单栏下拉面板。
struct StatusPanel: View {
    @ObservedObject var model: StatusModel
    @State private var showsStatusPopover = false

    var body: some View {
        Group {
            switch model.routes.last {
            case .editSummary:
                if model.editingSummary != nil {
                    SummaryEditPane(model: model)
                } else {
                    listBody
                }
            case .trash:
                TrashPane(model: model)
            case .reports:
                ReportsPane(model: model)
            case .settings:
                SummarySettingsPane(model: model)
            case .usage:
                ModelUsagePane(model: model)
            case .detail:
                if let detail = model.detail {
                    // 详情整屏替换列表。不作并排：MenuBarExtra 不会随内容变宽，
                    // 并排的第二栏会被裁在可视区外。
                    DetailPane(content: detail, model: model) { model.closeDetail() }
                } else {
                    listBody
                }
            case nil:
                listBody
            }
        }
        .frame(width: DesignTokens.Dimensions.panelWidth, height: DesignTokens.Dimensions.panelHeight)
        .background(PanelVisibility(model: model))
    }

    private var listBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

            if let attention = model.attention {
                AttentionBanner(attention: attention, model: model)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            LiveActivityCard(activity: model.liveActivity, relativeLabel: model.relativeLabel)
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            Divider().opacity(0.4)

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.sm, pinnedViews: [.sectionHeaders]) {
                    TimelineHeading(model: model)
                    ForEach(model.timelineGroups, id: \.day) { group in
                        Section {
                            ForEach(group.items) { item in
                                TimelineRow(item: item, model: model)
                            }
                        } header: {
                            timelineDayHeading(group.day)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(HistoryScrollObserver {
                    if model.timelineLimit < model.timelineCount {
                        model.timelineLimit = min(model.timelineLimit + 12, model.timelineCount)
                    }
                })
            }
            .frame(maxHeight: .infinity)

            Divider().opacity(0.4)

            footer
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
    }

    private func timelineDayHeading(_ day: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Text(model.dayLabel(day))
                .font(DesignTokens.Typography.footnoteSemibold)
                .foregroundStyle(.primary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(DesignTokens.Colors.sectionHeaderFill))
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.5)
        }
        .padding(.vertical, 4)
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Circle()
                .fill(model.stateColor.swatch)
                .frame(width: 8, height: 8)
                .shadow(color: model.stateColor.swatch.opacity(0.4), radius: 2)
            Text("计算机历史")
                .font(DesignTokens.Typography.headline)
            Spacer()

            if model.status.process.running {
                Button {
                    model.setRecording(!model.control.recording)
                } label: {
                    Image(systemName: model.control.recording ? "pause.fill" : "play.fill")
                        .font(DesignTokens.Typography.captionSemibold)
                        .foregroundStyle(model.control.recording ? .secondary : Color.accentColor)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.sm, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .help(model.control.recording ? "暂停记录" : "恢复记录")
                .accessibilityLabel(model.control.recording ? "暂停记录" : "恢复记录")
                .accessibilityIdentifier("toggle-recording")
            }

            Button {
                showsStatusPopover.toggle()
            } label: {
                HStack(spacing: 4) {
                    Text(model.stateLabel)
                        .font(DesignTokens.Typography.captionMedium)
                    if model.status.memories.pendingSegments > 0 {
                        Text("· \(model.status.memories.pendingSegments)待补")
                            .font(DesignTokens.Typography.caption)
                    } else if model.isFlushPending {
                        Text("· 生成中")
                            .font(DesignTokens.Typography.caption)
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(model.stateColor.swatch)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(model.stateColor.swatch.opacity(0.12))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("查看运行状态、积压总结与快捷开关")
            .accessibilityLabel("运行状态，\(model.stateLabel)")
            .accessibilityIdentifier("status-popover-trigger")
            .popover(isPresented: $showsStatusPopover, arrowEdge: .bottom) {
                RuntimeStatusPopover(model: model, isPresented: $showsStatusPopover)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: DesignTokens.Spacing.sm6) {
            FooterActionButton(
                title: "报告",
                icon: "doc.text",
                accessibility: "日报、周报与导出"
            ) {
                model.openReports()
            }
            .accessibilityIdentifier("open-reports")

            FooterActionButton(
                title: "用量",
                icon: "chart.xyaxis.line",
                accessibility: "总结用量与费用"
            ) {
                model.showsUsage = true
            }
            .accessibilityIdentifier("open-usage")

            FooterActionButton(
                title: "多选",
                icon: "checklist",
                isActive: model.isSelectingSummaries,
                accessibility: "多选摘要并复制"
            ) {
                model.toggleSummarySelection()
            }
            .accessibilityIdentifier("select-summaries")

            Spacer()

            Menu {
                Button {
                    showsStatusPopover = true
                } label: {
                    Label(
                        model.status.memories.pendingSegments > 0
                            ? "运行状态与积压（\(model.status.memories.pendingSegments) 段待补）"
                            : "运行状态与积压",
                        systemImage: "gauge.medium"
                    )
                }

                Button {
                    model.requestFlush()
                } label: {
                    Label(
                        model.isFlushPending ? "已请求生成积压总结" : "立即生成积压总结",
                        systemImage: model.isFlushPending ? "checkmark" : "bolt"
                    )
                }
                .disabled(!model.status.process.running || !model.control.summarizing)

                Button {
                    model.showsTrash = true
                } label: {
                    Label(
                        model.deletedSummaries.isEmpty ? "回收站" : "回收站（\(model.deletedSummaries.count)）",
                        systemImage: "trash"
                    )
                }

                Divider()

                Button {
                    model.openDataDirectory()
                } label: {
                    Label("打开数据目录", systemImage: "folder")
                }

                Button {
                    model.openLog()
                } label: {
                    Label("查看日志", systemImage: "doc.plaintext")
                }

                Button {
                    model.openSettingsWindow()
                } label: {
                    Label("设置…", systemImage: "gearshape")
                }
                .keyboardShortcut(",", modifiers: .command)

                Divider()

                Button(role: .destructive) {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Label("退出计算机历史", systemImage: "power")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.sm, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(Text("更多操作"))
            .accessibilityIdentifier("footer-more-menu")
        }
    }
}

private struct FooterActionButton: View {
    let title: String
    let icon: String
    var isActive: Bool = false
    let accessibility: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(DesignTokens.Typography.footnoteMedium)
                Text(title)
                    .font(DesignTokens.Typography.footnoteMedium)
            }
            .foregroundStyle(isActive ? Color.accentColor : (isHovered ? .primary : .secondary))
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm, style: .continuous)
                    .fill(isActive ? Color.accentColor.opacity(0.14) : (isHovered ? Color.primary.opacity(0.08) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(accessibility)
    }
}

struct RuntimeStatusPopover: View {
    @ObservedObject var model: StatusModel
    @Binding var isPresented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack {
                Text("运行状态")
                    .font(DesignTokens.Typography.bodySemibold)
                Spacer()
                Text(model.status.inputListening?.label ?? "输入监听状态未知")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            // 积压总结状态卡片
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm6) {
                HStack(spacing: DesignTokens.Spacing.sm6) {
                    Image(systemName: model.hasPendingBacklog ? "tray.full.fill" : "checkmark.circle.fill")
                        .font(DesignTokens.Typography.footnote)
                        .foregroundStyle(model.hasPendingBacklog ? Color.orange : Color.green)
                    Text(backlogSummaryText)
                        .font(DesignTokens.Typography.footnoteMedium)
                        .foregroundStyle(.primary)
                    Spacer()
                }

                HStack(spacing: DesignTokens.Spacing.sm) {
                    Button {
                        model.requestFlush()
                    } label: {
                        Label(
                            model.isFlushPending ? "已请求生成…" : "立即生成",
                            systemImage: model.isFlushPending ? "checkmark" : "bolt.fill"
                        )
                        .font(DesignTokens.Typography.captionMedium)
                    }
                    .controlSize(.small)
                    .disabled(!model.status.process.running || !model.control.summarizing || model.isFlushPending)
                    .accessibilityIdentifier("popover-flush-backlog")

                    if !model.status.process.running {
                        Text("采集器未运行")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    } else if !model.control.summarizing {
                        Text("已暂停模型总结")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    } else if model.isFlushPending {
                        Text("等待后台处理")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(DesignTokens.Spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.md, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )

            RuntimeMetricsGrid(model: model)

            Divider().opacity(0.4)

            VStack(alignment: .leading, spacing: 0) {
                ToggleRow(
                    title: "记录活动",
                    subtitle: "关闭后不再采样，也不写入事件",
                    isOn: Binding(
                        get: { model.control.recording },
                        set: { model.setRecording($0) }))
                Divider().opacity(0.4)
                ToggleRow(
                    title: "模型总结",
                    subtitle: "关闭后暂停自动总结",
                    isOn: Binding(
                        get: { model.control.summarizing },
                        set: { model.setSummarizing($0) }))
            }

            Divider().opacity(0.4)

            HStack {
                Button {
                    isPresented = false
                    model.openLog()
                } label: {
                    Label("查看日志", systemImage: "doc.plaintext")
                        .font(DesignTokens.Typography.captionMedium)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("open-log")

                Spacer()

                Button {
                    isPresented = false
                    model.openSettingsWindow()
                } label: {
                    Label("打开设置…", systemImage: "gearshape")
                        .font(DesignTokens.Typography.captionMedium)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
        }
        .padding(DesignTokens.Spacing.lg14)
        .frame(width: 316)
    }

    private var backlogSummaryText: String {
        let pending = model.status.memories.pendingSegments
        let unmerged = model.unmergedSummaryCount
        if pending > 0 && unmerged > 0 {
            return "积压 \(pending) 段待总结 · \(unmerged) 条待归纳"
        }
        if pending > 0 {
            return "当前有 \(pending) 段积压待总结"
        }
        if unmerged > 0 {
            return "当前有 \(unmerged) 条记忆待归纳"
        }
        return "暂无积压总结"
    }
}

// MARK: - 当前活动聚焦卡片

struct LiveActivityCard: View {
    @ObservedObject var activity: LiveActivity
    let relativeLabel: (Date?, Date) -> String

    var body: some View {
        HStack(alignment: .center, spacing: DesignTokens.Spacing.md10) {
            appIconView
                .frame(width: DesignTokens.Dimensions.liveAppIconSize, height: DesignTokens.Dimensions.liveAppIconSize)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                HStack(spacing: DesignTokens.Spacing.sm6) {
                    Text(activity.snapshot.app)
                        .font(DesignTokens.Typography.bodySemibold)
                        .lineLimit(1)
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(relativeLabel(activity.snapshot.since, context.date).replacingOccurrences(of: "前", with: ""))
                            .font(DesignTokens.Typography.monoSub)
                            .foregroundStyle(.tertiary)
                    }
                }

                if let window = activity.snapshot.window, !window.isEmpty {
                    Text(window)
                        .font(DesignTokens.Typography.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text("当前前台窗口")
                        .font(DesignTokens.Typography.footnote)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(DesignTokens.Spacing.md10)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.lg, style: .continuous)
                .fill(DesignTokens.Colors.cardBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.lg, style: .continuous)
                        .strokeBorder(DesignTokens.Colors.cardBorder, lineWidth: 0.5)
                )
        )
    }

    @ViewBuilder
    private var appIconView: some View {
        if let bundleID = activity.snapshot.bundleID,
           let icon = ApplicationBadges.icon(for: bundleID) {
            Image(nsImage: icon)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
        } else {
            Image(systemName: "macwindow")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
    }
}

// MARK: - 运行状态与指标网格

struct RuntimeMetricsGrid: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        let status = model.status
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                MetricCard(
                    title: "事件量",
                    value: "\(status.data.eventCount)",
                    subvalue: "\(status.data.segmentCount) 段落"
                )
                MetricCard(
                    title: "占用空间",
                    value: status.sizeLabel(),
                    subvalue: "已运行 \(status.uptimeLabel())"
                )
                MetricCard(
                    title: "记忆积累",
                    value: "\(status.memories.count) 份",
                    subvalue: "\(status.memories.tenMinuteCount) 刻度 · \(status.memories.pendingSegments) 待补"
                )
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    MetricCard(
                        title: "最近写入",
                        value: model.relativeLabel(status.data.lastWriteAt, now: context.date),
                        subvalue: status.process.pid.map { "PID \($0)" } ?? "未运行"
                    )
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.tertiary)
                Text(status.rootDirectory.path)
                    .font(DesignTokens.Typography.monoSub)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer()
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)

            if model.isStalled {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(DesignTokens.Typography.caption)
                    Text("超过两个段周期未写入，可能卡住或缺少权限")
                        .font(DesignTokens.Typography.caption)
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.top, 2)
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let subvalue: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(DesignTokens.Typography.captionMedium)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(subvalue)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
    }
}

// MARK: - 历史活动时间线

// 惰性行可能提前创建，分页依据实际滚动位置。
private struct HistoryScrollObserver: NSViewRepresentable {
    var onBottom: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onBottom: onBottom) }
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.onBottom = onBottom
        DispatchQueue.main.async { context.coordinator.connect(view) }
    }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.disconnect() }

    @MainActor final class Coordinator {
        var onBottom: () -> Void
        private weak var scroll: NSScrollView?
        private var observers: [NSObjectProtocol] = []
        private var requested = false

        init(onBottom: @escaping () -> Void) { self.onBottom = onBottom }
        func connect(_ view: NSView) {
            guard let current = view.enclosingScrollView, let document = current.documentView else { return }
            if scroll !== current {
                disconnect()
                scroll = current
                current.contentView.postsBoundsChangedNotifications = true
                document.postsFrameChangedNotifications = true
                for (name, object) in [(NSView.boundsDidChangeNotification, current.contentView),
                                       (NSView.frameDidChangeNotification, document)] {
                    observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.checkBottom() }
                    })
                }
            }
            checkBottom()
        }
        func disconnect() {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers.removeAll()
            scroll = nil
            requested = false
        }
        private func checkBottom() {
            guard let scroll, let document = scroll.documentView else { return }
            let visible = scroll.contentView.bounds
            if document.bounds.height - visible.maxY > 1 { requested = false; return }
            guard visible.minY > 0, !requested else { return }
            requested = true
            DispatchQueue.main.async { self.onBottom() }
        }
    }
}

private struct TimelineHeading: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack {
                Text("历史活动")
                    .font(DesignTokens.Typography.footnoteSemibold)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if let deleted = model.lastDeletedRecord {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    Text("已将「\(deleted.item.title)」移至回收站")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Button("撤销") { model.undoLastDeletion() }
                        .buttonStyle(.plain)
                        .font(DesignTokens.Typography.captionMedium)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityIdentifier("undo-delete-summary")
                    Button { model.dismissDeletionUndo() } label: {
                        Image(systemName: "xmark")
                            .font(DesignTokens.Typography.captionSemibold)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭提示")
                }
                .padding(.horizontal, DesignTokens.Spacing.sm)
                .padding(.vertical, DesignTokens.Spacing.sm6)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.sm, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
            }
            if model.isSelectingSummaries {
                selectionBar
            }
            if model.invalidCorrections > 0 {
                Text("\(model.invalidCorrections) 项归属修改的来源已变化，请撤销后重新确认。")
                    .font(DesignTokens.Typography.caption).foregroundStyle(.orange)
            }
            if model.timelineLoading {
                ProgressView("正在加载历史活动").controlSize(.small)
            } else if model.timelineCount == 0 {
                emptyStateView
            }
        }
    }

    @ViewBuilder
    private var selectionBar: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            HStack(spacing: DesignTokens.Spacing.sm) {
                Text(model.selectionMessage ?? "已选 \(model.selectedSummaryIDs.count) 条")
                    .font(DesignTokens.Typography.caption).foregroundStyle(.secondary)
                Spacer()
                if !model.selectedSummaryIDs.isEmpty {
                    Button("清空") { model.clearSummarySelection() }
                        .accessibilityIdentifier("clear-selected")
                }
                Button("复制所选") { model.copySelectedSummaries() }
                    .disabled(model.selectedSummaryIDs.isEmpty)
                    .accessibilityIdentifier("copy-selected")
                if model.effectiveTimelineMode == .continuous {
                    Menu("归属") {
                        Button("关联为同一任务") { model.correctActivities(.sameTask) }
                        Button("标记为不同任务") { model.correctActivities(.differentTask) }
                        Button("按来源片段拆分") { model.correctActivities(.split) }
                        Divider()
                        Button("撤销上次归属修改") { model.undoActivityCorrection() }
                    }.accessibilityIdentifier("activity-corrections")
                }
                Button("完成") { model.toggleSummarySelection() }
            }.controlSize(.small)
            if model.lastSelectedSummaryID != nil {
                Text("提示：悬停其他条目可点「选到这里」，或按住 Shift 单击连续选择。")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            Image(systemName: "clock.badge.questionmark")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
            Text("暂无历史活动")
                .font(DesignTokens.Typography.footnoteSemibold)
                .foregroundStyle(.secondary)
            Text("采集到的操作将按时段自动归纳为活动记忆")
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(DesignTokens.Colors.mutedText)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, DesignTokens.Spacing.xl20)
        .frame(maxWidth: .infinity, alignment: .center)
    }

}

struct TimelineRow: View {
    let item: StatusModel.TimelineItem
    @ObservedObject var model: StatusModel

    @State private var isHovered = false

    private var timeLabel: String { model.timeLabel(item.timestamp) }

    /// 合并条目横跨多段时显示起止两行，中间用竖线连起来。
    private var isMerged: Bool {
        (item.sharesSourcePeriod != true || item.coveredCount > 1)
            && (item.isAway || item.endTimestamp.timeIntervalSince(item.timestamp) > 300)
    }

    private var endTimeLabel: String { model.timeLabel(item.endTimestamp) }

    private var isSelected: Bool { model.selectedSummaryIDs.contains(item.id) }
    private var selectionLabel: String { isSelected ? "取消选择摘要" : "选择摘要" }
    private var expansionLabel: String {
        model.isExpanded(item.id) ? "收起概要" : "展开概要"
    }

    private func activateSummary() {
        if model.isSelectingSummaries {
            if NSEvent.modifierFlags.contains(.shift), model.canSelectRange(to: item) {
                model.selectSummariesThrough(item)
            } else {
                model.selectSummary(item)
            }
        } else {
            model.copySummary(of: item)
        }
    }

    private func toggleOverview() {
        withAnimation(.easeInOut(duration: 0.16)) {
            model.toggleExpanded(item.id)
        }
    }

    private var timeColumn: some View {
        VStack(alignment: .trailing, spacing: DesignTokens.Spacing.xxs) {
            Text(timeLabel)
                .font(DesignTokens.Typography.monoCaption)
                .foregroundStyle(item.isAway ? Color.secondary.opacity(0.7) : Color.secondary)
            if isMerged {
                Rectangle()
                    .fill(Color.primary.opacity(0.18))
                    .frame(width: 1, height: 9)
                    .padding(.trailing, 3)
                Text(endTimeLabel)
                    .font(DesignTokens.Typography.monoSub)
                    .foregroundStyle(Color.secondary.opacity(0.65))
            }
        }
    }

    private var awayIcon: String {
        if item.title == "用户离开电脑" {
            return "moon.zzz"
        } else {
            return "lock.display"
        }
    }

    private var cardBackground: Color {
        if model.copiedItemID == item.id {
            return DesignTokens.Colors.copyBackground
        }
        if isHovered {
            return DesignTokens.Colors.cardHoverBackground
        }
        if model.isExpanded(item.id) {
            return DesignTokens.Colors.cardExpandedBackground
        }
        if item.isAway {
            return DesignTokens.Colors.awayBackground
        }
        return DesignTokens.Colors.cardBackground
    }

    private var cardBorder: Color {
        if model.copiedItemID == item.id {
            return DesignTokens.Colors.copyBorder
        }
        if isHovered {
            return DesignTokens.Colors.cardHoverBorder
        }
        if item.isAway {
            return DesignTokens.Colors.awayBorder
        }
        return DesignTokens.Colors.cardBorder
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: DesignTokens.Spacing.md10) {
                if model.isSelectingSummaries && !item.isAway {
                    Button { model.selectSummary(item) } label: {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .help(selectionLabel)
                    .accessibilityLabel(Text(selectionLabel))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }

                timeColumn
                    .frame(width: DesignTokens.Dimensions.timeColumnWidth, alignment: .trailing)
                    .padding(.top, 2)

                // 摘要本体：点击即复制。这是最高频的操作——把一段记录贴给别人
                // 或别处——所以给它最大的落点。
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                    HStack(spacing: DesignTokens.Spacing.sm6) {
                        if item.isAway {
                            Image(systemName: awayIcon)
                                .font(DesignTokens.Typography.footnote)
                                .foregroundStyle(DesignTokens.Colors.subtleText)
                        }
                        Text(item.title)
                            .font(item.isAway ? DesignTokens.Typography.body : DesignTokens.Typography.bodyMedium)
                            .foregroundStyle(item.isAway ? DesignTokens.Colors.subtleText : Color.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    if !item.summary.isEmpty {
                        Text(item.summary)
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(item.isAway ? DesignTokens.Colors.mutedText : DesignTokens.Colors.subtleText)
                            .lineSpacing(2)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !item.isAway && (!item.apps.isEmpty || !item.isNarrative) {
                        HStack(spacing: DesignTokens.Spacing.sm6) {
                            if !item.apps.isEmpty {
                                ApplicationBadges(bundleIDs: item.apps)
                            }
                            // 这一条还在记忆层、尚未被归纳进叙述层。标出来，
                            // 否则「还没总结」与「根本没采到」看着一样。
                            if !item.isNarrative {
                                Text("待归纳")
                                    .font(DesignTokens.Typography.caption2Medium)
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.06))
                                    .clipShape(RoundedRectangle(
                                        cornerRadius: DesignTokens.Radius.iconBadge, style: .continuous))
                            }
                        }
                        .padding(.top, 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    activateSummary()
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityAction { activateSummary() }
                .accessibilityActions {
                    if !item.isAway {
                        Button(expansionLabel) { toggleOverview() }
                        if model.canSelectRange(to: item) {
                            Button("选择到这里") { model.selectSummariesThrough(item) }
                        }
                        if model.canEditSummary(item) {
                            Button("编辑摘要") { model.editSummary(item) }
                        }
                    }
                }
                .help(item.isAway ? "离开电脑记录" : model.isSelectingSummaries
                      ? (model.canSelectRange(to: item) ? "单击勾选，Shift+单击连续选择到这里" : selectionLabel)
                      : "单击复制摘要")

                // 概要展开：内容留在原地，不改变布局层级，也不打开新窗口。
                if !item.isAway {
                    Button(action: toggleOverview) {
                        Image(systemName: model.isExpanded(item.id)
                              ? "ellipsis.circle.fill" : "ellipsis.circle")
                            .font(DesignTokens.Typography.body)
                            .foregroundStyle(model.isExpanded(item.id)
                                             ? AnyShapeStyle(Color.accentColor)
                                             : AnyShapeStyle(.secondary))
                            .opacity(isHovered || model.isExpanded(item.id) ? 1 : 0.72)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 1)
                    .help(expansionLabel)
                    .accessibilityLabel(Text(expansionLabel))
                    .accessibilityValue(model.isExpanded(item.id) ? "已展开" : "已收起")
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.md10)
            .padding(.vertical, DesignTokens.Spacing.sm)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.md, style: .continuous)
                    .fill(cardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.md, style: .continuous)
                            .strokeBorder(cardBorder, lineWidth: 0.5)
                    )
            )
            .overlay(alignment: .topTrailing) {
                // 右上角浮层：复制成功反馈 与 悬停快捷操作栏 优雅互斥
                if model.copiedItemID == item.id {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark").font(.system(size: 8, weight: .bold))
                        Text("已复制").font(DesignTokens.Typography.caption2Bold)
                    }
                    .foregroundStyle(Color.green)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule()
                            .fill(Color.green.opacity(0.18))
                    )
                    .padding(.top, 4)
                    .padding(.trailing, 6)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                } else if isHovered && model.canSelectRange(to: item) {
                    Button {
                        model.selectSummariesThrough(item)
                    } label: {
                        Text("选到这里")
                            .font(DesignTokens.Typography.captionMedium)
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.14))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("选中上次勾选条目到此条目的全部摘要")
                    .accessibilityIdentifier("select-range-to-\(item.id)")
                    .padding(.top, 4)
                    .padding(.trailing, 26)
                    .transition(.opacity)
                } else if isHovered && !model.isSelectingSummaries {
                    HStack(spacing: 2) {
                        Button {
                            model.copySummary(of: item)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(DesignTokens.Typography.captionMedium)
                                .foregroundStyle(.secondary)
                                .frame(width: 20, height: 20)
                                .background(
                                    RoundedRectangle(cornerRadius: DesignTokens.Radius.xs, style: .continuous)
                                        .fill(Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                        .help("复制摘要")
                        .accessibilityLabel("复制摘要")

                        if !item.isAway && model.canEditSummary(item) {
                            Button {
                                model.editSummary(item)
                            } label: {
                                Image(systemName: "pencil")
                                    .font(DesignTokens.Typography.captionMedium)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 20, height: 20)
                                    .background(
                                        RoundedRectangle(cornerRadius: DesignTokens.Radius.xs, style: .continuous)
                                            .fill(Color.primary.opacity(0.06))
                                    )
                            }
                            .buttonStyle(.plain)
                            .help("编辑摘要")
                            .accessibilityLabel("编辑摘要")
                        }
                    }
                    .padding(.top, 3)
                    .padding(.trailing, !item.isAway ? 26 : 6)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.12), value: model.copiedItemID)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .contextMenu {
                if !item.isAway {
                    if model.canSelectRange(to: item) {
                        Button("选择到这里") { model.selectSummariesThrough(item) }
                    }
                    if model.canEditSummary(item) {
                        Button("编辑摘要") { model.editSummary(item) }
                    }
                    Button("选择摘要") {
                        if !model.isSelectingSummaries { model.toggleSummarySelection() }
                        model.selectSummary(item)
                    }
                    if item.isNarrative && model.effectiveTimelineMode == .continuous {
                        Button("按来源片段拆分") { model.correctActivities(.split, items: [item]) }
                    }
                    Button("删除总结", role: .destructive) { model.deleteTimelineItem(item) }
                }
            }

            if model.isExpanded(item.id) {
                if model.canEditSummary(item) {
                    Button { model.editSummary(item) } label: {
                        Label(item.manualEdit == true ? "编辑摘要 · 已手动修改" : "编辑摘要", systemImage: "pencil")
                            .font(DesignTokens.Typography.caption)
                    }.buttonStyle(.plain).padding(.leading, 46).padding(.vertical, 5)
                        .accessibilityIdentifier("edit-summary")
                }
                Group {
                    if let children = item.children {
                        FoldedActivities(items: children, model: model)
                    } else {
                        SummaryDetails(item: item, model: model)
                    }
                }
                .padding(.leading, 46)
                .padding(.trailing, 8)
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
    }
}

/// 概要详情：原地展开，展示这一条自身的元数据与完整摘要。
///
/// 与侧栏详情的分工：这里回答「这一条是什么」，侧栏回答「它底下记了什么」。
struct FoldedActivities: View {
    let items: [TrayTimelineItem]
    @ObservedObject var model: StatusModel

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(items) { child in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(child.title)
                            .font(DesignTokens.Typography.footnoteMedium)
                            .onTapGesture {
                                if model.isSelectingSummaries { model.selectSummary(child) }
                                else { model.copySummary(of: child) }
                            }
                        Spacer()
                        if !child.apps.isEmpty {
                            ApplicationBadges(bundleIDs: child.apps)
                        }
                    }
                    if !child.summary.isEmpty {
                        Text(child.summary)
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(.secondary)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if model.isSelectingSummaries { model.selectSummary(child) }
                                else { model.copySummary(of: child) }
                            }
                    }
                    HStack(spacing: 8) {
                        if model.isSelectingSummaries {
                            Button(model.selectedSummaryIDs.contains(child.id) ? "取消选择" : "选择") { model.selectSummary(child) }
                        }
                        Button(model.isExpanded(child.id) ? "收起详情" : "展开详情") { model.toggleExpanded(child.id) }
                        Button("复制") { model.copySummary(of: child) }
                        if model.canEditSummary(child) { Button("编辑摘要") { model.editSummary(child) } }
                    }
                    .font(DesignTokens.Typography.caption)
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)

                    if model.isExpanded(child.id) { SummaryDetails(item: child, model: model) }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.025))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
    }
}

struct SummaryDetails: View {
    let item: StatusModel.TimelineItem
    @ObservedObject var model: StatusModel
    @State private var sourceDetails: [ActivityFragment.Detail] = []
    @State private var incidentalDetails: [ActivityFragment.Detail] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)

            DetailLine("层级", item.isNarrative ? "活动整理" : "十分钟记忆")
            if item.coveredCount > 1, item.endTimestamp > item.timestamp {
                DetailLine("来源时段", fullTime + " – " + Self.fullTimeFormatter.string(from: item.endTimestamp))
            } else {
                DetailLine(item.sharesSourcePeriod == true ? "来源起点" : "时刻", fullTime)
            }
            DetailLine("覆盖", item.coveredCount > 1
                       ? "\(item.coveredCount) 段记忆" : "1 段记忆")
            if let count = item.eventCount {
                DetailLine("事件", "\(count) 条")
            }
            DetailLine("应用", item.apps.isEmpty
                       ? "—" : "\(item.apps.count) 个")

            if !item.summary.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("完整摘要")
                        .font(DesignTokens.Typography.captionSemibold)
                        .foregroundStyle(.tertiary)
                    // 摘要已在上方按三行截断，这里给全文。
                    Text(item.summary)
                        .font(DesignTokens.Typography.footnote)
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }

            if item.taskID != nil {
                Button("编辑任务名称") { model.editTaskTitle(item) }.font(DesignTokens.Typography.caption)
            }
            let related = model.relatedSummaries(item)
            if !related.isEmpty {
                DisclosureGroup(item.taskTitle.map { "\($0) · 其他时段（\(related.count)）" } ?? "同一任务的其他时段（\(related.count)）") {
                    ForEach(related) { other in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(other.timestamp, style: .time).font(DesignTokens.Typography.monoCaption)
                            Text(other.title).font(DesignTokens.Typography.footnoteMedium)
                            Text(other.summary).font(DesignTokens.Typography.footnote).textSelection(.enabled)
                            Button("查看原内容") { model.openDetail(for: other) }
                        }.padding(.vertical, 4)
                    }
                }.font(DesignTokens.Typography.caption).accessibilityIdentifier("related-activities")
            }

            if !sourceDetails.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("原活动内容")
                        .font(DesignTokens.Typography.captionSemibold)
                        .foregroundStyle(.tertiary)
                    ForEach(sourceDetails) { source in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(source.time)
                                .font(DesignTokens.Typography.monoCaption)
                                .foregroundStyle(.tertiary)
                            Text(source.text)
                                .font(DesignTokens.Typography.footnote)
                                .foregroundStyle(.secondary)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                }
                .accessibilityIdentifier("source-activity-details")
            }

            if !incidentalDetails.isEmpty {
                IncidentalActivities(details: incidentalDetails, count: item.incidentalCount, collapsible: true)
                    .accessibilityIdentifier("incidental-activity-details")
            }

            if item.hasDetail {
                Button {
                    model.openDetail(for: item)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(DesignTokens.Typography.caption)
                        Text("逐应用明细").font(DesignTokens.Typography.captionMedium)
                        Image(systemName: "chevron.right").font(.system(size: 8))
                    }
                    .foregroundStyle(Color.accentColor)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("在面板内查看这份记忆的完整分节内容")
            }

            if !item.memoryFiles.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("来源")
                        .font(DesignTokens.Typography.captionSemibold)
                        .foregroundStyle(.tertiary)
                    ForEach(item.memoryFiles, id: \.self) { url in
                        // 直接点击打开，省去先去侧栏再找文件的步骤。
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.text")
                                    .font(DesignTokens.Typography.caption)
                                Text(url.lastPathComponent)
                                    .font(DesignTokens.Typography.monoCaption)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .foregroundStyle(Color.accentColor)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("用默认程序打开 \(url.lastPathComponent)")
                    }
                }
            }

            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)

            Button {
                model.deleteTimelineItem(item)
            } label: {
                Label("删除总结", systemImage: "trash")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.red.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("从时间线删除；保留原始记录和来源记忆")
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .task(id: model.contentVersion) {
            let files = item.memoryFiles
            let activities = item.sourceActivities
            let incidental = item.sourceIncidental
            let details = await Task.detached(priority: .userInitiated) {
                let main = ActivityFragment.details(files: files, activities: activities, excluding: incidental)
                let other = incidental.map { ActivityFragment.details(files: files, activities: $0) } ?? []
                return (main, other)
            }.value
            guard !Task.isCancelled else { return }
            sourceDetails = details.0
            incidentalDetails = details.1
        }
    }

    private static let fullTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M-d HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private var fullTime: String {
        Self.fullTimeFormatter.string(from: item.timestamp)
    }
}

struct IncidentalActivities: View {
    let details: [ActivityFragment.Detail]
    let count: Int
    let collapsible: Bool
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if collapsible {
                Button { expanded.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        Text("期间的其他活动（\(count) 项）")
                    }
                    .font(DesignTokens.Typography.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !collapsible || expanded {
                ForEach(details) { source in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(source.time).font(DesignTokens.Typography.monoCaption).foregroundStyle(.tertiary)
                        Text(source.text).font(DesignTokens.Typography.footnote).foregroundStyle(.secondary)
                            .lineSpacing(2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
            }
        }
    }
}

/// 一行「标签 值」。
struct DetailLine: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 32, alignment: .leading)
            Text(value)
                .font(DesignTokens.Typography.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}

/// 应用图标簇。
struct ApplicationBadges: View {
    let bundleIDs: [String]

    var body: some View {
        HStack(spacing: -3) {
            ForEach(Array(bundleIDs.prefix(7).enumerated()), id: \.offset) { _, bundleID in
                if let icon = Self.icon(for: bundleID) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: DesignTokens.Dimensions.appIconBadgeSize, height: DesignTokens.Dimensions.appIconBadgeSize)
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.iconBadge))
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.iconBadge)
                                .stroke(Color(NSColor.windowBackgroundColor), lineWidth: 1)
                        )
                } else {
                    Text(Self.initial(bundleID))
                        .font(.system(size: 8, weight: .bold))
                        .frame(width: DesignTokens.Dimensions.appIconBadgeSize, height: DesignTokens.Dimensions.appIconBadgeSize)
                        .background(Color.secondary.opacity(0.18))
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.iconBadge))
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.iconBadge)
                                .stroke(Color(NSColor.windowBackgroundColor), lineWidth: 1)
                        )
                }
            }
            if bundleIDs.count > 7 {
                Text("+\(bundleIDs.count - 7)")
                    .font(DesignTokens.Typography.caption2Medium)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 5)
            }
        }
    }

    @MainActor private static var icons = NSCache<NSString, NSImage>()
    @MainActor private static var missing: Set<String> = []
    @MainActor static func icon(for bundleID: String) -> NSImage? {
        icons.countLimit = 64
        if let icon = icons.object(forKey: bundleID as NSString) { return icon }
        if missing.contains(bundleID) { return nil }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            if missing.count >= 64 { missing.removeAll() }
            missing.insert(bundleID)
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons.setObject(icon, forKey: bundleID as NSString)
        return icon
    }

    static func initial(_ bundleID: String) -> String {
        let last = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        return String(last.prefix(1)).uppercased()
    }
}

extension StatusModel.StatusColor {
    var swatch: Color {
        switch self {
        case .ok: return .green
        case .warning: return .orange
        case .secondary: return .secondary
        }
    }
}

// MARK: - 侧栏详情

/// 侧栏：在面板内渲染记忆文档全文。
///
/// 此前是交给默认 Markdown 阅读器打开文件，每看一次就多开一个软件。
/// 这里按记忆文件的固定结构（`###` 分节 + 列表项）就地渲染，
/// 保持与时间线一致的卡片语言。
struct DetailPane: View {
    let content: StatusModel.DetailContent
    @ObservedObject var model: StatusModel
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

            Divider().opacity(0.4)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(content.files) { file in
                        fileView(file)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.4)

            footer
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
        .frame(width: DesignTokens.Dimensions.panelWidth, height: DesignTokens.Dimensions.panelHeight)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            PanelBackButton(helpText: "返回时间线", action: onClose)

            VStack(alignment: .leading, spacing: 2) {
                Text(content.title)
                    .font(DesignTokens.Typography.bodySemibold)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(timeLabel)
                    .font(DesignTokens.Typography.monoCaption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            if !content.apps.isEmpty {
                ApplicationBadges(bundleIDs: content.apps)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button {
                model.copyDetail()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: model.copiedDetail ? "checkmark" : "doc.on.doc")
                        .font(DesignTokens.Typography.caption)
                    Text(model.copiedDetail ? "已复制" : "复制全文")
                        .font(DesignTokens.Typography.footnote)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(model.copiedDetail ? Color.green : Color.primary)
            .help("复制整份记忆的 Markdown 原文")

            Button {
                NSWorkspace.shared.activateFileViewerSelecting(content.files.map(\.url))
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "folder")
                        .font(DesignTokens.Typography.caption)
                    Text("在访达中显示")
                        .font(DesignTokens.Typography.footnote)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("在访达中定位该记忆文件")

            Button {
                if let first = content.files.first { NSWorkspace.shared.open(first.url) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.forward.app")
                        .font(DesignTokens.Typography.caption)
                    Text("外部打开")
                        .font(DesignTokens.Typography.footnote)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("使用系统默认应用打开文件")

            Spacer()
        }
    }

    private static let timeLabelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M-d HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private var timeLabel: String {
        Self.timeLabelFormatter.string(from: content.timestamp)
    }

    @ViewBuilder
    private func fileView(_ file: StatusModel.DetailContent.MemoryFile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // 叙述条目可能覆盖多份记忆，逐份加标题区分。
            if content.files.count > 1 {
                HStack(spacing: 6) {
                    Text(file.title)
                        .font(DesignTokens.Typography.footnoteSemibold)
                        .lineLimit(1)
                    GranularityTag(granularity: file.granularity)
                    Spacer(minLength: 0)
                }
            }

            if file.sections.isEmpty {
                Text("这份记忆没有分节内容。")
                    .font(DesignTokens.Typography.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(file.sections.enumerated()), id: \.offset) { _, section in
                    SectionBlock(heading: section.heading, content: section.content)
                }
            }
        }
    }
}

/// 粒度标签（10min / 6h）。
struct GranularityTag: View {
    let granularity: String

    var body: some View {
        Text(granularity)
            .font(DesignTokens.Typography.captionSemibold)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color.primary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
            .foregroundStyle(.secondary)
    }
}

/// 一个小节：标题 + 正文（列表项与段落分开渲染）。
struct SectionBlock: View {
    let heading: String
    let content: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(heading)
                .font(DesignTokens.Typography.footnoteSemibold)
                .foregroundStyle(.primary)

            // 记忆正文由模型生成，形态受控：`- ` 列表项与普通段落两类。
            let lines = content.split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    if line.hasPrefix("- ") {
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                                .font(DesignTokens.Typography.footnote)
                                .foregroundStyle(.tertiary)
                            inlineText(String(line.dropFirst(2)))
                        }
                    } else {
                        inlineText(line)
                    }
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    /// 行内 Markdown（`代码`、**粗体**）交给 AttributedString 解析；
    /// 解析失败时退回纯文本，不让内容消失。
    private func inlineText(_ raw: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attributed).font(DesignTokens.Typography.footnote)
        }
        return Text(raw).font(DesignTokens.Typography.footnote)
    }
}

// MARK: - 开关行

/// 一行开关：标题 + 说明 + Toggle。
struct ToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(DesignTokens.Typography.footnote)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .padding(.vertical, 6)
    }
}

struct ModelUsagePane: View {
    @ObservedObject var model: StatusModel
    private var filter: ModelRequestFilter { model.usageFilter }

    var body: some View {
        PanelPage(
            title: model.requestDetail == nil ? "总结用量与费用" : "请求详情",
            backHelp: model.requestDetail == nil ? "返回主面板" : "返回用量列表",
            backIdentifier: "usage-back",
            onBack: {
                if model.requestDetail != nil { model.requestDetail = nil }
                else { model.closeUsage() }
            },
            trailing: {
                Button {
                    model.refreshSlow()
                    if let detail = model.requestDetail { model.openRequest(detail) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(DesignTokens.Typography.footnoteMedium)
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("刷新用量记录")
            }
        ) {
            ZStack(alignment: .topLeading) {
                // 保留列表及其滚动控件，详情返回时继续使用原来的浏览位置。
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("时段", selection: $model.usageFilter.period) {
                            ForEach(ModelRequestFilter.Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        HStack(spacing: 12) {
                            Picker("任务", selection: $model.usageFilter.task) {
                                Text("全部任务").tag("")
                                Text("十分钟记忆").tag("10min")
                                Text("活动整理").tag("narrative")
                                Text("活动归属").tag("narrative-grouping")
                                Text("日报").tag("daily")
                                Text("周报").tag("weekly")
                            }
                            Picker("来源", selection: $model.usageFilter.source) {
                                ForEach(ModelRequestFilter.Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                        }
                        .font(DesignTokens.Typography.footnote)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)

                    Divider().opacity(0.4)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if model.usageLoaded {
                                totals(filter.period.rawValue, records: filteredRequests)
                                Text("仅统计模型请求，包含补齐、重试和降级；本地整理不产生请求。费用按请求时的单价估算。")
                                    .font(DesignTokens.Typography.caption).foregroundStyle(.secondary)
                                if filteredRequests.isEmpty {
                                    Text("这个范围内暂无请求")
                                        .font(DesignTokens.Typography.body).foregroundStyle(.secondary)
                                        .padding(.vertical, 16)
                                }
                            } else {
                                ProgressView("正在加载用量").controlSize(.small)
                            }
                            if let error = model.requestError { Text(error).foregroundStyle(.red) }
                            ForEach(requestDays, id: \.self) { day in
                                Text(day).font(DesignTokens.Typography.footnoteSemibold).foregroundStyle(.secondary)
                                ForEach(tasks(on: day), id: \.self) { task in
                                    ModelRequestGroup(records: requests(on: day, task: task), groupID: day + "-" + task, model: model)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)
                    }
                }
                .opacity(model.requestDetail == nil ? 1 : 0)
                .allowsHitTesting(model.requestDetail == nil)
                .accessibilityHidden(model.requestDetail != nil)
                if let request = model.requestDetail {
                    ScrollView { requestBody(request).frame(maxWidth: .infinity, alignment: .leading).padding(14) }
                        .id(request.id)
                }
            }
            .font(DesignTokens.Typography.footnote)
        }
    }

    private var filteredRequests: [ModelRequest] { filter.apply(model.modelRequests) }
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
    private func day(_ date: Date) -> String {
        Self.dayFormatter.string(from: date)
    }
    private var requestDays: [String] { Set(filteredRequests.map { day($0.startedAt) }).sorted(by: >) }
    private func tasks(on date: String) -> [String] {
        var seen = Set<String>()
        return filteredRequests.filter { day($0.startedAt) == date }.compactMap {
            seen.insert($0.task).inserted ? $0.task : nil
        }
    }
    private func requests(on date: String, task: String) -> [ModelRequest] {
        filteredRequests.filter { day($0.startedAt) == date && $0.task == task }
    }

    private func totals(_ title: String, records: [ModelRequest]) -> some View {
        let costs = records.reduce(into: [String: Double]()) { values, record in
            if let price = record.pricing, let cost = record.estimatedCost {
                values[price.currency, default: 0] += cost
            }
        }
        let input = records.compactMap(\.usage).reduce(0) { $0 + $1.promptTokens }
        let output = records.compactMap(\.usage).reduce(0) { $0 + $1.completionTokens }
        let unknown = records.filter { $0.usage == nil || $0.estimatedCost == nil }.count

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title + " · 估算总花费")
                        .font(DesignTokens.Typography.captionMedium)
                        .foregroundStyle(.secondary)
                    Text(costs.isEmpty ? "—" : costs.keys.sorted().map { "\($0) " + String(format: "%.4f", costs[$0]!) }.joined(separator: " / "))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(records.count) 次请求")
                        .font(DesignTokens.Typography.footnoteSemibold)
                        .foregroundStyle(.primary)
                    Text("入 \(input) · 出 \(output) token")
                        .font(DesignTokens.Typography.monoCaption)
                        .foregroundStyle(.secondary)
                }
            }

            if unknown > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "info.circle")
                        .font(DesignTokens.Typography.caption)
                    Text("\(unknown) 次请求用量或费用未知，未计入对应合计")
                        .font(DesignTokens.Typography.caption)
                }
                .foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                )
        )
    }

    private func requestBody(_ request: ModelRequest) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(request.taskLabel + " · " + request.statusLabel)
                    .font(DesignTokens.Typography.bodySemibold)
                Text(request.model).font(DesignTokens.Typography.footnote).foregroundStyle(.secondary)
                HStack {
                    Text(request.startedAt, format: .dateTime.month().day().hour().minute())
                    Spacer()
                    Text(request.costLabel)
                    if let duration = request.durationSeconds {
                        Text(String(format: "%.1f 秒", duration))
                    }
                }.font(DesignTokens.Typography.caption).foregroundStyle(.secondary)
            }
            if let error = request.error { textBlock("错误", error) }
            textBlock("模型输出", request.output ?? "尚无输出")
            if let tokens = request.outputTokenBudget { Text("本次输出额度：\(tokens) token").font(DesignTokens.Typography.caption).foregroundStyle(.secondary) }
            if let parent = request.retryOf, let previous = model.modelRequests.first(where: { $0.id == parent }) {
                Button("查看加长重试前的请求") { model.openRequest(previous) }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
            }
            ForEach(model.modelRequests.filter { $0.retryOf == request.id }) { retry in
                Button("查看加长重试结果") { model.openRequest(retry) }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
            }
            if let parent = request.fallbackOf, let primary = model.modelRequests.first(where: { $0.id == parent }) {
                Button("查看失败的主模型请求") { model.openRequest(primary) }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
            }
            ForEach(model.modelRequests.filter { $0.fallbackOf == request.id }) { fallback in
                Button("查看降级结果 · " + fallback.model) { model.openRequest(fallback) }.buttonStyle(.plain).foregroundStyle(Color.accentColor)
            }
            if let usage = request.usage {
                VStack(alignment: .leading, spacing: 4) {
                    Text("输入 \(usage.promptTokens) · 输出 \(usage.completionTokens) token")
                    HStack {
                        if let cached = usage.cachedPromptTokens { Text("缓存命中 \(cached)") }
                        Text("思考 \(usage.reasoningTokens)")
                    }
                }.font(DesignTokens.Typography.caption).foregroundStyle(.secondary)
            } else { Text("服务未返回用量").font(DesignTokens.Typography.caption).foregroundStyle(.secondary) }
            Divider().opacity(0.4)
            if !request.sources.isEmpty { RequestDisclosure(title: "原始来源", text: request.sources.joined(separator: "\n")) }
            RequestDisclosure(title: "系统提示词", text: request.system)
            RequestDisclosure(title: "原始输入", text: request.input)
            RequestDisclosure(title: "服务地址", text: request.endpoint)
        }
        .font(DesignTokens.Typography.footnote)
        .id(request.id)
    }

    private func textBlock(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(DesignTokens.Typography.footnoteSemibold)
                Spacer()
                Button("复制") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }.buttonStyle(.plain).font(.caption)
            }
            Text(text).font(DesignTokens.Typography.footnote).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8).background(Color.primary.opacity(0.04)).cornerRadius(6)
        }
    }
}


extension ModelRequest {
    var statusColor: Color {
        switch status {
        case "success": return .green
        case "running": return .orange
        case "empty", "truncated": return .yellow
        default: return .red
        }
    }
}

struct ModelRequestGroup: View {
    let records: [ModelRequest]
    let groupID: String
    @ObservedObject var model: StatusModel

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    if model.expandedRequestGroups.contains(groupID) { model.expandedRequestGroups.remove(groupID) }
                    else { model.expandedRequestGroups.insert(groupID) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.expandedRequestGroups.contains(groupID) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 10)
                    Text(taskLabel).font(DesignTokens.Typography.footnoteSemibold)
                    Spacer()
                    Text("\(records.count) 次")
                        .font(DesignTokens.Typography.monoCaption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.05))
                        .clipShape(Capsule())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("usage-group-" + groupID)
            if model.expandedRequestGroups.contains(groupID) {
                LazyVStack(spacing: 6) {
                    ForEach(records) { request in
                        Button { model.openRequest(request) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Text(request.retryOf != nil ? "加长重试" : (request.fallbackOf != nil ? "降级" : "主模型"))
                                        .font(DesignTokens.Typography.captionSemibold)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Color.accentColor.opacity(0.12))
                                        .foregroundStyle(Color.accentColor)
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                                    Text(request.model)
                                        .font(DesignTokens.Typography.footnoteMedium)
                                        .lineLimit(1)
                                        .truncationMode(.middle)

                                    Spacer(minLength: 4)

                                    Text(request.costLabel)
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                }

                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(request.statusColor)
                                        .frame(width: 5, height: 5)
                                    Text(request.statusLabel)
                                        .font(DesignTokens.Typography.caption)
                                        .foregroundStyle(.secondary)
                                    Text("·")
                                        .foregroundStyle(.tertiary)
                                    Text(request.startedAt, style: .time)
                                        .font(DesignTokens.Typography.monoCaption)
                                        .foregroundStyle(.secondary)

                                    Spacer()

                                    if let usage = request.usage {
                                        Text("入 \(usage.promptTokens) / 出 \(usage.completionTokens)")
                                            .font(DesignTokens.Typography.monoSub)
                                            .foregroundStyle(.tertiary)
                                    } else {
                                        Text("用量未知")
                                            .font(DesignTokens.Typography.caption)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.04), lineWidth: 1)
                                    )
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("usage-request-" + request.id)
                    }
                }
                .padding([.horizontal, .bottom], 8)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.025))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
                )
        )
    }

    private var taskLabel: String {
        records.first.map { ModelRequest.label(forTask: $0.task) } ?? "请求"
    }
}

struct RequestDisclosure: View {
    let title: String
    let text: String
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold)).frame(width: 10)
                    Text(title).font(DesignTokens.Typography.footnoteSemibold)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(expanded ? "已展开" : "已收起")
            if expanded {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Spacer()
                    Button("复制") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }.buttonStyle(.plain).font(DesignTokens.Typography.caption)
                }
                Text(text).font(DesignTokens.Typography.footnote).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .background(Color.primary.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .padding(.top, 6)
            }
        }
    }
}

struct TrashPane: View {
    @ObservedObject var model: StatusModel

    var body: some View {
        PanelPage(
            title: "回收站",
            backHelp: "返回主面板",
            onBack: { model.showsTrash = false },
            trailing: {
                Text("\(model.deletedSummaries.count) 条")
                    .font(DesignTokens.Typography.monoCaption)
                    .foregroundStyle(.secondary)
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if let error = model.timelineError {
                    Text(error).font(DesignTokens.Typography.caption).foregroundStyle(.red).padding(.horizontal, 14).padding(.top, 8)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if model.deletedSummaries.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "trash")
                                    .font(.system(size: 22))
                                    .foregroundStyle(.tertiary)
                                Text("回收站为空")
                                    .font(DesignTokens.Typography.body)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 40)
                        }
                        ForEach(model.deletedSummaries) { record in
                            TrashRecordCard(record: record, model: model)
                        }
                    }.padding(14)
                }
            }
        }
    }
}

struct TrashRecordCard: View {
    let record: TimelineDeletions.Record
    @ObservedObject var model: StatusModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(record.item.title).font(DesignTokens.Typography.bodySemibold).textSelection(.enabled)
            if record.item.timestamp != .distantPast {
                DetailLine("时段", date(record.item.timestamp) + " — " + date(record.item.endTimestamp))
            }
            DetailLine("删除于", record.deletedAt.map(date) ?? "未记录")
            DetailLine("类型", record.item.isNarrative ? "活动整理" : "来源记忆")
            if !record.item.summary.isEmpty {
                Text(record.item.summary).font(DesignTokens.Typography.footnote).foregroundStyle(.secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if !record.item.apps.isEmpty { DetailLine("应用", record.item.apps.joined(separator: "、")) }
            if !record.item.memoryFiles.isEmpty {
                DetailLine("来源", record.item.memoryFiles.map(\.lastPathComponent).joined(separator: "\n"))
            }
            HStack {
                Button("恢复") { model.restoreSummary(record) }
                    .disabled(record.item.timestamp == .distantPast)
                    .accessibilityIdentifier("trash-restore")
                Spacer()
                Button("彻底删除", role: .destructive) { model.purgeSummary(record) }.accessibilityIdentifier("trash-purge")
            }.font(DesignTokens.Typography.footnote)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func date(_ value: Date) -> String {
        value.formatted(.dateTime.month().day().hour().minute())
    }
}

struct SummaryEditPane: View {
    @ObservedObject var model: StatusModel
    var body: some View {
        PanelPage(title: "编辑摘要", backHelp: "返回时间线", onBack: { model.editingSummary = nil }) {
            VStack(alignment: .leading, spacing: 12) {
                Text("标题").font(DesignTokens.Typography.footnote).foregroundStyle(.secondary)
                TextField("摘要标题", text: $model.editedTitle).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("summary-edit-title")
                Text("内容").font(DesignTokens.Typography.footnote).foregroundStyle(.secondary)
                TextEditor(text: $model.editedSummary).font(DesignTokens.Typography.body)
                    .frame(minHeight: 120, maxHeight: .infinity)
                    .padding(4).background(Color.primary.opacity(0.035))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .accessibilityIdentifier("summary-edit-body")
                Text("手动修改会保留，重算不会覆盖。")
                    .font(DesignTokens.Typography.caption).foregroundStyle(.secondary)
                if let error = model.editError { Text(error).font(DesignTokens.Typography.caption).foregroundStyle(.red) }
                HStack {
                    if model.editingSummary?.manualEdit == true {
                        Button("恢复自动摘要") { model.saveSummaryEdit(restore: true) }
                            .accessibilityIdentifier("summary-edit-restore")
                    }
                    Spacer()
                    Button("取消") { model.editingSummary = nil }
                    Button("保存") { model.saveSummaryEdit() }
                        .buttonStyle(.borderedProminent)
                        .frame(minWidth: 56)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("summary-edit-save")
                }.controlSize(.small)
            }
            .padding(14)
        }
    }
}
