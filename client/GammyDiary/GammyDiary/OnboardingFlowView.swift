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

  init(session: Session, initialDisplayName: String, onFinished: @escaping () async -> Void) {
    self.session = session
    self.initialDisplayName = initialDisplayName
    self.onFinished = onFinished
    _displayName = State(initialValue: initialDisplayName)
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        ProgressView(value: Double(step + 1), total: 3)
          .tint(GammyTheme.primary)
          .padding(.horizontal, 24)
          .padding(.top, 12)

        Group {
          switch step {
          case 0: languageStep
          case 1: nameStep
          default: photoStep
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 20)
        .padding(.top, 24)

        if let errorMessage {
          Text(errorMessage)
            .font(.footnote)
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
              .font(.body.weight(.semibold))
          }
        }
        .buttonStyle(.borderedProminent)
        .tint(GammyTheme.primary)
        .disabled(isBusy)
        .padding(24)
      }
      .background(GammyTheme.surface)
      .navigationTitle(String(localized: "Set up your profile"))
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  private var languageStep: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(String(localized: "Language"))
        .font(.title3.weight(.semibold))
      Text(String(localized: "English is available for now."))
        .foregroundStyle(.secondary)
      Picker(String(localized: "Language"), selection: .constant("en")) {
        Text(String(localized: "English")).tag("en")
      }
      .pickerStyle(.inline)
      .disabled(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var nameStep: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(String(localized: "Display name"))
        .font(.title3.weight(.semibold))
      TextField(String(localized: "Your name"), text: $displayName)
        .textFieldStyle(.roundedBorder)
        .textContentType(.name)
        .autocorrectionDisabled()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var photoStep: some View {
    VStack(spacing: 20) {
      Text(String(localized: "Profile photo"))
        .font(.title3.weight(.semibold))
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
          .buttonStyle(.bordered)
          .disabled(true)
        Button(String(localized: "Choose new photo")) {}
          .buttonStyle(.bordered)
          .disabled(true)
      }
      .padding(.top, 8)

      Text(String(localized: "Photo changes will be available in a future update."))
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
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
      step += 1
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
