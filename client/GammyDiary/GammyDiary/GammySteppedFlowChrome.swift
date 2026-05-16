import SwiftUI

/// Çok adımlı akışlar için: üstte ilerleme + kaydırılabilir içerik + alt safe area üstünde sabit CTA.
/// İsteğe bağlı sol **Back** (`showsBottomBack`) ve muted ana aksiyon (`primaryUsesMutedStyle`, örn. Skip).
struct GammySteppedFlowChrome<Content: View>: View {
  @EnvironmentObject private var localization: AppLocalization

  let currentStepOneBased: Int
  let totalSteps: Int
  /// Erişilebilirlik için kısa akış adı (ör. "Diary creation progress").
  let progressAccessibilityLabel: String
  @ViewBuilder let content: () -> Content

  let primaryButtonTitle: String
  let isPrimaryDisabled: Bool
  let isPrimaryLoading: Bool
  let onPrimaryTap: () -> Void
  /// Primary buton VoiceOver açıklaması (ör. neden devre dışı).
  var primaryAccessibilityHint: String?

  /// Sol altta kompakt geri; örn. günlük akışında ilk adımda `false`.
  var showsBottomBack: Bool = false
  var onBottomBack: (() -> Void)?
  var isBottomBackDisabled: Bool = false

  /// `true` ise ana buton gri/ikincil görünüm (Skip gibi); `false` ise gradient primary.
  var primaryUsesMutedStyle: Bool = false

  /// İçerik altında geniş şeffaf katman; boş alana dokununca klavye kapanır (`nil` ise eklenmez).
  var onBackgroundTap: (() -> Void)? = nil

  var body: some View {
    VStack(spacing: 0) {
      progressHeader

      GeometryReader { geo in
        ScrollView {
          Group {
            if let onBackgroundTap {
              ZStack(alignment: .topLeading) {
                Color.clear
                  .frame(minHeight: geo.size.height)
                  .contentShape(Rectangle())
                  .onTapGesture(perform: onBackgroundTap)
                paddedScrollContent
              }
            } else {
              paddedScrollContent
            }
          }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .scrollDismissesKeyboard(.interactively)
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      primaryBar
    }
  }

  private var paddedScrollContent: some View {
    content()
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, GammyTheme.Spacing.lg)
      .padding(.top, GammyTheme.Spacing.md)
      .padding(.bottom, GammyTheme.Spacing.xl)
  }

  private var progressHeader: some View {
    GammySegmentedStepProgressBar(
      currentStepOneBased: currentStepOneBased,
      totalSteps: totalSteps,
      accessibilityLabelText: progressAccessibilityLabel,
      accessibilityStepValue: String(
        format: localization.string("Step %lld of %lld"),
        currentStepOneBased,
        totalSteps
      )
    )
    .padding(.horizontal, GammyTheme.Spacing.xl)
    .padding(.top, GammyTheme.Spacing.sm)
    .padding(.bottom, GammyTheme.Spacing.xs)
  }

  private var primaryBar: some View {
    HStack(alignment: .center, spacing: GammyTheme.Spacing.sm) {
      if showsBottomBack {
        Button(action: { onBottomBack?() }) {
          Text(localization.string("Back"))
            .lineLimit(1)
            .minimumScaleFactor(0.9)
        }
        .buttonStyle(GammyCompactSecondaryButtonStyle())
        .disabled(isBottomBackDisabled)
        /// Primary düğüm daha yüksek öncelikte olduğunda dar ekranda Back sıfır genişliğe sıkışıyordu.
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(2)
        .accessibilityLabel(localization.string("Back"))
      }

      Button(action: onPrimaryTap) {
        Group {
          if isPrimaryLoading {
            ProgressView()
              .tint(primaryUsesMutedStyle ? GammyTheme.onSurface : .white)
          } else {
            Text(primaryButtonTitle)
          }
        }
        .frame(maxWidth: .infinity)
      }
      /// `disabled` önce verilmeli; aksi halde iç içe `ButtonStyle` bazen `\.isEnabled` ile gri görünümü kaçırıyordu.
      .disabled(isPrimaryDisabled || isPrimaryLoading)
      .buttonStyle(GammyFlowPrimaryOrMutedButtonStyle(isMuted: primaryUsesMutedStyle))
      .modifier(OptionalAccessibilityHint(hint: primaryAccessibilityHint))
      .layoutPriority(0)
    }
    .padding(.horizontal, GammyTheme.Spacing.xl)
    .padding(.top, GammyTheme.Spacing.md)
    .padding(.bottom, GammyTheme.Spacing.sm)
  }
}

/// Tamamlanan: dolu primary; bulunulan: yarı opak primary; gelmemiş: boş/neutral çerçeve.
private struct GammySegmentedStepProgressBar: View {
  let currentStepOneBased: Int
  let totalSteps: Int
  let accessibilityLabelText: String
  let accessibilityStepValue: String

  private let barHeight: CGFloat = 5
  private let segmentCorner: CGFloat = 4

  var body: some View {
    HStack(spacing: GammyTheme.Spacing.xxs) {
      ForEach(0 ..< totalSteps, id: \.self) { index in
        segment(at: index)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(accessibilityLabelText))
    .accessibilityValue(Text(accessibilityStepValue))
  }

  private func segment(at index: Int) -> some View {
    let activeIndex = currentStepOneBased - 1
    return Group {
      if index < activeIndex {
        RoundedRectangle(cornerRadius: segmentCorner, style: .continuous)
          .fill(GammyTheme.primary)
      } else if index == activeIndex {
        RoundedRectangle(cornerRadius: segmentCorner, style: .continuous)
          .fill(GammyTheme.primary.opacity(0.5))
      } else {
        RoundedRectangle(cornerRadius: segmentCorner, style: .continuous)
          .fill(GammyTheme.surfaceContainerHigh.opacity(0.45))
          .overlay(
            RoundedRectangle(cornerRadius: segmentCorner, style: .continuous)
              .stroke(GammyTheme.outlineVariant.opacity(0.9), lineWidth: 1)
          )
      }
    }
    .frame(height: barHeight)
    .frame(maxWidth: .infinity)
  }
}

private struct OptionalAccessibilityHint: ViewModifier {
  let hint: String?

  func body(content: Content) -> some View {
    Group {
      if let hint, !hint.isEmpty {
        content.accessibilityHint(Text(hint))
      } else {
        content
      }
    }
  }
}
