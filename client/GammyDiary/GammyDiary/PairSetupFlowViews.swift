import SwiftUI
import Supabase

/// Çift kuruldu; owner tek sihirbazda milestone + prefs, partner lobiyi butonsuz görür.
struct PairSetupContainerView: View {
  let session: Session
  let activePair: MeResponse.ActivePairDTO

  @EnvironmentObject private var root: RootFlowViewModel
  @State private var phase: Int = 0

  var body: some View {
    Group {
      switch phase {
      case 0:
        PairSetupLobbyView(activePair: activePair) {
          phase = 1
        }
      case 1:
        OwnerPairSetupWizardView(session: session, activePair: activePair, onBackToLobby: { phase = 0 }) {
          Task { await root.loadMe(session: session) }
        }
      default:
        EmptyView()
      }
    }
    .animation(.spring(response: 0.42, dampingFraction: 0.88), value: phase)
  }
}

private struct PairSetupLobbyView: View {
  let activePair: MeResponse.ActivePairDTO
  var onOwnerContinue: () -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
        Text(String(localized: "You’re paired"))
          .font(GammyTheme.Typography.title)

        Text(pairNamesLine)
          .font(.title3)
          .foregroundStyle(GammyTheme.onSurface)

        Text(
          String(
            localized:
              "The person who sent the invite finishes a short setup so your shared diary can start."
          )
        )
        .font(GammyTheme.Typography.body)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, GammyTheme.Spacing.xl)
      .padding(.top, GammyTheme.Spacing.md)
      .padding(.bottom, GammyTheme.Spacing.xxl)
    }
    .gammyGlassBackground()
    .navigationTitle(String(localized: "Pair setup"))
    .navigationBarTitleDisplayMode(.inline)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Group {
        if activePair.isOwner {
          VStack(spacing: GammyTheme.Spacing.sm) {
            Button(String(localized: "Continue")) {
              GammyFeedback.stepChanged()
              onOwnerContinue()
            }
            .buttonStyle(GammyPrimaryButtonStyle())
            .accessibilityHint(String(localized: "Starts setup steps"))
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
}

private extension String {
  var nilIfEmpty: String? {
    isEmpty ? nil : self
  }
}

// MARK: - Owner wizard (4 steps)

private struct OwnerPairSetupWizardView: View {
  let session: Session
  let activePair: MeResponse.ActivePairDTO
  var onBackToLobby: () -> Void
  var onFinished: () -> Void

  @State private var step = 0
  @State private var relationshipStart = Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 1)) ?? Date()
  @State private var anniversary = Date()
  @State private var timezone: String
  @State private var revealTiming: String
  @State private var revealDelayDays: Int
  @State private var isBusy = false
  @State private var errorMessage: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let totalSteps = 4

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
      initialValue: activePair.diarySettings?.defaultTimezone ?? TimeZone.current.identifier
    )
    _revealTiming = State(initialValue: activePair.diarySettings?.revealTiming ?? "instant")
    _revealDelayDays = State(initialValue: activePair.diarySettings?.revealDelayDays ?? 0)
  }

  private var flowAnimation: Animation {
    reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.88)
  }

  /// Zorunlu seçimler boşsa Continue/Finish devre dışı (şimdilik yalnızca saat dilimi metni).
  private var ownerPrimaryDisabled: Bool {
    switch step {
    case 2:
      return timezone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    default:
      return false
    }
  }

  private var ownerPrimaryAccessibilityHint: String? {
    if step == 2, ownerPrimaryDisabled {
      return String(localized: "Choose a default timezone to continue.")
    }
    return nil
  }

  var body: some View {
    GammySteppedFlowChrome(
      currentStepOneBased: step + 1,
      totalSteps: totalSteps,
      progressAccessibilityLabel: String(localized: "Pair setup progress"),
      content: { stepScrollContent },
      primaryButtonTitle: step < totalSteps - 1 ? String(localized: "Continue") : String(localized: "Finish"),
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
      return String(localized: "Relationship")
    case 1:
      return String(localized: "Anniversary")
    case 2:
      return String(localized: "Timezone")
    default:
      return String(localized: "Reveals")
    }
  }

  @ViewBuilder
  private var stepScrollContent: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
      Group {
        switch step {
        case 0:
          relationshipStartStep
        case 1:
          anniversaryStep
        case 2:
          timezoneStep
        default:
          revealStep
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
      Text(String(localized: "When did you start dating?"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(
        String(
          localized: "Pick the day your relationship began. You can fine-tune details later in settings."
        )
      )
      .font(GammyTheme.Typography.flowSupporting)
      .foregroundStyle(GammyTheme.onSurfaceSecondary)
      .fixedSize(horizontal: false, vertical: true)

      DatePicker(
        String(localized: "Relationship start"),
        selection: $relationshipStart,
        displayedComponents: .date
      )
      .labelsHidden()
      .datePickerStyle(.graphical)
      .accessibilityLabel(String(localized: "Relationship start date"))
    }
  }

  private var anniversaryStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(String(localized: "Anniversary"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(
        String(
          localized: "We’ll use this for yearly reminders. Choose the month and day you celebrate."
        )
      )
      .font(GammyTheme.Typography.flowSupporting)
      .foregroundStyle(GammyTheme.onSurfaceSecondary)
      .fixedSize(horizontal: false, vertical: true)

      DatePicker(
        String(localized: "Anniversary date"),
        selection: $anniversary,
        displayedComponents: .date
      )
      .labelsHidden()
      .datePickerStyle(.graphical)
      .accessibilityLabel(String(localized: "Anniversary date"))
    }
  }

  private var timezoneStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(String(localized: "Default diary timezone"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(
        String(
          localized: "Entries use this timezone for “today” and reminders. Pick where you usually write."
        )
      )
      .font(GammyTheme.Typography.flowSupporting)
      .foregroundStyle(GammyTheme.onSurfaceSecondary)
      .fixedSize(horizontal: false, vertical: true)

      Picker(String(localized: "Timezone"), selection: $timezone) {
        ForEach(Self.commonTimezones, id: \.self) { id in
          Text(id).tag(id)
        }
      }
      .pickerStyle(.menu)
    }
  }

  private var revealStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
      Text(String(localized: "When entries become visible"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(
        String(
          localized: "Control how soon your partner can read new entries, and optionally add a short delay."
        )
      )
      .font(GammyTheme.Typography.flowSupporting)
      .foregroundStyle(GammyTheme.onSurfaceSecondary)
      .fixedSize(horizontal: false, vertical: true)

      VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
        Text(String(localized: "Reveal timing"))
          .font(GammyTheme.Typography.flowCardTitle)
        Picker(String(localized: "Reveal timing"), selection: $revealTiming) {
          Text(String(localized: "Instant")).tag("instant")
          Text(String(localized: "After one week")).tag("after_1_week")
          Text(String(localized: "After one year")).tag("after_1_year")
        }
        .pickerStyle(.menu)
      }

      Stepper(value: $revealDelayDays, in: 0 ... 60, step: 1) {
        VStack(alignment: .leading, spacing: GammyTheme.Spacing.xs) {
          Text(String(localized: "Days before mutual read (0 = off)"))
            .font(GammyTheme.Typography.bodyStrong)
          Text("\(revealDelayDays) \(String(localized: "days"))")
            .font(GammyTheme.Typography.footnote)
            .foregroundStyle(GammyTheme.onSurfaceSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, GammyTheme.Spacing.xs)
      }
      .accessibilityLabel(String(localized: "Reveal delay"))
      .accessibilityValue(Text("\(revealDelayDays)"))
    }
  }

  @MainActor
  private func handlePrimaryTap() async {
    guard !ownerPrimaryDisabled else { return }
    errorMessage = nil
    switch step {
    case 1:
      isBusy = true
      defer { isBusy = false }
      do {
        try await postMilestones()
        GammyFeedback.stepChanged()
        withAnimation(flowAnimation) { step += 1 }
      } catch {
        errorMessage = error.localizedDescription
      }
    case totalSteps - 1:
      isBusy = true
      defer { isBusy = false }
      do {
        try await APIClient.patchPairDiarySettings(
          session: session,
          pairId: activePair.id,
          defaultTimezone: timezone,
          revealTiming: revealTiming,
          revealDelayDays: revealDelayDays,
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
      .init(milestoneType: "anniversary", occurredOn: Self.formatLocalDay(anniversary), title: nil),
    ]
    try await APIClient.postPairMilestonesSetup(session: session, pairId: activePair.id, milestones: milestones)
  }

  private static func formatLocalDay(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
    guard let y = c.year, let m = c.month, let d = c.day else { return "1970-01-01" }
    return String(format: "%04d-%02d-%02d", y, m, d)
  }

  private static let commonTimezones: [String] = {
    var ids = TimeZone.knownTimeZoneIdentifiers.sorted()
    let preferred = ["UTC", "Europe/Istanbul", "Europe/London", "America/New_York", "America/Los_Angeles", "Asia/Tokyo"]
    var seen = Set<String>()
    var out: [String] = []
    for p in preferred where ids.contains(p) {
      out.append(p)
      seen.insert(p)
    }
    for id in ids where !seen.contains(id) {
      out.append(id)
      seen.insert(id)
    }
    return out
  }()
}
