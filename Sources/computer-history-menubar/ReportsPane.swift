import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ComputerHistoryCore

struct ReportsPane: View {
    @ObservedObject var model: StatusModel

    private var stepComponent: Calendar.Component {
        model.reportKind == .daily ? .day : .weekOfYear
    }

    private var canStepForward: Bool {
        guard let next = Calendar.current.date(byAdding: stepComponent, value: 1, to: model.reportDate) else { return false }
        return ReportPeriod(kind: model.reportKind, date: next).start <= Date()
    }

    private var isCurrentPeriod: Bool {
        let current = ReportPeriod(kind: model.reportKind, date: Date())
        let selected = ReportPeriod(kind: model.reportKind, date: model.reportDate)
        return current.id == selected.id
    }

    private func shiftPeriod(_ delta: Int) {
        guard let target = Calendar.current.date(byAdding: stepComponent, value: delta, to: model.reportDate) else { return }
        if delta > 0, ReportPeriod(kind: model.reportKind, date: target).start > Date() { return }
        model.reportDate = target
        model.loadReports()
    }

    var body: some View {
        PanelPage(
            title: "日报、周报与导出",
            backHelp: "返回主面板",
            backIdentifier: "reports-back",
            onBack: { model.showsReports = false },
            trailing: {
                Button { model.loadReports() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(DesignTokens.Typography.footnoteMedium)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.sm, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)
                .disabled(model.reportBusy)
                .help("刷新报告")
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: DesignTokens.Spacing.sm) {
                Picker("报告", selection: Binding(get: { model.reportKind }, set: { model.reportKind = $0; model.loadReports() })) {
                    ForEach(ReportKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)

                HStack(spacing: 3) {
                    Button { shiftPeriod(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(DesignTokens.Typography.captionSemibold)
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .background(
                                RoundedRectangle(cornerRadius: DesignTokens.Radius.xs, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                            )
                    }
                    .buttonStyle(.plain)
                    .help(model.reportKind == .daily ? "前一天" : "上一周")
                    .accessibilityIdentifier("report-prev-period")

                    ReportDateField(date: Binding(get: { model.reportDate }, set: { model.reportDate = $0; model.loadReports() }))
                        .fixedSize()

                    Button { shiftPeriod(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(DesignTokens.Typography.captionSemibold)
                            .foregroundStyle(canStepForward ? .secondary : .tertiary)
                            .frame(width: 20, height: 20)
                            .background(
                                RoundedRectangle(cornerRadius: DesignTokens.Radius.xs, style: .continuous)
                                    .fill(Color.primary.opacity(0.04))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canStepForward)
                    .help(model.reportKind == .daily ? "后一天" : "下一周")
                    .accessibilityIdentifier("report-next-period")

                    if !isCurrentPeriod {
                        Button(model.reportKind == .daily ? "今天" : "本周") {
                            model.reportDate = Date()
                            model.loadReports()
                        }
                        .buttonStyle(.plain)
                        .font(DesignTokens.Typography.captionMedium)
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 2)
                        .help(model.reportKind == .daily ? "回到今天" : "回到本周")
                    }
                }
            }
            .disabled(model.reportBusy)
            HStack(spacing: DesignTokens.Spacing.sm) {
                Button(model.reportText.isEmpty ? "生成报告" : "重新生成") { model.generateReport() }
                    .disabled(model.reportBusy || model.reportLoading)
                    .accessibilityIdentifier("report-generate")
                Button("复制报告") { model.copyReport(material: false) }
                    .disabled(model.reportText.isEmpty || model.reportBusy)
                    .accessibilityIdentifier("report-copy")
                Spacer()
                if model.reportGenerating {
                    Button("停止生成") { model.cancelReportGeneration() }
                        .accessibilityIdentifier("report-cancel")
                    ProgressView().controlSize(.small)
                } else if model.reportBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Menu("更多") {
                        Button("复制给 AI 的材料") { model.copyReport(material: true) }
                            .disabled(model.reportBusy || model.reportLoading)
                        Divider()
                        Button("导出报告 (Markdown)…") { save(material: false, format: "md") }
                            .disabled(model.reportText.isEmpty)
                        Button("导出报告 (TXT)…") { save(material: false, format: "txt") }
                            .disabled(model.reportText.isEmpty)
                        Divider()
                        Button("导出活动材料 (Markdown)…") { save(material: true, format: "md") }
                        Button("导出活动材料 (TXT)…") { save(material: true, format: "txt") }
                    }
                    .fixedSize()
                    .disabled(model.reportBusy || model.reportLoading)
                    .accessibilityIdentifier("report-more-actions")
                }
            }.controlSize(.small)

            if let error = model.reportError {
                ScrollView { Text(error).foregroundStyle(.red).textSelection(.enabled) }.frame(maxHeight: 65)
            } else if let message = model.reportMessage {
                Text(message).foregroundStyle(.secondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if model.reportKind == .weekly {
                        Text(ReportPeriod(kind: .weekly, date: model.reportDate).title)
                            .font(DesignTokens.Typography.captionMedium)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.top, 8)
                            .accessibilityIdentifier("report-weekly-range")
                    }
                    if model.reportText.isEmpty {
                        Text(model.reportLoading ? "正在读取报告…" : model.reportBusy ? "正在准备报告…" : "尚无报告。可从「更多」复制活动材料，或点击「生成报告」。")
                            .font(DesignTokens.Typography.footnote).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    } else {
                        ReportDocument(text: model.reportText).textSelection(.enabled).padding(8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.primary.opacity(0.03))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .font(DesignTokens.Typography.footnote)
            .padding(14)
        }
    }

    private func save(material: Bool, format: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == "txt" ? .plainText : UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = ReportPeriod(kind: model.reportKind, date: model.reportDate).id + (material ? "-material" : "") + "." + format
        if panel.runModal() == .OK, let url = panel.url { model.saveReport(to: url, material: material) }
    }
}

private struct ReportDateField: View {
    @Binding var date: Date
    @State private var showsPicker = false

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy MM dd"
        return f
    }()

    private var labelText: String {
        Self.formatter.string(from: date)
    }

    var body: some View {
        Button {
            showsPicker.toggle()
        } label: {
            Text(labelText)
                .font(DesignTokens.Typography.monoCaption)
                .foregroundStyle(.primary)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.xs, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.xs, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("日期")
        .accessibilityValue(labelText)
        .accessibilityIdentifier("report-date-field")
        .popover(isPresented: $showsPicker, arrowEdge: .bottom) {
            DatePicker(
                "选择日期",
                selection: Binding(
                    get: { date },
                    set: { newDate in
                        date = newDate
                        showsPicker = false
                    }
                ),
                in: ...Date(),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            .padding(10)
        }
    }
}

struct ReportDocument: View {
    let text: String
    private var sections: [(heading: String, content: String)] {
        var result: [(String, String)] = []
        var heading = "报告"; var content: [String] = []
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("# ") || line.hasPrefix("## ") || line.hasPrefix("### ") {
                if !content.isEmpty { result.append((heading, content.joined(separator: "\n"))) }
                heading = String(line.drop(while: { $0 == "#" || $0 == " " })); content = []
            } else { content.append(line) }
        }
        if !content.isEmpty { result.append((heading, content.joined(separator: "\n"))) }
        return result
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                SectionBlock(heading: section.heading, content: section.content)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
