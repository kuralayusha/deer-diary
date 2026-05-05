import SwiftUI
import Supabase

/// Üç adım: dil (yalnızca EN), görünen ad, foto (stub); her Next `PATCH /api/me/settings`.
struct OnboardingFlowView: View {
  let session: Session
  let initialDisplayName: String
  let onFinished: () async -> Void

  @State private var step = 0
  @State private var displayName: String
  @State private var isBusy = false
  @State private var errorMessage: String?
  @FocusState private var isNameFocused: Bool

  init(session: Session, initialDisplayName: String, onFinished: @escaping () async -> Void) {
    self.session = session
    self.initialDisplayName = initialDisplayName
    self.onFinished = onFinished
    _displayName = State(initialValue: initialDisplayName)
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
          Text(String(localized: "Step \(step + 1) of 3"))
            .font(GammyTheme.Typography.footnote.weight(.semibold))
            .foregroundStyle(GammyTheme.onSurfaceVariant)
          ProgressView(value: Double(step + 1), total: 3)
            .tint(GammyTheme.primary)
            .accessibilityLabel(String(localized: "Profile setup progress"))
            .accessibilityValue(String(localized: "Step \(step + 1) of 3"))
        }
        .padding(.horizontal, GammyTheme.Spacing.xl)
        .padding(.top, GammyTheme.Spacing.sm)

        Group {
          switch step {
          case 0: languageStep
          case 1: nameStep
          default: photoStep
          }
        }
        .id(step)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, GammyTheme.Spacing.lg)
        .padding(.top, GammyTheme.Spacing.xl)
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: step)

        if let errorMessage {
          Text(errorMessage)
            .font(GammyTheme.Typography.footnote)
            .foregroundStyle(GammyTheme.error)
            .multilineTextAlignment(.center)
            .padding(.horizontal)
        }

        Button(action: { Task { await handleNext() } }) {
          if isBusy {
            ProgressView()
              .tint(.white)
          } else {
            Text(step < 2 ? String(localized: "Next") : String(localized: "Finish"))
          }
        }
        .buttonStyle(GammyPrimaryButtonStyle())
        .disabled(isBusy)
        .padding(GammyTheme.Spacing.xl)
      }
      .gammyGlassBackground()
      .navigationTitle(String(localized: "Set up your profile"))
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  private var languageStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(String(localized: "Language"))
        .font(GammyTheme.Typography.section)
      Text(String(localized: "English is available for now."))
        .foregroundStyle(GammyTheme.onSurfaceVariant)
      Picker(String(localized: "Language"), selection: .constant("en")) {
        Text(String(localized: "English")).tag("en")
      }
      .pickerStyle(.inline)
      .disabled(true)
    }
    .gammyCard()
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var nameStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(String(localized: "Display name"))
        .font(GammyTheme.Typography.section)
      TextField(String(localized: "Your name"), text: $displayName)
        .focused($isNameFocused)
        .gammyInputField()
        .textContentType(.name)
        .autocorrectionDisabled()
    }
    .gammyCard()
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var photoStep: some View {
    VStack(spacing: GammyTheme.Spacing.lg) {
      Text(String(localized: "Profile photo"))
        .font(GammyTheme.Typography.section)
        .frame(maxWidth: .infinity, alignment: .leading)

      Circle()
        .fill(GammyTheme.surfaceContainerHigh)
        .frame(width: 120, height: 120)
        .overlay {
          Image(systemName: "person.crop.circle.fill")
            .font(.system(size: 72))
            .foregroundStyle(GammyTheme.onSurfaceVariant.opacity(0.5))
        }

      VStack(spacing: 10) {
        Button(String(localized: "Edit")) {}
          .buttonStyle(GammySecondaryButtonStyle())
          .disabled(true)
        Button(String(localized: "Choose new photo")) {}
          .buttonStyle(GammySecondaryButtonStyle())
          .disabled(true)
      }
      .padding(.top, 8)

      Text(String(localized: "Photo changes will be available in a future update."))
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
    .gammyCard()
  }

  @MainActor
  private func handleNext() async {
    errorMessage = nil
    isBusy = true
    defer { isBusy = false }
    do {
      switch step {
      case 0:
        try await APIClient.patchSettings(session: session, body: LanguagePatch(language: "en"))
      case 1:
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? initialDisplayName : trimmed
        try await APIClient.patchSettings(session: session, body: DisplayNamePatch(displayName: name))
      default:
        let iso = ISO8601DateFormatter().string(from: Date())
        try await APIClient.patchSettings(session: session, body: OnboardingDonePatch(onboardingCompletedAt: iso))
        await onFinished()
        return
      }
      withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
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
