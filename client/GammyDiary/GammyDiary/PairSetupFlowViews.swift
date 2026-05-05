import Auth
import SwiftUI
import Supabase

/// Çift kuruldu; owner milestone + prefs stepper, partner lobiyi butonsuz görür.
struct PairSetupContainerView: View {
  let session: Session
  let activePair: MeResponse.ActivePairDTO

  @EnvironmentObject private var root: RootFlowViewModel
  @State private var phase: Int = 0

  var body: some View {
    Group {
      switch phase {
      case 0:
        PairSetupLobbyView(session: session, activePair: activePair) {
          phase = 1
        }
      case 1:
        OwnerMilestoneSetupView(session: session, pairId: activePair.id, onBack: { phase = 0 }) {
          phase = 2
        }
      case 2:
        OwnerDiaryPrefsSetupView(session: session, activePair: activePair, onBack: { phase = 1 }) {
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
  let session: Session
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
        .foregroundStyle(GammyTheme.onSurfaceVariant)

        if activePair.isOwner {
          Button(String(localized: "Complete pair setup")) {
            GammyFeedback.stepChanged()
            onOwnerContinue()
          }
          .buttonStyle(GammyPrimaryButtonStyle())
          .accessibilityHint(String(localized: "Starts setup steps"))
        }
      }
      .gammyCard()
      .padding(GammyTheme.Spacing.xl)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .gammyGlassBackground()
    .navigationTitle(String(localized: "Pair setup"))
    .navigationBarTitleDisplayMode(.inline)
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

private struct PairSetupProgressView: View {
  let current: Int

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(String(localized: "Setup progress"))
        .font(.caption.weight(.semibold))
        .foregroundStyle(GammyTheme.onSurfaceVariant)
      ProgressView(value: Double(current), total: 2)
        .tint(GammyTheme.primary)
        .accessibilityLabel(String(localized: "Pair setup progress"))
        .accessibilityValue(String(localized: "Step \(current) of 2"))
    }
  }
}

private struct OwnerMilestoneSetupView: View {
  let session: Session
  let pairId: UUID
  var onBack: () -> Void
  var onFinished: () -> Void

  @State private var relationshipStart = Calendar.current.date(from: DateComponents(year: 2024, month: 1, day: 1)) ?? Date()
  @State private var anniversary = Date()
  @State private var isBusy = false
  @State private var errorMessage: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.xl) {
        PairSetupProgressView(current: 1)
        Text(String(localized: "Relationship milestones"))
          .font(GammyTheme.Typography.section)

        Text(String(localized: "Relationship start"))
          .font(.headline)
        DatePicker("", selection: $relationshipStart, displayedComponents: .date)
          .labelsHidden()
          .datePickerStyle(.graphical)
          .padding(.top, -8)

        Text(String(localized: "Anniversary"))
          .font(.headline)
        DatePicker("", selection: $anniversary, displayedComponents: .date)
          .labelsHidden()
          .datePickerStyle(.graphical)
          .padding(.top, -8)

        if let errorMessage {
          Text(errorMessage).foregroundStyle(GammyTheme.error)
        }

        Button(String(localized: "Continue")) {
          Task { await submit() }
        }
        .buttonStyle(GammyPrimaryButtonStyle())
        .disabled(isBusy)
      }
      .gammyCard()
      .padding(GammyTheme.Spacing.xl)
    }
    .gammyGlassBackground()
    .navigationTitle(String(localized: "Step 1 of 2"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button(String(localized: "Back")) { onBack() }
      }
    }
  }

  @MainActor
  private func submit() async {
    errorMessage = nil
    isBusy = true
    defer { isBusy = false }
    let milestones: [APIClient.MilestoneInput] = [
      .init(milestoneType: "relationship_start", occurredOn: Self.formatLocalDay(relationshipStart), title: nil),
      .init(milestoneType: "anniversary", occurredOn: Self.formatLocalDay(anniversary), title: nil),
    ]
    do {
      try await APIClient.postPairMilestonesSetup(session: session, pairId: pairId, milestones: milestones)
      GammyFeedback.stepChanged()
      onFinished()
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  private static func formatLocalDay(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
    guard let y = c.year, let m = c.month, let d = c.day else { return "1970-01-01" }
    return String(format: "%04d-%02d-%02d", y, m, d)
  }
}

private struct OwnerDiaryPrefsSetupView: View {
  let session: Session
  let activePair: MeResponse.ActivePairDTO
  var onBack: () -> Void
  var onFinished: () -> Void

  @State private var timezone: String
  @State private var revealTiming: String
  @State private var revealDelayDays: Int
  @State private var isBusy = false
  @State private var errorMessage: String?

  init(session: Session, activePair: MeResponse.ActivePairDTO, onBack: @escaping () -> Void, onFinished: @escaping () -> Void) {
    self.session = session
    self.activePair = activePair
    self.onBack = onBack
    self.onFinished = onFinished
    _timezone = State(
      initialValue: activePair.diarySettings?.defaultTimezone ?? TimeZone.current.identifier
    )
    _revealTiming = State(initialValue: activePair.diarySettings?.revealTiming ?? "instant")
    _revealDelayDays = State(initialValue: activePair.diarySettings?.revealDelayDays ?? 0)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.xl) {
        PairSetupProgressView(current: 2)
        Text(String(localized: "Diary preferences"))
          .font(GammyTheme.Typography.section)

        Text(String(localized: "Default timezone"))
          .font(.headline)
        Picker(String(localized: "Timezone"), selection: $timezone) {
          ForEach(Self.commonTimezones, id: \.self) { id in
            Text(id).tag(id)
          }
        }
        .pickerStyle(.menu)

        Text(String(localized: "Reveal timing"))
          .font(.headline)
        Picker(String(localized: "Reveal timing"), selection: $revealTiming) {
          Text(String(localized: "Instant")).tag("instant")
          Text(String(localized: "After one week")).tag("after_1_week")
          Text(String(localized: "After one year")).tag("after_1_year")
        }
        .pickerStyle(.menu)

        Stepper(value: $revealDelayDays, in: 0 ... 60, step: 1) {
          VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: "Days before mutual read (0 = off)"))
            Text("\(revealDelayDays) \(String(localized: "days"))")
              .font(.caption)
              .foregroundStyle(GammyTheme.onSurfaceVariant)
          }
        }
        .accessibilityLabel(String(localized: "Reveal delay"))
        .accessibilityValue(Text("\(revealDelayDays)"))
        .onChange(of: revealDelayDays) { _, _ in
          GammyFeedback.stepChanged()
        }

        if let errorMessage {
          Text(errorMessage).foregroundStyle(GammyTheme.error)
        }

        Button(String(localized: "Finish setup")) {
          Task { await submit() }
        }
        .buttonStyle(GammyPrimaryButtonStyle())
        .disabled(isBusy)
      }
      .gammyCard()
      .padding(GammyTheme.Spacing.xl)
    }
    .gammyGlassBackground()
    .navigationTitle(String(localized: "Step 2 of 2"))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button(String(localized: "Back")) { onBack() }
      }
    }
  }

  @MainActor
  private func submit() async {
    errorMessage = nil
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
