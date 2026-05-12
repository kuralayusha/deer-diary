import SwiftUI
import Supabase

/// İki adım: dil ve görünen ad; her Continue `PATCH /api/me/settings`.
struct OnboardingFlowView: View {
  let session: Session
  let initialDisplayName: String
  let onFinished: () async -> Void

  @State private var step = 0
  @State private var displayName: String
  @State private var isBusy = false
  @State private var errorMessage: String?
  @FocusState private var isNameFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject private var localization: AppLocalization

  private let totalSteps = 2

  init(session: Session, initialDisplayName: String, onFinished: @escaping () async -> Void) {
    self.session = session
    self.initialDisplayName = initialDisplayName
    self.onFinished = onFinished
    _displayName = State(initialValue: initialDisplayName)
  }

  var body: some View {
    NavigationStack {
      GammySteppedFlowChrome(
        currentStepOneBased: step + 1,
        totalSteps: totalSteps,
        progressAccessibilityLabel: localization.string("Profile setup progress"),
        content: { stepContent },
        primaryButtonTitle: step < totalSteps - 1 ? localization.string("Continue") : localization.string("Finish"),
        isPrimaryDisabled: primaryDisabled,
        isPrimaryLoading: isBusy,
        onPrimaryTap: { Task { await handleNext() } },
        primaryAccessibilityHint: primaryAccessibilityHint,
        showsBottomBack: step > 0,
        onBottomBack: {
          withAnimation(flowAnimation) {
            step -= 1
            errorMessage = nil
          }
          GammyFeedback.stepChanged()
        },
        isBottomBackDisabled: isBusy,
        onBackgroundTap: {
          isNameFocused = false
          GammyKeyboard.dismiss()
        }
      )
      .animation(flowAnimation, value: step)
      .gammyGlassBackground()
      .navigationTitle(localization.string("Set up your profile"))
      .navigationBarTitleDisplayMode(step == 0 ? .large : .inline)
    }
  }

  @ViewBuilder
  private var stepContent: some View {
    Group {
      switch step {
      case 0: languageStep
      default: nameStep
      }
    }
    .id(step)
    .transition(stepTransition)

    if let errorMessage {
      Text(errorMessage)
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.error)
        .multilineTextAlignment(.leading)
        .padding(.top, GammyTheme.Spacing.md)
        .accessibilityLabel(errorMessage)
    }
  }

  private var flowAnimation: Animation {
    reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.88)
  }

  private var stepTransition: AnyTransition {
    if reduceMotion {
      return .opacity
    }
    return .asymmetric(
      insertion: .move(edge: .trailing).combined(with: .opacity),
      removal: .move(edge: .leading).combined(with: .opacity)
    )
  }

  private var trimmedDisplayName: String {
    displayName.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var isNameStepValid: Bool {
    !trimmedDisplayName.isEmpty
  }

  private var primaryDisabled: Bool {
    if step == 1 { return !isNameStepValid }
    return false
  }

  private var primaryAccessibilityHint: String? {
    if step == 1, !isNameStepValid {
      return localization.string("Enter your display name to continue.")
    }
    return nil
  }

  private var languageStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(localization.string("Choose your language"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(localization.string("You can change the app language now. English remains the primary language."))
        .font(GammyTheme.Typography.flowSupporting)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .fixedSize(horizontal: false, vertical: true)

      VStack(spacing: GammyTheme.Spacing.sm) {
        ForEach(AppLanguage.allCases) { language in
          languageChoiceButton(language)
        }
      }

      Text(localization.string("Language changes apply immediately in the app UI; system permission prompts may still use the device language."))
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func languageChoiceButton(_ language: AppLanguage) -> some View {
    Button {
      localization.setLanguage(language)
      GammyFeedback.stepChanged()
    } label: {
      HStack(spacing: GammyTheme.Spacing.md) {
        Text(language.flag)
          .font(.largeTitle)
        VStack(alignment: .leading, spacing: 3) {
          Text(localization.languageName(language))
            .font(GammyTheme.Typography.bodyStrong)
            .foregroundStyle(GammyTheme.onSurface)
          Text(language.rawValue.uppercased())
            .font(GammyTheme.Typography.footnote)
            .foregroundStyle(GammyTheme.onSurfaceSecondary)
        }
        Spacer()
        if localization.language == language {
          Image(systemName: "checkmark.circle.fill")
            .font(.title3)
            .foregroundStyle(GammyTheme.primary)
        }
      }
      .padding(GammyTheme.Spacing.md)
      .background(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
          .fill(GammyTheme.elevatedSurface.opacity(localization.language == language ? 0.98 : 0.72))
      )
      .overlay(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
          .stroke(
            localization.language == language ? GammyTheme.primary.opacity(0.55) : GammyTheme.outlineVariant.opacity(0.7),
            lineWidth: 1
          )
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(localization.languageName(language)), \(language.rawValue.uppercased())")
  }

  private var nameStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(localization.string("Tell us your name"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(localization.string("This is how you’ll appear to your partner and in your diary."))
        .font(GammyTheme.Typography.flowSupporting)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .fixedSize(horizontal: false, vertical: true)

      TextField(localization.string("Your name"), text: $displayName)
        .focused($isNameFocused)
        .gammyInputField()
        .textContentType(.name)
        .autocorrectionDisabled()
        .submitLabel(.continue)
        .onSubmit { Task { await handleNext() } }

      if !isNameStepValid {
        Text(localization.string("Enter a display name to continue."))
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.error)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @MainActor
  private func handleNext() async {
    guard !primaryDisabled else { return }
    if step == 1, !isNameStepValid { return }
    errorMessage = nil
    isBusy = true
    defer { isBusy = false }
    do {
      switch step {
      case 0:
        try await APIClient.patchSettings(session: session, body: LanguagePatch(language: localization.language.rawValue))
      default:
        let name = trimmedDisplayName.isEmpty ? initialDisplayName : trimmedDisplayName
        try await APIClient.patchSettings(session: session, body: DisplayNamePatch(displayName: name))
        let iso = ISO8601DateFormatter().string(from: Date())
        try await APIClient.patchSettings(session: session, body: OnboardingDonePatch(onboardingCompletedAt: iso))
        await onFinished()
        return
      }
      withAnimation(flowAnimation) {
        step += 1
      }
      GammyFeedback.stepChanged()
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}

private struct LanguagePatch: Encodable {
  let language: String
}

private struct DisplayNamePatch: Encodable {
  let displayName: String
}

private struct OnboardingDonePatch: Encodable {
  let onboardingCompletedAt: String
}
