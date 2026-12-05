import SwiftUI
import AppKit
import ComputerHistoryCore

struct ReportsRegression {
    @MainActor static func main() throws {
        DispatchQueue.global().asyncAfter(deadline: .now() + 90) {
            FileHandle.standardError.write(Data("FAIL: report panel regression exceeded 90 seconds\n".utf8))
            exit(1)
        }
        func stage(_ name: String) { print("REPORTS: " + name); fflush(stdout) }
        stage("synthetic report and panel")
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let period = ReportPeriod(kind: .daily, date: Date())
        let segment = SegmentClock.segmentID(for: period.start.addingTimeInterval(60))
        try ActivityExport.write("""
        ---
        title: Synthetic task
        description: Synthetic description
        generation: model
        applications: []
        ---
        ## Memory summary
        ### 本次活动
        Synthetic activity for copy and export.
        ## Citations
        /synthetic/private/events.jsonl
        """, to: root.appendingPathComponent("memories/" + MemoryWriter.fileName(segmentID: segment)))
        _ = try ReportGenerator(root: root, client: nil).generate(period: period)
        let command = root.appendingPathComponent("report-worker")
        try """
        #!/bin/sh
        [ "$1" = report ] || exit 1
        marker="$(dirname "$0")/report-worker.pid"
        if [ -e "$marker" ]; then exit 0; fi
        echo "$$" > "$marker"
        exec /bin/sleep 30
        """.write(to: command, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
        let model = StatusModel(root: root, commandExecutable: command)
        defer { model.shutdown() }
        func wait(_ pending: () -> Bool) {
            let deadline = Date().addingTimeInterval(5)
            while pending() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            precondition(!pending())
        }
        func verifyCancellation(cancel: () -> Void) throws {
            let marker = root.appendingPathComponent("report-worker.pid")
            let initialReport = model.reportText
            model.generateReport()
            precondition(model.reportBusy && model.reportGenerating)
            wait { ((try? Data(contentsOf: marker).isEmpty) ?? true) }
            let pid = Int32(try String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))!
            precondition(kill(pid, 0) == 0)
            cancel()
            wait { model.reportBusy }
            precondition(kill(pid, 0) == -1 && errno == ESRCH, "Cancelled report process must be reaped")
            precondition(!model.reportGenerating && model.reportError == nil && model.reportMessage == "报告生成已停止")
            precondition(model.reportText == initialReport && !initialReport.isEmpty)
            model.generateReport()
            wait { model.reportBusy || model.reportLoading }
            precondition(model.reportError == nil && model.reportMessage == "报告已生成" && model.reportText == initialReport)
        }
        model.openReports()
        if CommandLine.arguments.contains("--background") {
            model.reportDate = period.start.addingTimeInterval(-3600)
            model.loadReports()
            wait { model.reportLoading }
            precondition(model.reportText.isEmpty && model.reportMaterial.isEmpty)
            model.reportDate = period.start
            model.loadReports()
            wait { model.reportLoading }
            precondition(!model.reportText.isEmpty && model.reportMaterial.isEmpty)
            let savedFile = ActivityReport.url(root: root, period: period)
            let original = try Data(contentsOf: savedFile)
            try Data("invalid report".utf8).write(to: savedFile)
            model.loadReports()
            wait { model.reportLoading }
            precondition(model.reportError?.contains("请重新生成报告") == true)
            try original.write(to: savedFile)
            model.loadReports()
            wait { model.reportLoading }
            let file = root.appendingPathComponent("background.txt")
            model.saveReport(to: file, material: true)
            wait { model.reportBusy }
            let exported = try String(contentsOf: file, encoding: .utf8)
            precondition(exported.contains("Synthetic activity"))
            try verifyCancellation { model.cancelReportGeneration() }
            print("PASS: report-date changes, on-demand material export, cancellation, and retry without a window")
            return
        }
        let view = NSHostingView(rootView: StatusPanel(model: model))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 640),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        let deadline = Date().addingTimeInterval(5)
        while model.reportLoading && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        view.layoutSubtreeIfNeeded()
        precondition(!model.reportText.isEmpty && model.reportMaterial.isEmpty)
        let pasteboard = NSPasteboard.general
        let saved = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        defer {
            pasteboard.clearContents()
            let restored = saved.map { values in
                let item = NSPasteboardItem()
                for (type, data) in values { item.setData(data, forType: type) }
                return item
            }
            pasteboard.writeObjects(restored)
        }
        func click(_ x: CGFloat, _ y: CGFloat) {
            nativeTestClick(window: window, point: NSPoint(x: x, y: y))
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        // The report action row follows the header and date selectors at the top of the fixed-size panel.
        stage("native copy button")
        click(125, 640 - 104)
        precondition(pasteboard.string(forType: .string) == model.reportText, "Copy report button must copy the entire report")
        stage("native stop button")
        try verifyCancellation { click(315, 640 - 104) }
        model.copyReport(material: true)
        let materialDeadline = Date().addingTimeInterval(5)
        while model.reportBusy && Date() < materialDeadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        precondition(model.reportMaterial.contains("Synthetic activity"))
        precondition(pasteboard.string(forType: .string) == model.reportMaterial)
        let output = root.appendingPathComponent("output.txt")
        model.saveReport(to: output, material: true)
        let text = try String(contentsOf: output, encoding: .utf8)
        precondition(text.contains("Synthetic activity") && !text.contains("## ") && !text.contains("/synthetic/private"))
        stage("backup settings")
        model.openSummarySettings()
        model.showsReports = false
        model.settingsTab = .backup
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        model.backupRepository = "example/private-data"
        model.backupEnabled = true
        model.saveBackupSettings()
        precondition(try! BackupSettings.load(root: root)?.enabled == true)
        model.backupEnabled = false
        model.saveBackupSettings()
        precondition(try! BackupSettings.load(root: root)?.enabled == false)
        model.showsSummarySettings = false
        model.showsReports = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        stage("weekly stepping and zero-padded date")
        model.reportKind = .weekly
        let startWeek = ReportPeriod(kind: .weekly, date: model.reportDate)
        model.reportDate = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: model.reportDate)!
        model.loadReports()
        wait { model.reportLoading }
        let prevWeek = ReportPeriod(kind: .weekly, date: model.reportDate)
        precondition(prevWeek.id != startWeek.id, "Weekly stepping must move to a previous week")
        model.reportKind = .daily
        model.reportDate = Date()
        model.loadReports()
        wait { model.reportLoading }
        stage("back navigation")
        click(30, 617)
        precondition(!model.showsReports, "Back button must return to the timeline")
        print("PASS: report panel, native copy and stop buttons, cancellation and retry, AI material, TXT export, optional backup settings, and back navigation")
    }
}
