import Foundation
import Supabase

enum SupabaseAppClient {
  /// `redirectToURL` must use the `gammydiary://` scheme; Supabase Redirect URLs should include `gammydiary://*` (or this exact URL).
  static let shared: SupabaseClient = {
    SupabaseClient(
      supabaseURL: AppConfig.supabaseURL,
      supabaseKey: AppConfig.supabaseAnonKey,
      options: SupabaseClientOptions(
        auth: .init(redirectToURL: AppConfig.oauthRedirectURL)
      )
    )
  }()
}
