import SwiftUI

enum PanelRoute: Hashable {
    case reports
    case usage
    case trash
    case settings
    case detail
    case editSummary
}

struct PanelBackButton: View {
    var title: String = "返回"
    var helpText: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .bold))
                Text(title)
                    .font(DesignTokens.Typography.footnoteMedium)
            }
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.sm, style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help(helpText ?? title)
    }
}

struct PanelPage<Trailing: View, Content: View>: View {
    let title: String
    var backHelp: String = "返回"
    var backIdentifier: String? = nil
    let onBack: () -> Void
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content

    init(
        title: String,
        backHelp: String = "返回",
        backIdentifier: String? = nil,
        onBack: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.backHelp = backHelp
        self.backIdentifier = backIdentifier
        self.onBack = onBack
        self.trailing = trailing()
        self.content = content()
    }

    init(
        title: String,
        backHelp: String = "返回",
        backIdentifier: String? = nil,
        onBack: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) where Trailing == EmptyView {
        self.init(
            title: title,
            backHelp: backHelp,
            backIdentifier: backIdentifier,
            onBack: onBack,
            trailing: { EmptyView() },
            content: content
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Text(title)
                    .font(DesignTokens.Typography.bodySemibold)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 72)

                HStack(alignment: .center, spacing: DesignTokens.Spacing.sm) {
                    backButton
                    Spacer(minLength: 0)
                    trailing
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.lg14)
            .padding(.vertical, DesignTokens.Spacing.md10)

            Divider().opacity(0.4)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var backButton: some View {
        if let backIdentifier {
            PanelBackButton(helpText: backHelp, action: onBack)
                .accessibilityIdentifier(backIdentifier)
        } else {
            PanelBackButton(helpText: backHelp, action: onBack)
        }
    }
}
