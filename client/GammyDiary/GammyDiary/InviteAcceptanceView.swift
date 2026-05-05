import SwiftUI
import Supabase

struct InviteAcceptanceView: View {
  let prompt: RootFlowViewModel.InvitePrompt
  let session: Session
  let onFinished: () -> Void

  @State private var isBusy = false
  @State private var errorMessage: String?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if prompt.inviteeHasActivePair {
            Text("!!! \(String(localized: "Replace your current pair?"))")
              .font(.title3.weight(.bold))
              .foregroundStyle(GammyTheme.error)

            Text(
              String(
                localized:
                  "You are already connected with someone. Accepting this invite will end that connection and permanently delete the shared diary data tied to it."
              )
            )
            .font(.body)
            .foregroundStyle(.secondary)
          } else {
            Text(
              String(localized: "You’ve been invited")
            )
            .font(.title3.weight(.semibold))

            (Text(verbatim: "\(prompt.inviterName) ")
              + Text(String(localized: "invited you to pair on Gammy Diary.")))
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
      .navigationTitle(String(localized: "Pair invite"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "Not now")) {
            PendingInviteStore.clear()
            onFinished()
          }
          .disabled(isBusy)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(prompt.inviteeHasActivePair ? String(localized: "Replace and accept") : String(localized: "Accept")) {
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
