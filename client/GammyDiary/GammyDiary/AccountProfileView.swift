import Auth
import SwiftUI

/// Hesap özeti ve çıkış. `GammyAppChrome` içinden push ile açılır (sol üst sistem geri).
struct AccountProfileView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel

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
          labeledRow(
            title: String(localized: "Display name"),
            value: root.profileDisplayName
          )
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
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(GammyTheme.primary)
        .disabled(auth.isBusy)
      }
      .padding(24)
    }
    .background(GammyTheme.surface)
    .navigationTitle(String(localized: "Account"))
    .navigationBarTitleDisplayMode(.inline)
  }

  private var languageDisplay: String {
    guard let code = root.profileLanguageCode?.trimmingCharacters(in: .whitespacesAndNewlines),
      !code.isEmpty
    else {
      return String(localized: "English")
    }
    return code == "en" ? String(localized: "English") : code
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
    .padding(16)
    .background(
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(GammyTheme.surfaceContainerHigh.opacity(0.85))
    )
  }
}
