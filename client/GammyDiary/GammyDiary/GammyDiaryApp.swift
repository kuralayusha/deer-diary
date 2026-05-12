import SwiftUI

@main
struct GammyDiaryApp: App {
  @StateObject private var authViewModel = AuthViewModel()
  @StateObject private var rootFlowViewModel = RootFlowViewModel()
  @StateObject private var appLocalization = AppLocalization()

  var body: some Scene {
    WindowGroup {
      AppRootView()
        .environmentObject(authViewModel)
        .environmentObject(rootFlowViewModel)
        .environmentObject(appLocalization)
        .environment(\.locale, appLocalization.locale)
        .onOpenURL { url in
          if InviteURLRouter.isOAuthCallback(url) {
            authViewModel.handleRedirect(url)
          } else {
            InviteURLRouter.handleNonOAuth(url)
          }
        }
    }
  }
}
