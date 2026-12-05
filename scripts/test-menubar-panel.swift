import SwiftUI
import AppKit
import ApplicationServices
import Combine
import ComputerHistoryCore

private func accessibilityAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
    return value
}

@MainActor private func inspectAccessibility(_ check: ([AXUIElement]) -> Bool) -> Bool {
    func descendants(_ element: AXUIElement) -> [AXUIElement] {
        let children = accessibilityAttribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        return [element] + children.flatMap(descendants)
    }
    let application = AXUIElementCreateApplication(getpid())
    AXUIElementSetMessagingTimeout(application, 1)
    let windows = accessibilityAttribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
    return check(windows.flatMap(descendants))
}

@MainActor private func performSummaryAction(_ action: String, title: String) -> Bool {
    inspectAccessibility { elements in
        for element in elements {
            guard (accessibilityAttribute(element, kAXDescriptionAttribute) as? String)?.contains(title) == true else { continue }
            var names: CFArray?
            guard AXUIElementCopyActionNames(element, &names) == .success else { continue }
            for name in names as? [String] ?? [] {
                if name == action { return AXUIElementPerformAction(element, name as CFString) == .success }
                var description: CFString?
                if AXUIElementCopyActionDescription(element, name as CFString, &description) == .success,
                   description as String? == action {
                    return AXUIElementPerformAction(element, name as CFString) == .success
                }
            }
        }
        return false
    }
}

struct HistoryRegression {
    @MainActor static func main() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try! ActivityNarrative(items: (0..<120).map { n in
            .init(id: "synthetic-\(n)", timestamp: Date().addingTimeInterval(Double(-n * 600)),
                title: "整理项目文档 \(n + 1)", summary: "在编辑器中核对说明并更新项目文档。",
                apps: ["example.editor"], sourceMemories: [])
        }).save(root: root)
        NSApplication.shared.finishLaunching()
        let canInspectAccessibility = AXIsProcessTrusted()
        let model = StatusModel(root: root)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(model.timelineCount == 0, "Hidden startup must defer history")
        let view = NSHostingView(rootView: StatusPanel(model: model).environment(\.colorScheme, .dark))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = view
        window.orderFront(nil)
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        precondition(model.panelVisible && model.timelineCount == 120, "Window visible \(window.isVisible), model visible \(model.panelVisible), loaded \(model.timelineCount)")
        var sharedPublications = 0
        let liveSubscription = model.objectWillChange.sink { sharedPublications += 1 }
        model.liveActivity.snapshot.window = "Synthetic title change"
        precondition(sharedPublications == 0, "Frontmost window changes must not invalidate the shared timeline model")
        liveSubscription.cancel()
        if canInspectAccessibility {
            precondition(inspectAccessibility { elements in
                let labels = Set(elements.flatMap { element -> [String] in
                    [kAXDescriptionAttribute, kAXTitleAttribute].compactMap {
                        accessibilityAttribute(element, $0) as? String
                    }
                })
                return ["日报、周报与导出", "总结用量与费用", "多选摘要并复制", "更多操作"]
                    .allSatisfy { labels.contains($0) }
            }, "Footer action buttons must expose their operation labels")
        } else {
            print("SKIP: native accessibility labels and actions (test process lacks Accessibility permission)")
        }
        window.orderOut(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(!model.panelVisible)
        let narrative = ActivityNarrative.load(root: root)
        try! ActivityNarrative().save(root: root)
        RunLoop.main.run(until: Date().addingTimeInterval(3.3))
        precondition(model.timelineCount == 120, "Hidden timer must not fetch changed history")
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        precondition(model.timelineCount == 0, "Reopening must fetch changes immediately")
        try! narrative.save(root: root)
        model.refreshSlow()
        let clock = Date(timeIntervalSince1970: 1_600_000_000)
        precondition(model.relativeLabel(clock, now: clock.addingTimeInterval(13)) == "13 秒前")
        precondition(model.relativeLabel(clock, now: clock.addingTimeInterval(14)) == "14 秒前")
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        var redundantPublications = 0
        let versionSubscription = model.$contentVersion.dropFirst().sink { _ in redundantPublications += 1 }
        let healthSubscription = model.$modelFailure.dropFirst().sink { _ in redundantPublications += 1 }
        let backupSubscription = model.$effectiveBackupEnabled.dropFirst().sink { _ in redundantPublications += 1 }
        model.refreshSlow()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        precondition(redundantPublications == 0, "Unchanged refresh must not publish identical view state")
        withExtendedLifetime((versionSubscription, healthSubscription, backupSubscription)) {}
        let dates = (0..<1000).map { Date(timeIntervalSince1970: Double($0 * 600)) }
        let baselineStart = ProcessInfo.processInfo.systemUptime
        let baseline = dates.map { date in
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            formatter.locale = Locale(identifier: "en_US_POSIX")
            return formatter.string(from: date)
        }
        let baselineTime = ProcessInfo.processInfo.systemUptime - baselineStart
        let cachedStart = ProcessInfo.processInfo.systemUptime
        let cached = dates.map { model.timeLabel($0) }
        let cachedTime = ProcessInfo.processInfo.systemUptime - cachedStart
        precondition(baseline == cached, "Formatter reuse must preserve displayed times")
        print("PERF: 1000 row times, new formatter \(baselineTime)s, reused formatter \(cachedTime)s; unchanged publications \(redundantPublications)")
        model.shutdown()
        func scrollView(_ parent: NSView) -> NSScrollView? {
            if let scroll = parent as? NSScrollView { return scroll }
            return parent.subviews.compactMap { scrollView($0) }.first
        }
        precondition(model.timelineLimit == 12 && model.timelineCount == 120, "Initial page must remain bounded")
        guard let scroll = scrollView(view), let document = scroll.documentView else {
            fatalError("History scroll view is missing")
        }
        func advance() {
            let bottom = max(0, document.bounds.height - scroll.contentView.bounds.height)
            let next = min(bottom, scroll.contentView.bounds.minY + 60)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: next))
            scroll.reflectScrolledClipView(scroll.contentView)
            window.layoutIfNeeded()
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
        advance()
        precondition(model.timelineLimit == 12, "Scrolling near the top must not load older records")
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while model.timelineLimit == 12 && ProcessInfo.processInfo.systemUptime < deadline { advance() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition(model.timelineLimit > 12 && model.timelineLimit < 120,
            "Reaching the bottom must load more without expanding the entire history; got \(model.timelineLimit)")
        while model.timelineLimit < 120 && ProcessInfo.processInfo.systemUptime < deadline {
            let previous = model.timelineLimit
            advance()
            precondition(model.timelineLimit >= previous && model.timelineLimit <= 120)
        }
        precondition(model.timelineLimit == 120,
            "Continuous scrolling must reach all history; got \(model.timelineLimit), document \(document.bounds), visible \(scroll.contentView.bounds), current document \(String(describing: scroll.documentView?.bounds)), attached \(scroll.window != nil)")
        advance()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        precondition(model.timelineLimit == 120, "The end must not load beyond the available history")
        let clipboard = NSPasteboard.general.string(forType: .string)
        defer {
            NSPasteboard.general.clearContents()
            if let clipboard { NSPasteboard.general.setString(clipboard, forType: .string) }
        }
        let allItems = model.timelineGroups.flatMap(\.items)
        model.timelineLimit = 12
        model.toggleSummarySelection()
        model.selectSummary(allItems.first!); model.selectSummary(allItems.last!)
        model.copySelectedSummaries()
        let copied = NSPasteboard.general.string(forType: .string)!
        precondition(copied.contains("整理项目文档 1\n") && copied.contains("整理项目文档 120\n"))
        precondition(!copied.contains("整理项目文档 2\n"), "Copy must include selected entries across pages, without unselected entries")
        model.clearSummarySelection()
        model.selectSummary(allItems[1])
        precondition(model.canSelectRange(to: allItems[4]), "Selecting an anchor must enable range selection to another visible item")
        model.selectSummariesThrough(allItems[4])
        precondition(model.selectedSummaryIDs == Set(allItems[1...4].map(\.id)), "Range selection must select all non-away items inclusively")
        model.toggleSummarySelection()
        model.requestFlush()
        precondition(model.isFlushPending && CollectorControl.load(root: root).flushRequested, "Flush request must persist to control.json")
        let memoryDirectory = root.appendingPathComponent("memories")
        try! FileManager.default.createDirectory(at: memoryDirectory, withIntermediateDirectories: true)
        let memory = memoryDirectory.appendingPathComponent("2020-01-01T10-00-00Z-ABCD-10min-memory-summary.md")
        try! "---\ntitle: Synthetic\ndescription: Counts\n---\n## Memory summary\n### 本次活动\n- **迁移示例项目**：保留提交历史，核对目标目录。\n- **查看压缩结果**：核对初测数据，再检查迁移后的测试结果。\n- **查看天气**：短暂查看天气页面。\n- **阅读示例论文**：核对研究方法与实验结果。".write(to: memory, atomically: true, encoding: .utf8)
        var activity = ActivityNarrative.Item(id: "shared-source", timestamp: Date(), title: "迁移示例项目", summary: "核对迁移目录与测试结果。", apps: [], sourceMemories: [memory.lastPathComponent])
        activity.sourceActivities = [memory.lastPathComponent: [1, 2, 3]]
        activity.sourceSteps = [memory.lastPathComponent: [2]]
        activity.sourceIncidental = [memory.lastPathComponent: [3]]
        var paper = ActivityNarrative.Item(id: "paper", timestamp: activity.timestamp, title: "阅读示例论文", summary: "核对研究方法与实验结果。", apps: [], sourceMemories: [memory.lastPathComponent])
        paper.sourceActivities = [memory.lastPathComponent: [4]]
        let sourceStart = SegmentClock.date(fromSegmentID: "2020-01-01T10-00-00Z")!
        let passive = ActivityNarrative.Item(id: "passive", timestamp: sourceStart.addingTimeInterval(-80),
            title: ActivityEvidence.noActivityTitle, summary: ActivityEvidence.noActivitySummary, apps: [], sourceMemories: [])
        let nextID = "2020-01-01T10-10-00Z"
        let nextStart = sourceStart.addingTimeInterval(600)
        let nextMemory = memoryDirectory.appendingPathComponent(nextID + "-EFGH-10min-memory-summary.md")
        try! "- **核对归档结果**：确认示例项目迁移完成。".write(to: nextMemory, atomically: true, encoding: .utf8)
        let nextSegment = root.appendingPathComponent("segments").appendingPathComponent(nextID)
        try! FileManager.default.createDirectory(at: nextSegment, withIntermediateDirectories: true)
        let events = nextSegment.appendingPathComponent("events.jsonl")
        try! Data().write(to: events)
        let nextEnd = nextStart.addingTimeInterval(600)
        let metadata: [String: Any] = ["id": nextID, "startedAt": EventStreamJSON.timestampString(from: nextStart),
            "endedAt": EventStreamJSON.timestampString(from: nextEnd), "eventCount": 0,
            "suppressedEventCount": 0, "eventsPath": events.path]
        try! JSONSerialization.data(withJSONObject: metadata).write(to: nextSegment.appendingPathComponent("metadata.json"))
        activity.sourceMemories.append(nextMemory.lastPathComponent)
        activity.sourceActivities?[nextMemory.lastPathComponent] = [1]
        let booking = ActivityNarrative.Item(id: "booking", timestamp: nextStart, title: "核对预约名额",
            summary: "查询周末场次的余位。", apps: [], sourceMemories: [nextMemory.lastPathComponent])
        try! ActivityNarrative(items: [activity, paper, booking, passive]).save(root: root)
        func time(_ offset: TimeInterval) -> String {
            EventStreamJSON.timestampString(from: sourceStart.addingTimeInterval(offset))
        }
        let away = ["periods": [
            ["start": time(-320), "end": time(-236), "reason": "idle"],
            ["start": time(-225), "end": time(-120), "reason": "locked"],
        ]]
        try! JSONSerialization.data(withJSONObject: away).write(to: root.appendingPathComponent("away.json"))
        let detailsModel = StatusModel(root: root)
        detailsModel.refreshAll()
        defer { detailsModel.shutdown() }
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let detailRows = detailsModel.timelineGroups.flatMap(\.items)
        precondition(detailRows.map(\.isAway) == [false, false, true], "Distinct activity starts and coalesced away each need a row")
        precondition(detailRows.last?.summary == "长时间无操作、锁屏或休眠")
        precondition(detailRows.first?.id == booking.id && detailRows.first?.summary == booking.summary)
        let row = detailRows[1]
        precondition(row.children?.count == 2, "Same-time activities must share one container")
        precondition(row.title == activity.title && row.summary == paper.title)
        precondition(row.endTimestamp == row.timestamp)
        precondition(row.children?.first?.endTimestamp == nextEnd, "Cross-window source coverage must stay with the child")
        if canInspectAccessibility {
            let bookingRow = detailRows[0]
            window.contentView = NSHostingView(rootView: TimelineRow(item: bookingRow, model: detailsModel).padding(8).frame(width: 380))
            detailsModel.toggleSummarySelection()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            let clipboardBeforeSelection = NSPasteboard.general.changeCount
            precondition(performSummaryAction(kAXPressAction, title: bookingRow.title), "Summary must expose a default action")
            precondition(detailsModel.selectedSummaryIDs.contains(bookingRow.id) && NSPasteboard.general.changeCount == clipboardBeforeSelection)
            detailsModel.toggleSummarySelection()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            precondition(performSummaryAction("展开概要", title: bookingRow.title), "Summary must expose an expand action")
            precondition(detailsModel.isExpanded(bookingRow.id))
            precondition(performSummaryAction("编辑摘要", title: bookingRow.title), "Editable summary must expose an edit action")
            precondition(detailsModel.editingSummary?.id == bookingRow.id)
            detailsModel.editingSummary = nil
            detailsModel.toggleExpanded(bookingRow.id)
            print("PASS: native toolbar labels and summary accessibility actions")
        }
        detailsModel.toggleExpanded(row.id)
        let details = NSHostingView(rootView: TimelineRow(item: row, model: detailsModel).padding(8).frame(width: 380))
        window.contentView = details
        window.setContentSize(NSSize(width: 380, height: 620))
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        details.layoutSubtreeIfNeeded()
        precondition(details.fittingSize.height > 180, "Expanded interval must show its child activities")
        if let directory = ProcessInfo.processInfo.environment["COMPUTER_HISTORY_TEST_SCREENSHOTS"] {
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-l", String(window.windowNumber), URL(fileURLWithPath: directory).appendingPathComponent("source-activity-details.png").path]
            try! capture.run()
            capture.waitUntilExit()
            precondition(capture.terminationStatus == 0, "Synthetic window capture failed")
        }
        detailsModel.copySummary(of: row)
        let groupCopy = NSPasteboard.general.string(forType: .string)!
        precondition(groupCopy.contains("迁移示例项目") && groupCopy.contains("阅读示例论文"), "Copy must retain all folded activities")
        precondition(detailsModel.attention == .collectorStopped, "Stopped collector must surface collectorStopped attention")
        let bookingForDelete = detailRows[0]
        detailsModel.deleteTimelineItem(bookingForDelete)
        precondition(detailsModel.lastDeletedRecord?.id == bookingForDelete.deletionID, "Delete must offer immediate undo record")
        detailsModel.undoLastDeletion()
        precondition(detailsModel.lastDeletedRecord == nil, "Undo must clear undo banner")
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        precondition(detailsModel.timelineGroups.flatMap(\.items).contains { $0.id == bookingForDelete.id }, "Undo must restore deleted summary")
        detailsModel.push(.trash)
        detailsModel.push(.reports)
        precondition(detailsModel.routes == [.trash, .reports], "Route stack must preserve navigation order")
        detailsModel.pop()
        precondition(detailsModel.routes == [.trash], "Pop must return to previous route")
        detailsModel.pop()
        precondition(detailsModel.routes.isEmpty, "Pop must clear route stack back to timeline")
        let aside = ActivityFragment.details(files: [memory], activities: activity.sourceIncidental)
        let disclosure = NSHostingView(rootView: IncidentalActivities(details: aside, count: 1, collapsible: true).padding(14).frame(width: 340))
        window.contentView = disclosure
        window.setContentSize(NSSize(width: 340, height: disclosure.fittingSize.height))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let collapsedHeight = disclosure.fittingSize.height
        nativeTestClick(window: window, point: NSPoint(x: 250, y: window.contentLayoutRect.height / 2))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(disclosure.fittingSize.height > collapsedHeight + 20, "The incidental row must expand when clicking beyond its text")
        window.orderOut(nil)
        print("PASS: paginated history, selected copy across pages, and passive and away presentation")
    }
}
