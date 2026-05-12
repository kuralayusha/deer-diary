import SwiftUI
import Supabase
import UIKit

/// Ana ekran: arkadaşını davet et + paylaşım linki.
struct HomeInviteView: View {
  let session: Session

  @EnvironmentObject private var root: RootFlowViewModel
  @EnvironmentObject private var localization: AppLocalization
  @State private var inviteCode: String?
  @State private var isLoadingInvite = true
  @State private var loadError: String?
  @State private var enteredInviteCode = ""
  @State private var inviteCodeError: String?
  @State private var isAcceptingInvite = false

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

        Text(localization.string("Invite your partner"))
          .font(GammyTheme.Typography.section)

        Text(
          localization.string("Deer Diary works as a pair. Share your invite link so your partner can join and start your shared diary.")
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
          Button(localization.string("Retry")) {
            Task { await createInvite() }
          }
          .buttonStyle(GammyPrimaryButtonStyle())
        } else if let shareURL {
          if let inviteCode {
            VStack(alignment: .leading, spacing: GammyTheme.Spacing.xs) {
              Text(localization.string("Your invite code"))
                .font(GammyTheme.Typography.footnote)
                .foregroundStyle(GammyTheme.onSurfaceSecondary)
              Text(inviteCode)
                .font(.system(size: 28, weight: .bold, design: .rounded).monospaced())
                .foregroundStyle(GammyTheme.onSurface)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(GammyTheme.Spacing.md)
                .background(
                  RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
                    .fill(GammyTheme.elevatedSurface)
                )
                .overlay(
                  RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
                    .stroke(GammyTheme.outlineVariant, lineWidth: 1)
                )
                .accessibilityHint(localization.string("Select the code to copy it."))
            }
          }

          ShareLink(item: shareURL) {
            Label(localization.string("Share invite link"), systemImage: "square.and.arrow.up")
          }
          .buttonStyle(GammyPrimaryButtonStyle())

          VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
            Text(localization.string("or enter an invite code"))
              .font(GammyTheme.Typography.bodyStrong)
              .foregroundStyle(GammyTheme.onSurface)

            HStack(spacing: GammyTheme.Spacing.sm) {
              TextField(localization.string("Invite code"), text: $enteredInviteCode)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .gammyInputField()
                .overlay(
                  RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
                    .stroke(inviteCodeError == nil ? Color.clear : GammyTheme.error, lineWidth: 1.5)
                )
                .onChange(of: enteredInviteCode) { _, _ in inviteCodeError = nil }

              Button(localization.string("OK")) {
                Task { await acceptEnteredInviteCode() }
              }
              .buttonStyle(GammyCompactSecondaryButtonStyle())
              .disabled(isAcceptingInvite || enteredInviteCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if isAcceptingInvite {
              ProgressView()
                .frame(maxWidth: .infinity, alignment: .center)
            }

            if let inviteCodeError {
              Text(inviteCodeError)
                .font(GammyTheme.Typography.footnote)
                .foregroundStyle(GammyTheme.error)
            }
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

  @MainActor
  private func acceptEnteredInviteCode() async {
    let code = enteredInviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !code.isEmpty else { return }
    inviteCodeError = nil
    isAcceptingInvite = true
    defer { isAcceptingInvite = false }
    do {
      let preview = try await APIClient.previewInvite(session: session, code: code)
      guard preview.valid else {
        inviteCodeError = localization.string("Invite code not found")
        return
      }
      try await APIClient.acceptInvite(
        session: session,
        code: code,
        confirmReplacePair: preview.inviteeHasActivePair
      )
      GammyFeedback.completed()
      await root.loadMe(session: session)
    } catch {
      inviteCodeError = localization.string("Invite code not found")
    }
  }
}
