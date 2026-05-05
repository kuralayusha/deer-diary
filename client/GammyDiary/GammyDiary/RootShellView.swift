import SwiftUI
import Supabase

struct RootShellView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel

  var body: some View {
    Group {
      if root.isLoadingMe {
        ProgressView(String(localized: "Loading…"))
      } else if let err = root.meError {
        VStack(spacing: 16) {
          Text(err)
            .multilineTextAlignment(.center)
            .foregroundStyle(GammyTheme.error)
          if let session = auth.session {
            Button(String(localized: "Retry")) {
              Task { await root.loadMe(session: session) }
            }
            .buttonStyle(.borderedProminent)
            .tint(GammyTheme.primary)
          }
        }
        .padding()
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
    .background(GammyTheme.surface)
  }
}
