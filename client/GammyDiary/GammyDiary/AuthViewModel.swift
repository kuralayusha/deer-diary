import AuthenticationServices
import Combine
import CryptoKit
import Foundation
import Supabase

@MainActor
final class AuthViewModel: ObservableObject {
  @Published private(set) var session: Session?
  @Published var errorMessage: String?
  @Published var isBusy = false
  /// Çıkış sonrası Auth ekranında tek seferlik bilgi (OK ile kapanır).
  @Published var showReloginRequiredModal = false

  /// Ön izlemede `SupabaseAppClient.shared` tetiklenmesin diye hesaplı; canlıda tek örnek.
  private var client: SupabaseClient { SupabaseAppClient.shared }
  private var authListenTask: Task<Void, Never>?
  private var sessionInvalidObserver: Any?
  private var reloginRequiredObserver: Any?

  init() {
    if AppConfig.isRunningInPreviews {
      session = nil
      return
    }

    session = client.auth.currentSession
    authListenTask = Task { @MainActor in
      await listenAuth()
    }

    sessionInvalidObserver = NotificationCenter.default.addObserver(
      forName: .gammySessionInvalid,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        await self?.signOutPresentingReloginModal()
      }
    }

    reloginRequiredObserver = NotificationCenter.default.addObserver(
      forName: .gammyReloginRequired,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        await self?.signOutPresentingReloginModal()
      }
    }
  }

  deinit {
    authListenTask?.cancel()
    if let sessionInvalidObserver {
      NotificationCenter.default.removeObserver(sessionInvalidObserver)
    }
    if let reloginRequiredObserver {
      NotificationCenter.default.removeObserver(reloginRequiredObserver)
    }
  }

  func acknowledgeReloginRequiredModal() {
    showReloginRequiredModal = false
  }

  /// API 401 / geçersiz JWT veya ardışık `/me` hatası — çıkış + girişte kısa uyarı.
  private func signOutPresentingReloginModal() async {
    errorMessage = nil
    showReloginRequiredModal = true
    do {
      try await client.auth.signOut()
    } catch {
      // Yerel oturumu yine de temizle.
    }
    session = nil
  }

  private func listenAuth() async {
    for await (_, sess) in client.auth.authStateChanges {
      session = sess
      if sess != nil { errorMessage = nil }
      if let sess {
        await bootstrapIfNeeded(sess)
      }
    }
  }

  /// Ensures `profiles` / `profile_settings` exist via Next API after sign-in.
  private func bootstrapIfNeeded(_ session: Session) async {
    do {
      try await APIClient.bootstrapProfile(session: session)
    } catch {
      // Non-fatal: user can retry from a later screen; surface softly in debug.
      #if DEBUG
        print("Bootstrap profile failed:", error.localizedDescription)
      #endif
    }
    await syncProfileWithSession(session)
  }

  /// IANA timezone from device (ör. `Europe/Berlin`); Google avatar + provider flags.
  private func syncProfileWithSession(_ session: Session) async {
    let user = session.user
    let tz = TimeZone.current.identifier
    let primary = Self.primaryAuthProvider(for: user)
    let avatarURL = Self.googleProfilePictureURL(for: user)

    do {
      try await client
        .from("profiles")
        .update(ProfilesPrimaryPayload(primary_auth_provider: primary))
        .eq("id", value: user.id)
        .execute()
    } catch {
      #if DEBUG
        print("profiles sync failed:", error.localizedDescription)
      #endif
    }

    do {
      let rows: [ProfileSettingsIanaRow] = try await client
        .from("profile_settings")
        .update(IanaOnlyPayload(iana_timezone: tz))
        .eq("user_id", value: user.id)
        .select("user_id,iana_timezone")
        .execute()
        .value
      if rows.isEmpty {
        throw NSError(
          domain: "GammyDiary.ProfileSync",
          code: 1,
          userInfo: [NSLocalizedDescriptionKey: "profile_settings update affected 0 rows (RLS?)"]
        )
      }
      #if DEBUG
        print("iana_timezone synced:", tz, "→ db:", rows[0].iana_timezone)
      #endif
    } catch {
      #if DEBUG
        print("Supabase iana_timezone sync failed:", error.localizedDescription)
      #endif
      do {
        try await APIClient.patchIanaTimezone(session: session, ianaTimezone: tz)
        #if DEBUG
          print("iana_timezone synced via Next API")
        #endif
      } catch {
        #if DEBUG
          print("Next API iana_timezone sync failed:", error.localizedDescription)
        #endif
      }
    }

    if let avatarURL {
      do {
        try await client
          .from("profile_settings")
          .update(AvatarOnlyPayload(avatar_url: avatarURL))
          .eq("user_id", value: user.id)
          .execute()
      } catch {
        #if DEBUG
          print("avatar_url sync failed:", error.localizedDescription)
        #endif
      }
    }
  }

  private static func primaryAuthProvider(for user: User) -> String {
    let ids = user.identities ?? []
    if ids.contains(where: { $0.provider == "google" }) { return "google" }
    if ids.contains(where: { $0.provider == "apple" }) { return "apple" }
    return "email"
  }

  private static func googleProfilePictureURL(for user: User) -> String? {
    for key in ["avatar_url", "picture"] {
      if let s = user.userMetadata[key]?.stringValue, !s.isEmpty { return s }
    }
    guard let google = user.identities?.first(where: { $0.provider == "google" }),
      let data = google.identityData
    else { return nil }
    for key in ["avatar_url", "picture"] {
      if let s = data[key]?.stringValue, !s.isEmpty { return s }
    }
    return nil
  }

  func handleRedirect(_ url: URL) {
    client.auth.handle(url)
  }

  func clearError() {
    errorMessage = nil
  }

  func signInEmail(email: String, password: String) async {
    isBusy = true
    defer { isBusy = false }
    do {
      _ = try await client.auth.signIn(email: email, password: password)
      session = try await client.auth.session
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func signUpEmail(email: String, password: String) async {
    isBusy = true
    defer { isBusy = false }
    do {
      let response = try await client.auth.signUp(email: email, password: password)
      if let sess = response.session {
        session = sess
      } else {
        errorMessage =
          "Account created. If email confirmation is enabled, check your inbox to finish sign-in."
      }
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func signInWithGoogle() async {
    isBusy = true
    defer { isBusy = false }
    do {
      _ = try await client.auth.signInWithOAuth(provider: .google)
      session = try await client.auth.session
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func signInWithApple(idToken: String, rawNonce: String, fullName: PersonNameComponents?) async {
    isBusy = true
    defer { isBusy = false }
    do {
      _ = try await client.auth.signInWithIdToken(
        credentials: OpenIDConnectCredentials(
          provider: .apple,
          idToken: idToken,
          nonce: rawNonce
        )
      )

      if let fullName {
        var parts: [String] = []
        if let g = fullName.givenName { parts.append(g) }
        if let f = fullName.familyName { parts.append(f) }
        let joined = parts.joined(separator: " ")
        if !joined.isEmpty {
          let name = joined
          _ = try await client.auth.update(
            user: UserAttributes(
              data: [
                "full_name": .string(name),
                "given_name": .string(fullName.givenName ?? ""),
                "family_name": .string(fullName.familyName ?? ""),
              ]
            )
          )
        }
      }

      session = try await client.auth.session
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func signOut() async {
    isBusy = true
    defer { isBusy = false }
    do {
      try await client.auth.signOut()
      session = nil
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  /// Random nonce for Sign in with Apple (raw) — send same value to Supabase as `nonce`.
  static func makeAppleNonce() -> String {
    UUID().uuidString.replacingOccurrences(of: "-", with: "")
  }

  /// Apple expects the `nonce` on `ASAuthorizationAppleIDRequest` to be a SHA-256 hash of the raw nonce, base64-encoded.
  static func appleHashedNonce(forRawNonce raw: String) -> String {
    let data = Data(SHA256.hash(data: Data(raw.utf8)))
    return data.base64EncodedString()
  }
}

private struct ProfilesPrimaryPayload: Encodable {
  let primary_auth_provider: String
}

private struct IanaOnlyPayload: Encodable {
  let iana_timezone: String
}

private struct AvatarOnlyPayload: Encodable {
  let avatar_url: String
}

private struct ProfileSettingsIanaRow: Decodable {
  let user_id: UUID
  let iana_timezone: String
}
