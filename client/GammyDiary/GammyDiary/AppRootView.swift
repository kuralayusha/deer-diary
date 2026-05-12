import Combine
import Supabase
import SwiftUI

struct AppRootView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel
  @EnvironmentObject private var localization: AppLocalization

  var body: some View {
    Group {
      if auth.session == nil {
        AuthView()
      } else {
        RootShellView()
      }
    }
    .task(id: auth.session?.accessToken) {
      guard let session = auth.session else {
        root.reset()
        return
      }
      root.applyCachedMeIfPresent(session: session)
      await root.loadMe(session: session, strategy: .staleWhileRevalidate)
    }
    .onReceive(NotificationCenter.default.publisher(for: .gammyPendingInviteStored)) { _ in
      Task { @MainActor in
        guard let session = auth.session, root.onboardingCompleted else { return }
        await root.evaluatePendingInvite(session: session)
      }
    }
    .onChange(of: root.profileLanguageCode) { _, code in
      localization.syncServerLanguageCode(code)
    }
  }
}
