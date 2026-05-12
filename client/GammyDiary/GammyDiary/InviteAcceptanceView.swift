import SwiftUI
import Supabase

struct InviteAcceptanceView: View {
  let prompt: RootFlowViewModel.InvitePrompt
  let session: Session
  let onFinished: () -> Void

  @EnvironmentObject private var localization: AppLocalization
  @State private var isBusy = false
  @State private var errorMessage: String?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if prompt.inviteeHasActivePair {
            Text("!!! \(localization.string("Replace your current pair?"))")
              .font(.title3.weight(.bold))
              .foregroundStyle(GammyTheme.error)

            Text(
              localization.string("You are already connected with someone. Accepting this invite will end that connection and permanently delete the shared diary data tied to it.")
            )
            .font(.body)
            .foregroundStyle(.secondary)
          } else {
            Text(
              localization.string("You’ve been invited")
            )
            .font(.title3.weight(.semibold))

            (Text(verbatim: "\(prompt.inviterName) ")
              + Text(localization.string("invited you to pair on Deer Diary.")))
            .font(.body)
            .foregroundStyle(.secondary)
          }

          if let errorMessage {
            Text(errorMessage)
              .font(.footnote)
              .foregroundStyle(GammyTheme.error)
          }
        }
        .padding()
      }
      .navigationTitle(localization.string("Pair invite"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(localization.string("Not now")) {
            PendingInviteStore.clear()
            onFinished()
          }
          .disabled(isBusy)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(prompt.inviteeHasActivePair ? localization.string("Replace and accept") : localization.string("Accept")) {
            Task { await accept() }
          }
          .disabled(isBusy)
        }
      }
    }
  }

  @MainActor
  private func accept() async {
    errorMessage = nil
    isBusy = true
    defer { isBusy = false }
    do {
      try await APIClient.acceptInvite(
        session: session,
        code: prompt.code,
        confirmReplacePair: prompt.inviteeHasActivePair
      )
      PendingInviteStore.clear()
      onFinished()
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}
