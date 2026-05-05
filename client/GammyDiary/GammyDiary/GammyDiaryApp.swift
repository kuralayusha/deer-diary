import SwiftUI

@main
struct GammyDiaryApp: App {
  @StateObject private var authViewModel = AuthViewModel()
  @StateObject private var rootFlowViewModel = RootFlowViewModel()

  var body: some Scene {
    WindowGroup {
      AppRootView()
        .environmentObject(authViewModel)
        .environmentObject(rootFlowViewModel)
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
