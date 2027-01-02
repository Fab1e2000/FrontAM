import FrontAMCore
import SwiftUI

public enum HomeCardPreviewVariant: Equatable, Sendable {
    case dailySongs(
        titleStyle: HomeFeaturedTitleStyle,
        backdropStyle: HomeFeaturedBackdropStyle,
        palette: HomeRibbonPalette? = nil,
        subtitle: String
    )
    case heartMode(style: HomeHeartBackdropStyle)
    case privateRoaming(style: HomeRoamingBackdropStyle)
}

public struct HomeCardPreviewView: View {
    public let variant: HomeCardPreviewVariant
    public var isSelected: Bool = false
    @Environment(\.musicAppName) private var musicAppName
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = true
    @State private var cardWidth: CGFloat = HomeMetrics.heroWidth

    private var scale: CGFloat {
        max(cardWidth, 1) / HomeMetrics.heroWidth
    }

    public init(variant: HomeCardPreviewVariant, isSelected: Bool = false) {
        self.variant = variant
        self.isSelected = isSelected
    }

    public var body: some View {
        let s = scale
        let cardHeight = cardWidth * (HomeMetrics.heroHeight / HomeMetrics.heroWidth)
        let cornerRadius = max(10, (DesignTokens.Radius.heroCard * s).rounded())
        let active = isVisible && scenePhase != .background

        cardSurface(scale: s, cardHeight: cardHeight, isActive: active)
            .aspectRatio(HomeMetrics.heroWidth / HomeMetrics.heroHeight, contentMode: .fit)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _, width in
                if width > 1, abs(cardWidth - width) > 0.5 {
                    cardWidth = width
                }
            }
            .drawingGroup()
            .clipShape(.rect(cornerRadius: cornerRadius))
            .background {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color(.secondarySystemBackground))
                    .shadow(color: .black.opacity(0.14), radius: 10, x: 0, y: 5)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(.black.opacity(0.08), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
            .padding(4)
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: cornerRadius + 4)
                        .strokeBorder(Color.accentColor, lineWidth: 2.5)
                        .allowsHitTesting(false)
                }
            }
            .onScrollVisibilityChange(threshold: 0.01) { isVisible = $0 }
    }

    private func cardSurface(scale s: CGFloat, cardHeight: CGFloat, isActive: Bool) -> some View {
        ZStack {
            backdropView(isActive: isActive)
            previewTypography(scale: s, cardHeight: cardHeight)
            Text(verbatim: musicAppName)
                .font(.system(size: 15 * s, weight: .heavy))
                .tracking(-0.5 * s)
                .scaleEffect(x: 1.2, y: 1, anchor: .trailing)
                .foregroundStyle(.white)
                .padding(.top, 8 * s)
                .padding(.trailing, 11 * s)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func previewTypography(scale s: CGFloat, cardHeight: CGFloat) -> some View {
        switch variant {
        case .dailySongs(let titleStyle, _, _, let subtitle):
            switch titleStyle {
            case .centered:
                ZStack(alignment: .bottomLeading) {
                    Text(HomeQuickAction.dailySongs.title)
                        .font(.system(size: 40 * s, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 16 * s)
                        .padding(.bottom, cardHeight * 0.03)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 13 * s))
                            .featuredArtworkInk()
                            .lineSpacing(4 * s)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding([.leading, .bottom], DesignTokens.Spacing.heroCardInset * s)
                            .padding(.trailing, 14 * s)
                    }
                }
            case .bottomLeading:
                VStack(alignment: .leading, spacing: 2 * s) {
                    Text(HomeQuickAction.dailySongs.title)
                        .font(.system(size: 15 * s, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 13 * s))
                            .featuredArtworkInk()
                            .lineSpacing(4 * s)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding([.leading, .bottom], DesignTokens.Spacing.heroCardInset * s)
                .padding(.trailing, 14 * s)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        case .heartMode:
            standardPlaybackTypography(action: .heartMode, scale: s)
        case .privateRoaming:
            standardPlaybackTypography(action: .privateRoaming, scale: s)
        }
    }

    private func standardPlaybackTypography(action: HomeQuickAction, scale s: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2 * s) {
            Text(action.eyebrow)
                .font(.system(size: 13 * s))
                .featuredArtworkInk()
                .lineLimit(1)
            Text(action.title)
                .font(.system(size: 15 * s, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .multilineTextAlignment(.leading)
        .padding(DesignTokens.Spacing.heroCardInset * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    @ViewBuilder
    private func backdropView(isActive: Bool) -> some View {
        switch variant {
        case .dailySongs(_, let backdropStyle, let palette, _):
            HomeRibbonShaderBackdrop(action: .dailySongs, style: backdropStyle, palette: palette, isActive: isActive)
        case .heartMode(let style):
            PrivateRadarBackdrop(style: style, isActive: isActive)
        case .privateRoaming(let style):
            RoamingFanBackdrop(style: style, isActive: isActive)
        }
    }
}
