import SwiftUI
import Supabase

struct RootShellView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel
  @EnvironmentObject private var localization: AppLocalization
  @StateObject private var pairDiaryTimelineStore = PairDiaryTimelineStore()
  @StateObject private var pairDashboardStore = PairDashboardStore()

  private var unexpectedErrorAlertBinding: Binding<Bool> {
    Binding(
      get: { root.showUnexpectedMeErrorDialog },
      set: { root.showUnexpectedMeErrorDialog = $0 }
    )
  }

  var body: some View {
    Group {
      if root.isLoadingMe {
        ProgressView(localization.string("Loading…"))
      } else if auth.session != nil, !root.hasAppliedMeSnapshot {
        Color.clear
      } else if !root.onboardingCompleted, let session = auth.session {
        OnboardingFlowView(session: session, initialDisplayName: root.profileDisplayName) {
          await root.loadMe(session: session)
        }
      } else if let session = auth.session {
        GammyAppChrome {
          if let ap = root.activePair {
            if ap.pairSetupComplete {
              PairDiaryHomeView(session: session, pairId: ap.id)
            } else {
              PairSetupContainerView(session: session, activePair: ap)
            }
          } else {
            HomeInviteView(session: session)
          }
        }
          .environmentObject(pairDiaryTimelineStore)
          .environmentObject(pairDashboardStore)
          .task(id: root.activePair?.id) {
            guard
              AppConfig.shouldEnableLiveServices,
              let pair = root.activePair,
              pair.pairSetupComplete
            else { return }
            await pairDiaryTimelineStore.prefetchInitialCards(session: session, pairId: pair.id)
          }
          .sheet(item: $root.invitePrompt) { prompt in
            InviteAcceptanceView(prompt: prompt, session: session) {
              root.clearInvitePrompt()
              Task { await root.loadMe(session: session) }
            }
            .presentationDetents([.medium, .large])
          }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .gammyGlassBackground()
    .onAppear {
      guard let session = auth.session else { return }
      root.applyCachedMeIfPresent(session: session)
      localization.syncServerLanguageCode(root.profileLanguageCode)
    }
    .onChange(of: root.profileLanguageCode) { _, newValue in
      localization.syncServerLanguageCode(newValue)
    }
    .alert(
      localization.string("Oops, there was an unexpected error!"),
      isPresented: unexpectedErrorAlertBinding
    ) {
      Button(localization.string("Reload")) {
        guard let session = auth.session else { return }
        Task { await root.retryMeAfterUnexpectedError(session: session) }
      }
    } message: {
      Text(
        localization.string(
          "We’re sorry something went wrong on our end. You can try again — if it happens again, you’ll be asked to sign in again."
        )
      )
    }
  }
}
