import Foundation

extension Notification.Name {
  static let gammyPendingInviteStored = Notification.Name("gammyPendingInviteStored")
}

/// Bekleyen davet kodu (Universal Link veya `gammydiary://invite?code=`).
enum PendingInviteStore {
  private static let key = "gammy.pending_invite_code"

  static func save(_ code: String) {
    let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    UserDefaults.standard.set(trimmed, forKey: key)
    NotificationCenter.default.post(name: .gammyPendingInviteStored, object: nil)
  }

  static func peek() -> String? {
    (UserDefaults.standard.string(forKey: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
  }

  static func clear() {
    UserDefaults.standard.removeObject(forKey: key)
  }
}

private extension String {
  var nilIfEmpty: String? {
    isEmpty ? nil : self
  }
}
