import SwiftUI
import Supabase

/// Çift kuruldu; owner tek sihirbazda milestone + prefs, partner lobiyi butonsuz görür.
struct PairSetupContainerView: View {
  let session: Session
  let activePair: MeResponse.ActivePairDTO

  @EnvironmentObject private var root: RootFlowViewModel
  @State private var phase: Int = 0

  private var currentPair: MeResponse.ActivePairDTO {
    root.activePair ?? activePair
  }

  var body: some View {
    Group {
      switch phase {
      case 0:
        PairSetupLobbyView(activePair: currentPair) {
          phase = 1
        }
      case 1:
        OwnerPairSetupWizardView(session: session, activePair: currentPair, onBackToLobby: { phase = 0 }) {
          Task { await root.loadMe(session: session) }
        }
      default:
        EmptyView()
      }
    }
    .animation(.spring(response: 0.42, dampingFraction: 0.88), value: phase)
    .refreshable {
      await root.loadMe(session: session)
    }
    .task(id: currentPair.id) {
      while !Task.isCancelled, root.activePair?.pairSetupComplete != true {
        try? await Task.sleep(nanoseconds: 10_000_000_000)
        guard !Task.isCancelled else { return }
        await root.loadMe(session: session, strategy: .staleWhileRevalidate)
      }
    }
  }
}

private struct PairSetupLobbyView: View {
  let activePair: MeResponse.ActivePairDTO
  var onOwnerContinue: () -> Void

  @EnvironmentObject private var localization: AppLocalization

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
        Text(localization.string("You’re paired"))
          .font(GammyTheme.Typography.title)

        Text(pairNamesLine)
          .font(.title3)
          .foregroundStyle(GammyTheme.onSurface)

        Text(lobbyMessage)
        .font(GammyTheme.Typography.body)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, GammyTheme.Spacing.xl)
      .padding(.top, GammyTheme.Spacing.md)
      .padding(.bottom, GammyTheme.Spacing.xxl)
    }
    .gammyGlassBackground()
    .navigationTitle(localization.string("Pair setup"))
    .navigationBarTitleDisplayMode(.inline)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Group {
        if activePair.isOwner {
          VStack(spacing: GammyTheme.Spacing.sm) {
            Text(localization.string("You are paired. Let’s start your diary together."))
              .font(GammyTheme.Typography.footnote)
              .foregroundStyle(GammyTheme.onSurfaceSecondary)
              .frame(maxWidth: .infinity, alignment: .leading)
            Button(localization.string("Let’s get started")) {
              GammyFeedback.stepChanged()
              onOwnerContinue()
            }
            .buttonStyle(GammyPrimaryButtonStyle())
            .accessibilityHint(localization.string("Starts setup steps"))
          }
          .padding(.horizontal, GammyTheme.Spacing.xl)
          .padding(.top, GammyTheme.Spacing.md)
          .padding(.bottom, GammyTheme.Spacing.sm)
        }
      }
    }
  }

  private var pairNamesLine: String {
    let a = activePair.displayNameA?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Member"
    let b = activePair.displayNameB?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Member"
    return "\(a) · \(b)"
  }

  private var lobbyMessage: String {
    if activePair.isOwner {
      return localization.string("Finish one quick setup step so your shared diary can start.")
    }
    return localization.string("Your partner is finishing setup. This screen refreshes automatically.")
  }
}

private extension String {
  var nilIfEmpty: String? {
    isEmpty ? nil : self
  }
}

// MARK: - Owner wizard

private struct OwnerPairSetupWizardView: View {
  let session: Session
  let activePair: MeResponse.ActivePairDTO
  var onBackToLobby: () -> Void
  var onFinished: () -> Void

  @State private var step = 0
  @State private var relationshipStart = Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 1)) ?? Date()
  @State private var timezone: String
  @State private var isBusy = false
  @State private var errorMessage: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject private var localization: AppLocalization

  private let totalSteps = 1

  init(
    session: Session,
    activePair: MeResponse.ActivePairDTO,
    onBackToLobby: @escaping () -> Void,
    onFinished: @escaping () -> Void
  ) {
    self.session = session
    self.activePair = activePair
    self.onBackToLobby = onBackToLobby
    self.onFinished = onFinished
    _timezone = State(
      initialValue: TimeZone.current.identifier
    )
  }

  private var flowAnimation: Animation {
    reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.88)
  }

  private var ownerPrimaryDisabled: Bool {
    timezone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var ownerPrimaryAccessibilityHint: String? {
    if ownerPrimaryDisabled {
      return localization.string("Device timezone is required to finish setup.")
    }
    return nil
  }

  var body: some View {
    GammySteppedFlowChrome(
      currentStepOneBased: step + 1,
      totalSteps: totalSteps,
      progressAccessibilityLabel: localization.string("Pair setup progress"),
      content: { stepScrollContent },
      primaryButtonTitle: step < totalSteps - 1 ? localization.string("Continue") : localization.string("Finish"),
      isPrimaryDisabled: ownerPrimaryDisabled,
      isPrimaryLoading: isBusy,
      onPrimaryTap: {
        Task { await handlePrimaryTap() }
      },
      primaryAccessibilityHint: ownerPrimaryAccessibilityHint,
      showsBottomBack: true,
      onBottomBack: {
        if step > 0 {
          withAnimation(flowAnimation) {
            step -= 1
            errorMessage = nil
          }
          GammyFeedback.stepChanged()
        } else {
          onBackToLobby()
        }
      },
      isBottomBackDisabled: isBusy
    )
    .animation(flowAnimation, value: step)
    .gammyGlassBackground()
    .navigationTitle(navigationTitleForStep)
    .navigationBarTitleDisplayMode(.inline)
  }

  private var navigationTitleForStep: String {
    switch step {
    case 0:
      return localization.string("Relationship")
    default:
      return localization.string("Relationship")
    }
  }

  @ViewBuilder
  private var stepScrollContent: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
      Group {
        switch step {
        default:
          relationshipStartStep
        }
      }
      .id(step)
      .transition(
        reduceMotion
          ? .opacity
          : .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
          )
      )

      if let errorMessage {
        Text(errorMessage)
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.error)
      }
    }
  }

  private var relationshipStartStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(localization.string("When did you start dating?"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(
        localization.string(
          "Pick the day your relationship began. You can fine-tune details later in settings."
        )
      )
      .font(GammyTheme.Typography.flowSupporting)
      .foregroundStyle(GammyTheme.onSurfaceSecondary)
      .fixedSize(horizontal: false, vertical: true)

      DatePicker(
        localization.string("Relationship start"),
        selection: $relationshipStart,
        displayedComponents: .date
      )
      .labelsHidden()
      .datePickerStyle(.graphical)
      .accessibilityLabel(localization.string("Relationship start date"))
    }
  }

  @MainActor
  private func handlePrimaryTap() async {
    guard !ownerPrimaryDisabled else { return }
    errorMessage = nil
    switch step {
    case totalSteps - 1:
      isBusy = true
      defer { isBusy = false }
      do {
        try await postMilestones()
        try await APIClient.patchPairDiarySettings(
          session: session,
          pairId: activePair.id,
          defaultTimezone: timezone,
          revealTiming: nil,
          revealDelayDays: nil,
          completePrefs: true
        )
        GammyFeedback.completed()
        onFinished()
      } catch {
        errorMessage = error.localizedDescription
      }
    default:
      withAnimation(flowAnimation) {
        step += 1
      }
      GammyFeedback.stepChanged()
    }
  }

  private func postMilestones() async throws {
    let milestones: [APIClient.MilestoneInput] = [
      .init(milestoneType: "relationship_start", occurredOn: Self.formatLocalDay(relationshipStart), title: nil),
    ]
    try await APIClient.postPairMilestonesSetup(session: session, pairId: activePair.id, milestones: milestones)
  }

  private static func formatLocalDay(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
    guard let y = c.year, let m = c.month, let d = c.day else { return "1970-01-01" }
    return String(format: "%04d-%02d-%02d", y, m, d)
  }

}
