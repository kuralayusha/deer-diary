import Auth
import SwiftUI

/// Hesap özeti ve çıkış. `GammyAppChrome` içinden push ile açılır (sol üst sistem geri).
struct AccountProfileView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel

  @FocusState private var displayNameFieldFocused: Bool
  @State private var isEditingDisplayName = false
  @State private var draftDisplayName = ""

  var body: some View {
    ScrollView {
      VStack(spacing: 28) {
        ProfileAvatarView(
          avatarURL: root.profileAvatarURL,
          monogram: ProfileMonogram.from(
            displayName: root.profileDisplayName,
            email: root.profileEmail ?? auth.session?.user.email
          ),
          style: .hero
        )
        .padding(.top, 8)

        VStack(alignment: .leading, spacing: 16) {
          displayNameRow()
          if let email = root.profileEmail ?? auth.session?.user.email {
            labeledRow(title: String(localized: "Email"), value: email)
          }
          labeledRow(
            title: String(localized: "Language"),
            value: languageDisplay
          )
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Button {
          Task { await auth.signOut() }
        } label: {
          Text(String(localized: "Sign out"))
        }
        .buttonStyle(GammyPrimaryButtonStyle())
        .disabled(auth.isBusy)
      }
      .padding(24)
    }
    .scrollDismissesKeyboard(.interactively)
    .gammyGlassBackground()
    .navigationTitle(String(localized: "Account"))
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: displayNameFieldFocused) { _, focused in
      guard isEditingDisplayName, !focused else { return }
      commitDisplayNameEdit()
    }
    .onChange(of: isEditingDisplayName) { _, editing in
      guard editing else { return }
      DispatchQueue.main.async {
        displayNameFieldFocused = true
      }
    }
  }

  private var languageDisplay: String {
    guard let code = root.profileLanguageCode?.trimmingCharacters(in: .whitespacesAndNewlines),
      !code.isEmpty
    else {
      return String(localized: "English")
    }
    return code == "en" ? String(localized: "English") : code
  }

  private func displayNameRow() -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(String(localized: "Display name"))
        .font(.caption.weight(.semibold))
        .foregroundStyle(GammyTheme.onSurfaceVariant)
      HStack(alignment: .center, spacing: 10) {
        if isEditingDisplayName {
          TextField(String(localized: "Display name"), text: $draftDisplayName)
            .font(.body)
            .foregroundStyle(GammyTheme.onSurface)
            .textInputAutocapitalization(.words)
            .focused($displayNameFieldFocused)
            .onSubmit { displayNameFieldFocused = false }
        } else {
          Text(root.profileDisplayName)
            .font(.body)
            .foregroundStyle(GammyTheme.onSurface)
            .frame(maxWidth: .infinity, alignment: .leading)
          Button {
            draftDisplayName = root.profileDisplayName
            isEditingDisplayName = true
          } label: {
            Image(systemName: "pencil")
              .font(.body.weight(.semibold))
              .foregroundStyle(GammyTheme.primary)
              .frame(minWidth: 44, minHeight: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(String(localized: "Edit display name"))
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .gammyCard()
  }

  private func commitDisplayNameEdit() {
    guard let session = auth.session else {
      isEditingDisplayName = false
      return
    }
    let trimmed = draftDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
    let finalName = trimmed.isEmpty ? "Member" : trimmed
    isEditingDisplayName = false
    Task {
      await root.updateProfileDisplayName(session: session, displayName: finalName)
    }
  }

  private func labeledRow(title: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(.caption.weight(.semibold))
        .foregroundStyle(GammyTheme.onSurfaceVariant)
      Text(value)
        .font(.body)
        .foregroundStyle(GammyTheme.onSurface)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .gammyCard()
  }
}
