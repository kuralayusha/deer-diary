import Foundation

enum InviteURLRouter {
  /// Supabase OAuth dönüşü (`gammydiary://auth-callback`).
  static func isOAuthCallback(_ url: URL) -> Bool {
    guard url.scheme?.caseInsensitiveCompare("gammydiary") == .orderedSame else { return false }
    if url.host?.caseInsensitiveCompare("auth-callback") == .orderedSame { return true }
    return url.path.lowercased().contains("auth-callback")
  }

  static func handleNonOAuth(_ url: URL) {
    if let code = parseInviteCode(url) {
      PendingInviteStore.save(code)
    }
  }

  static func parseInviteCode(_ url: URL) -> String? {
    if url.scheme?.caseInsensitiveCompare("gammydiary") == .orderedSame,
      url.host?.caseInsensitiveCompare("invite") == .orderedSame
    {
      return URLComponents(url: url, resolvingAgainstBaseURL: false)?
        .queryItems?
        .first { $0.name == "code" }?
        .value?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .nilIfEmpty
    }

    if url.scheme == "https" || url.scheme == "http" {
      let parts = url.path.split(separator: "/").map(String.init)
      if let idx = parts.firstIndex(of: "invite"), parts.count > idx + 1 {
        return parts[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
      }
      return URLComponents(url: url, resolvingAgainstBaseURL: false)?
        .queryItems?
        .first { $0.name == "code" }?
        .value?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .nilIfEmpty
    }

    return nil
  }
}

private extension String {
  var nilIfEmpty: String? {
    isEmpty ? nil : self
  }
}
