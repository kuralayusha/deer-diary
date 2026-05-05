import Combine
import Foundation
import Supabase
import SwiftUI

@MainActor
final class RootFlowViewModel: ObservableObject {
  struct InvitePrompt: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let inviterName: String
    let inviteeHasActivePair: Bool
  }

  @Published var isLoadingMe = true
  @Published var profileDisplayName = "Member"
  @Published var profileAvatarURL: String?
  @Published var profileEmail: String?
  @Published var profileLanguageCode: String?
  @Published var onboardingCompleted = false
  @Published var meError: String?
  @Published var invitePrompt: InvitePrompt?
  @Published var activePair: MeResponse.ActivePairDTO?

  func reset() {
    isLoadingMe = false
    onboardingCompleted = false
    meError = nil
    invitePrompt = nil
    profileAvatarURL = nil
    profileEmail = nil
    profileLanguageCode = nil
    activePair = nil
  }

  func loadMe(session: Session) async {
    isLoadingMe = true
    meError = nil
    defer { isLoadingMe = false }
    do {
      let me = try await APIClient.getMe(session: session)
      activePair = me.activePair
      profileDisplayName = me.profileSettings?.displayName ?? "Member"
      profileAvatarURL = me.profileSettings?.avatarUrl
      profileEmail = me.user?.email ?? session.user.email
      profileLanguageCode = me.profileSettings?.language
      onboardingCompleted = me.profileSettings?.onboardingCompletedAt != nil
      if onboardingCompleted {
        if activePair != nil {
          PendingInviteStore.clear()
        }
        await evaluatePendingInvite(session: session)
      } else {
        invitePrompt = nil
      }
    } catch {
      if APIClient.isSessionInvalidError(error) {
        meError = nil
        return
      }
      meError = error.localizedDescription
    }
  }

  func evaluatePendingInvite(session: Session) async {
    if activePair != nil { return }
    guard let code = PendingInviteStore.peek() else { return }
    do {
      let p = try await APIClient.previewInvite(session: session, code: code)
      guard p.valid else {
        PendingInviteStore.clear()
        return
      }
      invitePrompt = InvitePrompt(
        code: code,
        inviterName: p.inviterDisplayName ?? "Someone",
        inviteeHasActivePair: p.inviteeHasActivePair
      )
    } catch {
      if APIClient.isSessionInvalidError(error) {
        meError = nil
        return
      }
      meError = error.localizedDescription
    }
  }

  func clearInvitePrompt() {
    invitePrompt = nil
  }
}
