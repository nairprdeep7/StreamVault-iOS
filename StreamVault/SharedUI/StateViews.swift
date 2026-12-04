import SwiftUI

public struct OfflineStatusBanner: View {
    @Environment(\.svPalette) private var palette
    let message: String

    public init(message: String = "You're offline. Cached items and history remain available.") {
        self.message = message
    }

    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.warning)
            Text(message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(palette.elevatedCard)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(palette.warning.opacity(0.4), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

public struct ErrorRetryBanner: View {
    @Environment(\.svPalette) private var palette
    let title: String
    let message: String
    let retryAction: () -> Void

    public init(title: String = "Something went wrong", message: String, retryAction: @escaping () -> Void) {
        self.title = title
        self.message = message
        self.retryAction = retryAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(palette.destructive)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Button("Retry", action: retryAction)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(palette.accent)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
            Text(message)
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(14)
        .background(palette.card)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.destructive.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

public struct EmptyCollectionCard: View {
    @Environment(\.svPalette) private var palette
    let icon: String
    let title: String
    let subtitle: String
    let actionTitle: String?
    let action: (() -> Void)?

    public init(
        icon: String,
        title: String,
        subtitle: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(palette.accent)
                .padding(14)
                .background(palette.accentSubtle)
                .clipShape(Circle())

            Text(title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(palette.accent)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(palette.card)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(palette.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

public struct SectionHeaderRow: View {
    @Environment(\.svPalette) private var palette
    let title: String
    let subtitle: String?
    let trailingLabel: String?
    let trailingAction: (() -> Void)?

    public init(
        title: String,
        subtitle: String? = nil,
        trailingLabel: String? = nil,
        trailingAction: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.trailingLabel = trailingLabel
        self.trailingAction = trailingAction
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer()
            if let trailingLabel, let trailingAction {
                Button(action: trailingAction) {
                    Text(trailingLabel)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.accent)
                }
            }
        }
    }
}

public struct SkeletonVideoCard: View {
    @Environment(\.svPalette) private var palette

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.card)
                .aspectRatio(16 / 9, contentMode: .fit)
            HStack(spacing: 10) {
                Circle()
                    .fill(palette.card)
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(palette.card)
                        .frame(height: 14)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(palette.card)
                        .frame(width: 140, height: 11)
                }
            }
        }
        .redacted(reason: .placeholder)
    }
}
