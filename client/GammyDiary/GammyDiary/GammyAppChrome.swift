import Auth
import SwiftUI

/// Oturum açık ana ekranlar için üst bar: sağda profil; tıklanınca hesap ekranına (push) gider.
struct GammyAppChrome<Content: View>: View {
  private enum BottomTab: Hashable {
    case home
    case create
  }

  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel
  @State private var selectedTab: BottomTab = .home
  @State private var shouldPushCreateFlow = false

  @ViewBuilder var content: () -> Content

  var body: some View {
    NavigationStack {
      Group {
        if let activePair = root.activePair, activePair.pairSetupComplete {
          TabView(selection: $selectedTab) {
              
            Tab(String(localized: "Home"), systemImage: "house.fill", value: .home) {
              content()
            }

            Tab(String(localized: "Create"), systemImage: "book.pages.fill", value: .create, role: .search) {
              Color.clear
                .accessibilityHidden(true)
            }
          }
          .onChange(of: selectedTab) { _, newValue in
            guard newValue == .create else { return }
            GammyFeedback.stepChanged()
            shouldPushCreateFlow = true
            selectedTab = .home
          }
          .navigationDestination(isPresented: $shouldPushCreateFlow) {
            if let session = auth.session {
              DiaryCreationFlowView(session: session, pairId: activePair.id) {
                await root.loadMe(session: session)
              }
            }
          }
        } else {
          content()
        }
      }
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
      .tint(GammyTheme.primary)
    }
  }
}
