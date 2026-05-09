import SwiftUI
import Supabase

/// Üç adım: dil (yalnızca EN), görünen ad, foto (stub); her Continue `PATCH /api/me/settings`.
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

  private let totalSteps = 3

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
        progressAccessibilityLabel: String(localized: "Profile setup progress"),
        content: { stepContent },
        primaryButtonTitle: step < 2 ? String(localized: "Continue") : String(localized: "Finish"),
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
      .navigationTitle(String(localized: "Set up your profile"))
      .navigationBarTitleDisplayMode(step == 0 ? .large : .inline)
    }
  }

  @ViewBuilder
  private var stepContent: some View {
    Group {
      switch step {
      case 0: languageStep
      case 1: nameStep
      default: photoStep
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
      return String(localized: "Enter your display name to continue.")
    }
    return nil
  }

  private var languageStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(String(localized: "Choose your language"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(String(localized: "English is available for now. More languages will arrive later."))
        .font(GammyTheme.Typography.flowSupporting)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .fixedSize(horizontal: false, vertical: true)

      Picker(String(localized: "Language"), selection: .constant("en")) {
        Text(String(localized: "English")).tag("en")
      }
      .pickerStyle(.inline)
      .disabled(true)
      .accessibilityLabel(String(localized: "Language"))

      Text(String(localized: "You can change this when other languages launch."))
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var nameStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(String(localized: "Tell us your name"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(String(localized: "This is how you’ll appear to your partner and in your diary."))
        .font(GammyTheme.Typography.flowSupporting)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .fixedSize(horizontal: false, vertical: true)

      TextField(String(localized: "Your name"), text: $displayName)
        .focused($isNameFocused)
        .gammyInputField()
        .textContentType(.name)
        .autocorrectionDisabled()
        .submitLabel(.continue)
        .onSubmit { Task { await handleNext() } }

      if !isNameStepValid {
        Text(String(localized: "Enter a display name to continue."))
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.error)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var photoStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
      Text(String(localized: "Add a profile photo"))
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)

      Text(String(localized: "A photo helps your partner recognize you. You can skip changes for now."))
        .font(GammyTheme.Typography.flowSupporting)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .fixedSize(horizontal: false, vertical: true)

      HStack {
        Spacer()
        Circle()
          .strokeBorder(GammyTheme.outlineVariant.opacity(0.85), lineWidth: 1)
          .frame(width: 120, height: 120)
          .overlay {
            Image(systemName: "person.crop.circle.fill")
              .font(.system(size: 56))
              .foregroundStyle(GammyTheme.onSurfaceVariant.opacity(0.45))
          }
        Spacer()
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(String(localized: "Profile photo placeholder"))

      VStack(spacing: GammyTheme.Spacing.sm) {
        Button(String(localized: "Edit")) {}
          .buttonStyle(GammySecondaryButtonStyle())
          .disabled(true)
        Button(String(localized: "Choose new photo")) {}
          .buttonStyle(GammySecondaryButtonStyle())
          .disabled(true)
      }
      .frame(maxWidth: .infinity)

      Text(String(localized: "Photo changes will be available in a future update."))
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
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
        try await APIClient.patchSettings(session: session, body: LanguagePatch(language: "en"))
      case 1:
        let name = trimmedDisplayName.isEmpty ? initialDisplayName : trimmedDisplayName
        try await APIClient.patchSettings(session: session, body: DisplayNamePatch(displayName: name))
      default:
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
