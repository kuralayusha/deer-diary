import Auth
import SwiftUI

/// Oturum açık ana ekranlar için üst bar: sağda profil; tıklanınca hesap ekranına (push) gider.
struct GammyAppChrome<Content: View>: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel

  @ViewBuilder var content: () -> Content

  var body: some View {
    NavigationStack {
      if let activePair = root.activePair, activePair.pairSetupComplete {
        TabView {
          content()
            .tabItem {
              Label(".search", systemImage: "magnifyingglass")
            }
        }
      } else {
        content()
          .toolbarBackground(GammyTheme.surface, for: .navigationBar)
          .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              NavigationLink {
                AccountProfileView()
              } label: {
                ProfileAvatarView(
                  avatarURL: root.profileAvatarURL,
                  monogram: ProfileMonogram.from(
                    displayName: root.profileDisplayName,
                    email: root.profileEmail ?? auth.session?.user.email
                  ),
                  style: .toolbar
                )
              }
              .buttonStyle(.plain)
              .accessibilityLabel(String(localized: "Account"))
            }
          }
      }
    }
  }
}
