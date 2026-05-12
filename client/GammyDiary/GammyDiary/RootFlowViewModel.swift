import Combine
import Foundation
import Supabase
import SwiftUI

private struct ProfileDisplayNamePatchBody: Encodable {
  let displayName: String
}

enum MeLoadStrategy {
  /// İlk boyama: varsa bellekten göster, sonra ağdan doğrula; ağ hatasında önbellekli UI korunur.
  case staleWhileRevalidate
  /// Mutasyon / retry: önbellekten ana ekran beslenmez; bloklayıcı yükleme.
  case blockingRefresh
}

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
  @Published var invitePrompt: InvitePrompt?
  @Published var activePair: MeResponse.ActivePairDTO?

  /// `/me` veya cache’ten en az bir kez profil uygulandı (soğuk başarısızlıkta onboarding yanlış göstermemek için).
  @Published private(set) var hasAppliedMeSnapshot = false

  /// Ardışık ağ hatalarında sakin retry sonrası Reload yüzeyi; yalnız gerçek oturum hatası çıkışa gider.
  @Published var showUnexpectedMeErrorDialog = false

  private var cachedMeByUserId: [UUID: MeResponse] = [:]
  /// Başarılı `getMe` sonrası sıfırlanır; ardışık transient hata sayısı.
  private var consecutiveMeFetchFailures = 0

  func reset() {
    isLoadingMe = false
    onboardingCompleted = false
    invitePrompt = nil
    profileAvatarURL = nil
    profileEmail = nil
    profileLanguageCode = nil
    activePair = nil
    cachedMeByUserId.removeAll()
    hasAppliedMeSnapshot = false
    consecutiveMeFetchFailures = 0
    showUnexpectedMeErrorDialog = false
  }

  func loadMe(session: Session, strategy: MeLoadStrategy = .blockingRefresh) async {
    let userId = session.user.id

    switch strategy {
    case .blockingRefresh:
      isLoadingMe = true
      defer { isLoadingMe = false }
      await refreshMeFromNetwork(session: session, userId: userId)

    case .staleWhileRevalidate:
      let warmApplied = cachedMeByUserId[userId] != nil
      if let cached = cachedMeByUserId[userId] {
        applyMeSync(cached, session: session)
        isLoadingMe = false
        await applyMeInviteFollowUp(session: session)
      } else {
        isLoadingMe = true
      }

      await refreshMeFromNetwork(session: session, userId: userId)

      if !warmApplied {
        isLoadingMe = false
      }
    }
  }

  func retryMeAfterUnexpectedError(session: Session) async {
    showUnexpectedMeErrorDialog = false
    await loadMe(session: session, strategy: .blockingRefresh)
  }

  private func refreshMeFromNetwork(session: Session, userId: UUID) async {
    do {
      let me = try await getMeWithCalmRetry(session: session)
      cachedMeByUserId[userId] = me
      consecutiveMeFetchFailures = 0
      showUnexpectedMeErrorDialog = false
      await applyMe(me, session: session)
    } catch {
      handleMeRelatedFailure(error)
    }
  }

  private func getMeWithCalmRetry(session: Session) async throws -> MeResponse {
    var lastError: Error?
    for attempt in 0..<3 {
      do {
        return try await APIClient.getMe(session: session)
      } catch {
        if APIClient.isSessionInvalidError(error) {
          throw error
        }
        lastError = error
        let delayMs = [350, 800, 1400][min(attempt, 2)]
        try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
      }
    }
    throw lastError ?? APIClientError.http(-1, nil)
  }

  private func handleMeRelatedFailure(_ error: Error) {
    if APIClient.isSessionInvalidError(error) {
      // `APIClient.request` 401 vb. için zaten `gammySessionInvalid` yayınlar; çift çıkış önlenir.
      return
    }
    consecutiveMeFetchFailures += 1
    showUnexpectedMeErrorDialog = true
  }

  /// Bellek önbelleği veya ilk karede tam ekran spinner’dan kaçınmak için senkron uygula.
  func applyCachedMeIfPresent(session: Session) {
    guard let cached = cachedMeByUserId[session.user.id] else { return }
    applyMeSync(cached, session: session)
    isLoadingMe = false
  }

  private func applyMeSync(_ me: MeResponse, session: Session) {
    activePair = me.activePair
    profileDisplayName = me.profileSettings?.displayName ?? "Member"
    profileAvatarURL = me.profileSettings?.avatarUrl
    profileEmail = me.user?.email ?? session.user.email
    profileLanguageCode = me.profileSettings?.language
    onboardingCompleted = me.profileSettings?.onboardingCompletedAt != nil
    hasAppliedMeSnapshot = true
    if onboardingCompleted {
      if activePair != nil {
        PendingInviteStore.clear()
      }
    } else {
      invitePrompt = nil
    }
  }

  private func applyMeInviteFollowUp(session: Session) async {
    guard onboardingCompleted else { return }
    await evaluatePendingInvite(session: session)
  }

  private func applyMe(_ me: MeResponse, session: Session) async {
    applyMeSync(me, session: session)
    await applyMeInviteFollowUp(session: session)
  }

  func evaluatePendingInvite(session: Session) async {
    if activePair != nil {
      PendingInviteStore.clear()
      return
    }
    guard let code = PendingInviteStore.peek() else { return }
    do {
      let p = try await APIClient.previewInvite(session: session, code: code)
      guard p.valid else {
        PendingInviteStore.clear()
        return
      }
      if !p.inviteeHasActivePair {
        try await APIClient.acceptInvite(session: session, code: code, confirmReplacePair: false)
        PendingInviteStore.clear()
        let me = try await APIClient.getMe(session: session)
        cachedMeByUserId[session.user.id] = me
        consecutiveMeFetchFailures = 0
        showUnexpectedMeErrorDialog = false
        await applyMe(me, session: session)
        return
      }
      invitePrompt = InvitePrompt(
        code: code,
        inviterName: p.inviterDisplayName ?? "Someone",
        inviteeHasActivePair: p.inviteeHasActivePair
      )
    } catch {
      handleMeRelatedFailure(error)
    }
  }

  func clearInvitePrompt() {
    invitePrompt = nil
  }

  /// Sunucuya `display_name` PATCH; başarıda yerel `profileDisplayName` güncellenir.
  func updateProfileDisplayName(session: Session, displayName: String) async {
    let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    let finalName = trimmed.isEmpty ? "Member" : trimmed
    guard finalName != profileDisplayName else { return }
    do {
      try await APIClient.patchSettings(
        session: session,
        body: ProfileDisplayNamePatchBody(displayName: finalName)
      )
      profileDisplayName = finalName
    } catch {
      // Sessiz: hesap ekranında ek yüzey yok; bir sonraki `loadMe` sunucu ile hizalar.
    }
  }

  func updateProfileLanguage(session: Session, language: AppLanguage) async {
    guard language.rawValue != profileLanguageCode else { return }
    do {
      try await APIClient.patchSettings(
        session: session,
        body: ProfileLanguagePatchBody(language: language.rawValue)
      )
      profileLanguageCode = language.rawValue
    } catch {
      // Sessiz kal; bir sonraki `/me` sunucu durumunu geri uygular.
    }
  }

  func applyProfileAvatarURL(_ avatarURL: String?) {
    profileAvatarURL = avatarURL
  }
}

private struct ProfileLanguagePatchBody: Encodable {
  let language: String
}
