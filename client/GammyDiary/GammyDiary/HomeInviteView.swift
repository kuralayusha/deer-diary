import SwiftUI
import Supabase
import UIKit

/// Ana ekran: arkadaşını davet et + paylaşım linki.
struct HomeInviteView: View {
  let session: Session

  @State private var inviteCode: String?
  @State private var isLoadingInvite = true
  @State private var loadError: String?
  @State private var copyFeedback = false

  private var shareURL: URL? {
    guard let code = inviteCode else { return nil }
    return AppConfig.universalInviteURL(code: code)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
        Image(systemName: "heart.circle.fill")
          .font(.system(size: 44))
          .foregroundStyle(GammyTheme.primary)

        Text(String(localized: "Invite your partner"))
          .font(GammyTheme.Typography.section)

        Text(
          String(
            localized:
              "Gammy Diary works as a pair. Share your invite link so your partner can join and start your shared diary."
          )
        )
        .font(GammyTheme.Typography.body)
        .foregroundStyle(GammyTheme.onSurfaceVariant)

        if isLoadingInvite {
          ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else if let loadError {
          Text(loadError)
            .foregroundStyle(GammyTheme.error)
          Button(String(localized: "Retry")) {
            Task { await createInvite() }
          }
          .buttonStyle(GammyPrimaryButtonStyle())
        } else if let shareURL {
          ShareLink(item: shareURL) {
            Label(String(localized: "Share invite link"), systemImage: "square.and.arrow.up")
          }
          .buttonStyle(GammyPrimaryButtonStyle())

          Button(String(localized: "Copy link")) {
            UIPasteboard.general.string = shareURL.absoluteString
            copyFeedback = true
            GammyFeedback.completed()
            Task {
              try? await Task.sleep(nanoseconds: 1_500_000_000)
              await MainActor.run { copyFeedback = false }
            }
          }
          .buttonStyle(GammySecondaryButtonStyle())

          if copyFeedback {
            Text(String(localized: "Copied"))
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
      }
      .gammyCard()
      .padding(GammyTheme.Spacing.xl)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .gammyGlassBackground()
    .task {
      await createInvite()
    }
  }

  @MainActor
  private func createInvite() async {
    isLoadingInvite = true
    loadError = nil
    defer { isLoadingInvite = false }
    do {
      let code = try await APIClient.createPairInvite(session: session)
      inviteCode = code
    } catch {
      loadError = error.localizedDescription
    }
  }
}
