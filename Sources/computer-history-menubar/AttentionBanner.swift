import SwiftUI

enum PanelAttention: Equatable {
    case collectorStopped
    case inputListeningFailed(String)
    case stalled
    case modelFailed(String)
    case timelineError(String)

    var title: String {
        switch self {
        case .collectorStopped: return "后台采集未运行"
        case .inputListeningFailed(let detail): return detail
        case .stalled: return "超过两个段周期未写入，可能卡住或缺少权限"
        case .modelFailed(let error): return "总结请求失败：" + error
        case .timelineError(let error): return error
        }
    }

    var icon: String {
        switch self {
        case .collectorStopped: return "play.circle.fill"
        case .inputListeningFailed, .stalled, .modelFailed: return "exclamationmark.triangle.fill"
        case .timelineError: return "exclamationmark.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .timelineError: return .red
        case .collectorStopped, .inputListeningFailed, .stalled, .modelFailed: return .orange
        }
    }
}

struct AttentionBanner: View {
    let attention: PanelAttention
    @ObservedObject var model: StatusModel

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.sm) {
            Image(systemName: attention.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(attention.tint)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm6) {
                Text(attention.title)
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                actionRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignTokens.Spacing.md10)
        .padding(.vertical, DesignTokens.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md, style: .continuous)
                .fill(attention.tint.opacity(0.1))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.md, style: .continuous)
                        .strokeBorder(attention.tint.opacity(0.25), lineWidth: 0.5)
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("attention-banner")
    }

    @ViewBuilder
    private var actionRow: some View {
        switch attention {
        case .collectorStopped:
            HStack(spacing: DesignTokens.Spacing.sm) {
                Button("开始记录") { model.startCollector() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                    .accessibilityIdentifier("attention-start-collector")
                Button("检查授权") { model.openAccessSettings() }
                    .buttonStyle(.plain)
                    .font(DesignTokens.Typography.captionMedium)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("attention-open-access")
            }
        case .inputListeningFailed:
            Button("检查授权") { model.openAccessSettings() }
                .buttonStyle(.plain)
                .font(DesignTokens.Typography.captionMedium)
                .foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("attention-open-access")
        case .stalled:
            HStack(spacing: DesignTokens.Spacing.sm) {
                Button("查看日志") { model.openLog() }
                    .buttonStyle(.plain)
                    .font(DesignTokens.Typography.captionMedium)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("attention-open-log")
                Button("检查授权") { model.openAccessSettings() }
                    .buttonStyle(.plain)
                    .font(DesignTokens.Typography.captionMedium)
                    .foregroundStyle(.secondary)
            }
        case .modelFailed:
            Button("查看用量") { model.showsUsage = true }
                .buttonStyle(.plain)
                .font(DesignTokens.Typography.captionMedium)
                .foregroundStyle(Color.accentColor)
                .accessibilityIdentifier("attention-open-usage")
        case .timelineError:
            EmptyView()
        }
    }
}
