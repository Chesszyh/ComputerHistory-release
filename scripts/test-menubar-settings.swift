import SwiftUI
import AppKit
import ComputerHistoryCore

struct SettingsRegression {
    @MainActor static func main() throws {
        DispatchQueue.global().asyncAfter(deadline: .now() + 90) {
            FileHandle.standardError.write(Data("FAIL: native settings regression exceeded 90 seconds\n".utf8))
            exit(1)
        }
        func stage(_ name: String) { print("SETTINGS: " + name); fflush(stdout) }
        stage("request disclosure")
        _ = NSApplication.shared
        let host = NSHostingView(rootView: RequestDisclosure(title: "原始输入", text: "Synthetic request payload\nSecond line")
            .padding(14).frame(width: 380))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: host.fittingSize.height),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        func click(_ point: NSPoint) { nativeTestClick(window: window, point: point) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let before = host.fittingSize.height
        click(NSPoint(x: 330, y: window.contentLayoutRect.height / 2))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(host.fittingSize.height > before + 20, "Clicking empty space at the right of a request disclosure must expand it")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try ModelSettings(baseURL: URL(string: "http://127.0.0.1:1234/v1")!, model: "synthetic-model",
            requiresAPIKey: false).save(root: root)
        var config = CollectorConfig()
        config.policy.blocklist = [.application("com.apple.Passwords")]
        try config.jsonData().write(to: CollectorConfig.fileURL(rootDirectory: root))
        stage("load synthetic settings")
        let command = root.appendingPathComponent("synthetic-command")
        try "#!/bin/sh\nprintf '%s\\n' \"$@\" >> \"\(root.appendingPathComponent("commands.txt").path)\"\n".write(to: command, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: command.path)
        let model = StatusModel(root: root, commandExecutable: command)
        defer { model.shutdown() }
        model.loadConfigurationDrafts()
        stage("OCR application checkboxes")
        model.collectorDraft.windowTextApplications = ["example.synthetic-ocr"]
        let ocrHost = NSHostingView(rootView: ApplicationListEditor(
            apps: Binding(get: { model.collectorDraft.windowTextApplications }, set: { model.collectorDraft.windowTextApplications = $0 }),
            disabledApps: Binding(get: { model.collectorDraft.windowTextDisabledApplications }, set: { model.collectorDraft.windowTextDisabledApplications = $0 }))
            .frame(width: 340))
        window.contentView = ocrHost
        window.setContentSize(NSSize(width: 340, height: ocrHost.fittingSize.height))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        func clickOCRCheckbox() {
            click(NSPoint(x: 15, y: window.contentLayoutRect.height - 12))
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        clickOCRCheckbox()
        precondition(model.collectorDraft.windowTextDisabledApplications == ["example.synthetic-ocr"], "OCR checkbox must disable the listed application")
        model.saveCollectorConfiguration()
        precondition(try! CollectorConfig.load(rootDirectory: root).windowTextDisabledApplications == ["example.synthetic-ocr"])
        clickOCRCheckbox()
        precondition(model.collectorDraft.windowTextDisabledApplications.isEmpty, "OCR checkbox must re-enable the application")
        model.saveCollectorConfiguration()
        precondition(try! CollectorConfig.load(rootDirectory: root).windowTextApplications == ["example.synthetic-ocr"])
        stage("settings disclosure inserts fields without animation")
        var insertionAnimations: [Bool] = []
        let disclosureHost = NSHostingView(rootView: VStack {
            SettingsDisclosure("端点与认证", animatesExpansion: false) {
                TextField("服务地址", text: .constant("https://example.invalid"))
                    .transaction { insertionAnimations.append($0.animation != nil) }
            }
            Spacer()
        }.padding(14))
        window.contentView = disclosureHost
        window.setContentSize(NSSize(width: 380, height: 640))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        click(NSPoint(x: 80, y: 612))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(!insertionAnimations.isEmpty, "The endpoint field must appear after clicking the disclosure")
        precondition(!insertionAnimations.contains(true), "Endpoint fields must appear without an animated insertion")
        stage("native model form")
        model.openSummarySettings()
        model.settingsTab = .model
        model.showsModelLibrary = true
        let panel = NSHostingView(rootView: StatusPanel(model: model).environment(\.colorScheme, .dark))
        window.contentView = panel
        window.setContentSize(NSSize(width: 380, height: 640))
        window.appearance = NSAppearance(named: .darkAqua)
        stage("model form hosted")
        func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            panel.layoutSubtreeIfNeeded()
        }
        func snapshot(_ name: String) throws {
            guard let directory = ProcessInfo.processInfo.environment["COMPUTER_HISTORY_TEST_SCREENSHOTS"] else { return }
            panel.layoutSubtreeIfNeeded()
            let capture = Process()
            capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-l", String(window.windowNumber), URL(fileURLWithPath: directory).appendingPathComponent(name + ".png").path]
            capture.standardError = FileHandle.nullDevice
            try capture.run()
            capture.waitUntilExit()
            precondition(capture.terminationStatus == 0, "Explicit synthetic-window screenshot failed")
        }
        func fields(_ parent: NSView) -> [NSTextField] {
            (parent as? NSTextField).map { [$0] } ?? parent.subviews.flatMap(fields)
        }
        func popups(_ parent: NSView) -> [NSPopUpButton] {
            (parent as? NSPopUpButton).map { [$0] } ?? parent.subviews.flatMap(popups)
        }
        func edit(_ id: String, value: String) {
            let placeholders = ["model-name": "deepseek-flash", "model-url": "https://api.deepseek.com",
                "model-output-budget": "32768", "model-reasoning": "留空使用服务默认值", "collector-days": "0 表示不按天数清理"]
            guard let field = fields(panel).first(where: { $0.placeholderString == placeholders[id] }) else {
                fatalError("Missing settings field: \(id)")
            }
            field.stringValue = value
            field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
            settle()
        }
        func saveByClick() {
            click(NSPoint(x: 342, y: 25))
            settle()
        }
        settle()
        stage("model form settled")
        try snapshot("model-library")
        let modelField = fields(panel).first { $0.placeholderString == "deepseek-flash" }!
        let fieldFrame = modelField.convert(modelField.bounds, to: panel)
        let modelPopups = popups(panel)
        precondition(modelPopups.count == 3, "Expected model, endpoint and request-format popups")
        let popupFrames = modelPopups.map { $0.convert($0.bounds, to: panel) }
        let reference = popupFrames[0]
        for frame in popupFrames {
            precondition(abs(frame.minX - reference.minX) <= 1 && abs(frame.maxX - reference.maxX) <= 1,
                         "Model popups must share both horizontal edges: \(popupFrames)")
        }
        // macOS 15 exposes the inset text field frame inside its SwiftUI layout bounds.
        precondition(abs(fieldFrame.minX - reference.minX) <= 4 && abs(fieldFrame.maxX - reference.maxX) <= 4,
                     "The model controls must fill the same column: popup \(reference), text field \(fieldFrame)")
        model.modelEndpoints[0].requiresAPIKey = true
        click(NSPoint(x: 80, y: 538))
        settle()
        precondition(fields(panel).contains { $0.placeholderString == "https://api.deepseek.com" })
        try snapshot("model-endpoint")
        click(NSPoint(x: 80, y: 538))
        model.modelEndpoints[0].requiresAPIKey = false
        settle()
        edit("model-name", value: "edited-in-form")
        precondition(model.modelGroups[0].settings.model == "edited-in-form", "Native model field must update the draft")
        stage("model name edited")
        saveByClick()
        stage("model form saved")
        precondition(try! ModelSettings.load(root: root)?.model == "edited-in-form", "Save button must persist the model form")
        precondition(model.modelSettingsError == nil)
        edit("model-reasoning", value: "provider-custom-level")
        saveByClick()
        precondition(try! ModelSettings.load(root: root)?.reasoningEffort == "provider-custom-level")
        edit("model-reasoning", value: "")
        saveByClick()
        precondition(try! ModelSettings.load(root: root)?.reasoningEffort == nil, "Blank effort must remain unspecified")
        edit("model-output-budget", value: "16384")
        model.modelGroups[0].settings.fullInput = true
        saveByClick()
        precondition(try! ModelSettings.load(root: root)?.outputTokenBudget == 16384)
        precondition(try! ModelSettings.load(root: root)?.fullInput == true)
        stage("endpoint validation returns to the offending field")
        let modelFile = root.appendingPathComponent("model.json")
        let savedModel = try Data(contentsOf: modelFile)
        model.addModelEndpoint()
        let invalidEndpointID = model.editingEndpointID
        precondition(model.modelEndpoints.last?.addressError != nil)
        model.settingsTab = .routing
        settle()
        saveByClick()
        precondition(model.settingsTab == .model && model.showsEndpointEditor && model.editingEndpointID == invalidEndpointID)
        precondition(model.modelSettingsError?.contains("服务地址") == true)
        precondition(try! Data(contentsOf: modelFile) == savedModel)
        settle()
        edit("model-url", value: "http://127.0.0.1:4321/v1")
        precondition(model.modelEndpoints.last?.addressError == nil && model.modelSettingsError == nil)
        model.removeEditingModelEndpoint()
        model.showsEndpointEditor = false
        model.modelRoutingMode = .template
        model.settingsTab = .model
        settle()
        saveByClick()
        precondition(model.settingsTab == .routing && model.modelSettingsError?.contains("任务模板") == true)
        precondition(try! Data(contentsOf: modelFile) == savedModel)
        model.modelRoutingMode = .unified
        model.settingsTab = .model
        stage("model group persistence")
        let originalID = model.primaryGroupID
        model.addModelGroup()
        let newID = model.editingGroupID
        model.modelGroups[0].name = "云端模型"
        model.modelGroups[1].name = "本地模型"
        model.modelGroups[1].settings.model = "second-source"
        model.primaryGroupID = newID
        model.fallbackGroupID = originalID
        model.saveModelConfiguration()
        precondition(model.modelSettingsError == nil)
        precondition(try! ModelSettings.load(root: root)?.model == "second-source")
        precondition(try! ModelSettings.load(root: root)?.fallback?.model == "edited-in-form")
        model.loadConfigurationDrafts()
        precondition(model.modelGroups.count == 2 && model.primaryGroupID == newID)
        precondition(model.modelGroups[0].settings.model == "edited-in-form", "Changing selection must retain other groups")
        model.settingsTab = .routing
        settle()
        precondition(!fields(panel).contains { $0.placeholderString == "deepseek-flash" }, "Model fields must stay on the Model tab")
        try snapshot("model-routing")
        let primaryPopup = popups(panel).first { $0.accessibilityLabel() == "主模型" }!
        primaryPopup.menu?.performActionForItem(at: 0)
        settle()
        precondition(model.primaryGroupID == originalID, "The native popup must apply a chosen item")
        primaryPopup.menu?.performActionForItem(at: 1)
        settle()
        precondition(model.primaryGroupID == newID)
        model.fallbackGroupID = originalID
        stage("native task template editor")
        var submitted: ModelTaskTemplate?
        let templateHost = NSHostingView(rootView: TaskTemplateForm(draft: model.newTaskTemplate(),
            models: model.modelGroups, templates: []) { submitted = $0 } cancel: {})
        window.contentView = templateHost
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let nameField = fields(templateHost).first { $0.placeholderString == "例如：日常总结" }!
        nameField.stringValue = "日常总结"
        nameField.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: nameField))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        click(NSPoint(x: 342, y: 615))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        var route = submitted!
        precondition(route.name == "日常总结" && route.tasks.count == 5)
        window.contentView = panel
        settle()
        route.tasks["narrative"] = .init(groupID: originalID, reasoningEffort: "none", outputTokenBudget: 2048)
        model.storeTaskTemplate(route)
        model.modelRoutingMode = .template
        model.saveModelConfiguration()
        model.loadConfigurationDrafts()
        precondition(model.modelRoutingMode == .template && model.selectedTaskTemplateID == route.id)
        settle()
        try snapshot("task-routing")
        precondition(try! ModelGroups.load(root: root).resolved(for: "narrative").outputTokenBudget == 2048)
        model.modelRoutingMode = .unified
        model.saveModelConfiguration()
        precondition(try! ModelGroups.load(root: root).resolved(for: "narrative").model == "second-source")
        precondition(try! ModelGroups.load(root: root).resolved(for: "narrative").outputTokenBudget != 2048)
        model.loadConfigurationDrafts()
        precondition(model.modelRoutingMode == .unified && model.selectedTaskTemplateID == route.id)
        precondition(model.modelTaskTemplates.map(\.id) == [route.id], "Changing modes does not create a migration template")
        route.name = "Renamed synthetic template"
        model.storeTaskTemplate(route)
        model.modelRoutingMode = .template
        model.saveModelConfiguration()
        model.loadConfigurationDrafts()
        precondition(model.selectedTaskTemplate?.name == "Renamed synthetic template")
        precondition(model.primaryGroupID == newID && model.fallbackGroupID == originalID)
        stage("delete saved referenced model groups")
        model.editingGroupID = originalID
        model.removeEditingModelGroup()
        precondition(model.modelGroups.count == 1, "Saved fallback and task model groups must be deletable")
        precondition(model.fallbackGroupID.isEmpty)
        precondition(model.modelTaskTemplates.first?.fallbackGroupID == nil)
        precondition(model.modelTaskTemplates.first?.tasks["narrative"]?.groupID == newID)
        model.removeTaskTemplate()
        model.saveModelConfiguration()
        model.loadConfigurationDrafts()
        precondition(model.modelGroups.count == 1)
        model.addModelGroup()
        model.modelGroups[1].settings.model = "replacement"
        let replacementID = model.editingGroupID
        model.editingGroupID = newID
        model.removeEditingModelGroup()
        precondition(model.primaryGroupID == replacementID)
        model.saveModelConfiguration()
        precondition(model.modelSettingsError == nil)
        model.removeEditingModelGroup()
        precondition(model.modelGroups.count == 1, "Keep the final model group")
        stage("summary deletion and trash")
        try ActivityNarrative(items: [.init(id: "synthetic-delete", timestamp: Date(), title: "Synthetic summary",
            summary: "Synthetic duplicate", apps: [], sourceMemories: [])]).save(root: root)
        model.refreshAll()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let deletionItem = model.timelineGroups.flatMap(\.items).first!
        let deletionHost = NSHostingView(rootView: SummaryDetails(item: deletionItem, model: model).frame(width: 360))
        window.contentView = deletionHost
        window.setContentSize(NSSize(width: 380, height: deletionHost.fittingSize.height))
        settle()
        click(NSPoint(x: 40, y: 16))
        settle()
        precondition(try! TimelineDeletions.load(root: root).ids.contains(deletionItem.deletionID), "Rendered delete button must persist deletion")
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        precondition(model.deletedSummaries.first!.item.summary == deletionItem.summary)
        let record = model.deletedSummaries.first!
        let trashCard = NSHostingView(rootView: TrashRecordCard(record: record, model: model).frame(width: 352))
        window.contentView = trashCard
        window.setContentSize(NSSize(width: 352, height: trashCard.fittingSize.height))
        settle()
        func clickTrashAction(x: CGFloat) {
            click(NSPoint(x: x, y: 20))
            settle()
        }
        clickTrashAction(x: 30)
        precondition(try! TimelineDeletions.load(root: root).ids.isEmpty, "Rendered restore button must restore deleted messages")
        model.deleteTimelineItem(deletionItem)
        settle()
        clickTrashAction(x: 310)
        precondition(try! TimelineDeletions.load(root: root).purgedIDs.contains(deletionItem.deletionID), "Rendered purge button must remove the message permanently from trash")

        model.showsTrash = false
        precondition(try! TimelineDeletions.load(root: root).records.isEmpty, "Purged entries must leave the trash")
        window.contentView = panel
        window.setContentSize(NSSize(width: 380, height: 640))
        stage("timeline mode and recalculation choices")
        model.settingsTab = .timeline
        model.loadTimelineSettings()
        model.timelineMode = .fixedTenMinutes
        settle()
        saveByClick()
        precondition(try! SummarySettings.load(root: root).timelineMode == .fixedTenMinutes)
        precondition(model.showsTimelineRecalculation && !model.timelineRebuilding)
        try snapshot("timeline-mode")
        model.recalculateTimeline(.none)
        precondition(!FileManager.default.fileExists(atPath: root.appendingPathComponent("commands.txt").path), "No recalculation must launch no process")
        for scope in [StatusModel.TimelineRecalculation.today, .all] {
            model.recalculateTimeline(scope)
            let deadline = Date().addingTimeInterval(5)
            while model.timelineRebuilding && Date() < deadline { settle() }
            precondition(!model.timelineRebuilding && model.timelineSettingsError == nil)
        }
        let arguments = try String(contentsOf: root.appendingPathComponent("commands.txt"), encoding: .utf8)
        precondition(arguments.components(separatedBy: "--overwrite").count == 3)
        precondition(arguments.components(separatedBy: "--day").count == 2)
        try "#!/bin/sh\necho $$ > \"\(root.appendingPathComponent("owned-command.pid").path)\"\nexec /bin/sleep 30\n".write(to: command, atomically: true, encoding: .utf8)
        model.recalculateTimeline(.all)
        let startDeadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("owned-command.pid").path)
                && model.timelineRebuilding && Date() < startDeadline { settle() }
        precondition(model.timelineSettingsError == nil, "Owned command failed to start: \(model.timelineSettingsError ?? "")")
        let ownedPID = Int32(try String(contentsOf: root.appendingPathComponent("owned-command.pid"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))!
        model.cancelTimelineRecalculation()
        let cancelDeadline = Date().addingTimeInterval(4)
        while model.timelineRebuilding && Date() < cancelDeadline { settle() }
        precondition(!model.timelineRebuilding && kill(ownedPID, 0) == -1, "Cancel must reap the owned command")
        stage("manual summary editing and explicit selection")
        let memories = root.appendingPathComponent("memories")
        try FileManager.default.createDirectory(at: memories, withIntermediateDirectories: true)
        for minute in [0, 10] {
            let name = String(format: "2020-01-01T00-%02d-00Z-ABCD-10min-memory-summary.md", minute)
            try "---\ntitle: Synthetic activity \(minute)\ndescription: 核对合成文档章节。\n---".write(to: memories.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        model.showsSummarySettings = false
        model.refreshAll(); settle(); settle()
        let items = model.timelineGroups.flatMap(\.items).filter { !$0.memoryFiles.isEmpty }
        precondition(items.count == 2 && model.canEditSummary(items[0]))
        model.editSummary(items[0]); settle()
        precondition(model.editingSummary != nil)
        model.editedTitle = ""; model.saveSummaryEdit()
        precondition(model.editError != nil && model.editingSummary != nil)
        model.editedTitle = "校对报告"; model.editedSummary = "补全合成报告的缺失章节。"
        settle(); try snapshot("summary-editor")
        // Exercise the actual editor's default save button.
        func buttons(_ view: NSView) -> [NSButton] {
            ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap(buttons)
        }
        if let saveButton = buttons(panel).first(where: { $0.accessibilityIdentifier() == "summary-edit-save" || $0.title == "保存" }) {
            let center = saveButton.convert(NSPoint(x: saveButton.bounds.midX, y: saveButton.bounds.midY), to: nil)
            click(center)
            if model.editingSummary != nil { saveButton.performClick(nil) }
        } else {
            click(NSPoint(x: 342, y: 26))
        }
        settle(); settle()
        precondition(model.editingSummary == nil)
        let edited = model.timelineGroups.flatMap(\.items).first { $0.id == items[0].id }!
        precondition(edited.title == "校对报告" && edited.manualEdit == true)
        let clipboard = NSPasteboard.general.string(forType: .string)
        defer {
            NSPasteboard.general.clearContents()
            if let clipboard { NSPasteboard.general.setString(clipboard, forType: .string) }
        }
        model.toggleSummarySelection()
        model.selectSummary(edited); model.selectSummary(items[1])
        settle(); try snapshot("summary-selection")
        model.copySelectedSummaries()
        let copied = NSPasteboard.general.string(forType: .string)!
        precondition(copied.contains("校对报告") && copied.contains(items[1].title) && copied.contains("2020-01-01"))
        precondition(!copied.contains("Synthetic summary"), "Unselected summary must stay out of clipboard")
        model.selectSummary(items[1]); model.copySelectedSummaries()
        precondition(!NSPasteboard.general.string(forType: .string)!.contains(items[1].title))
        model.toggleSummarySelection()
        model.editSummary(edited); model.saveSummaryEdit(restore: true); settle(); settle()
        precondition(try! TimelineEdits.load(root: root).entries.isEmpty)
        var continuous = try SummarySettings.load(root: root); continuous.timelineMode = .continuous
        try continuous.save(root: root); model.refreshAll(); settle(); settle()
        precondition(!model.canEditSummary(items[0]), "Unprocessed source details must remain read-only")
        stage("continuous summary gestures and task corrections")
        let orderedSources = MemoryIndex.load(from: memories).entries.sorted { $0.startedAt < $1.startedAt }
        let originalSources = try orderedSources.map { try Data(contentsOf: $0.fileURL) }
        let generated = orderedSources.enumerated().map { n, source in
            var item = ActivityNarrative.Item(id: "editable-\(n)", timestamp: source.startedAt,
                title: "合成连续活动 \(n)", summary: "核对合成正文。", apps: [], sourceMemories: [source.id])
            item.sourceActivities = [source.id: [1]]; item.taskID = "synthetic-task"
            return item
        }
        try ActivityNarrative(items: generated).save(root: root)
        model.refreshAll(); settle(); settle()
        let continuousItems = model.timelineGroups.flatMap(\.items).flatMap(\.leafItems).filter { $0.id.hasPrefix("editable-") }
        precondition(continuousItems.count == 2 && model.canEditSummary(continuousItems[0]))
        precondition(model.relatedSummaries(continuousItems[0]).count == 1)
        let row = NSHostingView(rootView: TimelineRow(item: continuousItems[0], model: model).padding(8).frame(width: 380))
        window.contentView = row
        window.setContentSize(NSSize(width: 380, height: max(110, row.fittingSize.height)))
        settle()
        nativeTestClick(window: window, point: NSPoint(x: 140, y: window.contentLayoutRect.height - 28))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        precondition(NSPasteboard.general.string(forType: .string)?.contains(continuousItems[0].title) == true,
            "Single click must copy the final summary immediately without double-click delay")
        model.editSummary(continuousItems[0])
        precondition(model.editingSummary?.id == continuousItems[0].id, "Explicit edit action must open editing")
        model.editedTitle = "个人标题"; model.editedSummary = "个人概述"; model.saveSummaryEdit(); settle(); settle()
        precondition(try! Data(contentsOf: orderedSources[0].fileURL) == originalSources[0])
        precondition(try! Data(contentsOf: orderedSources[1].fileURL) == originalSources[1])
        model.correctActivities(.differentTask, items: continuousItems); settle(); settle()
        let separated = model.timelineGroups.flatMap(\.items).flatMap(\.leafItems).filter { $0.id.hasPrefix("editable-") }
        precondition(separated.count == 2 && separated[0].taskID != separated[1].taskID)
        model.undoActivityCorrection(); settle(); settle()
        precondition(try! TimelineCorrections.load(root: root).entries.isEmpty)
        window.contentView = panel; window.setContentSize(NSSize(width: 380, height: 640))
        model.showsSummarySettings = true
        stage("collector form")
        model.settingsTab = .collector
        settle()
        edit("collector-days", value: "6")
        precondition(model.collectorDraft.maxAgeDays == "6", "Native retention field must update the draft")
        saveByClick()
        precondition(try! CollectorConfig.load(rootDirectory: root).retention.maxAgeDays == 6, "Save button must persist the collector form")
        edit("collector-days", value: "invalid")
        saveByClick()
        precondition(model.collectorSettingsError != nil, "Invalid values must remain visible as a form error")
        precondition(try! CollectorConfig.load(rootDirectory: root).retention.maxAgeDays == 6, "Invalid edits must not overwrite valid settings")
        try Data("invalid JSON".utf8).write(to: CollectorConfig.fileURL(rootDirectory: root))
        model.loadConfigurationDrafts()
        precondition(!model.collectorConfigurationLoaded && model.collectorSettingsError?.contains("「config.json」的格式无效") == true)
        model.saveCollectorConfiguration()
        precondition(try! String(contentsOf: CollectorConfig.fileURL(rootDirectory: root), encoding: .utf8) == "invalid JSON",
            "A failed load must not silently replace a user's configuration")
        try Data("invalid JSON".utf8).write(to: modelFile)
        model.loadConfigurationDrafts()
        precondition(!model.modelConfigurationLoaded && model.modelSettingsError?.contains("「model.json」的格式无效") == true)
        stage("backup settings")
        model.settingsTab = .backup
        settle()
        model.backupRepository = "example/synthetic-private"
        model.backupEnabled = true
        saveByClick()
        precondition(try! BackupSettings.load(root: root)?.enabled == true, "Backup settings save button must persist enabled state")
        model.setBackupEnabled(false)
        precondition(try! BackupSettings.load(root: root)?.enabled == false, "Quick toggle must persist disabled state")
        precondition(!model.effectiveBackupEnabled)
        stage("permission setup")
        model.settingsTab = .access
        settle(); settle()
        try snapshot("permissions")
        precondition(model.settingsTab == .access)
        stage("standalone settings window and unsaved detection")
        model.summaryDraft += " 变更"
        precondition(model.hasUnsavedChanges(in: .prompts), "Prompt edit must mark unsaved changes")
        model.openSettingsWindow(tab: .timeline)
        settle()
        let settingsWindow = NSApplication.shared.windows.first { $0.title == "设置" }
        precondition(settingsWindow != nil && settingsWindow!.isVisible, "Standalone settings window must open")
        settingsWindow?.close()
        print("PASS: full-row request disclosure, native model/collector editing, model-group persistence and swap, rendered summary deletion and trash restoration, timeline mode and scoped recalculation, cancellation, native summary editing, selected copy, save buttons, validation, and malformed-file preservation")
    }
}
