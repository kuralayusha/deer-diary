import SwiftUI
import Supabase

struct ContentView: View {
  @EnvironmentObject private var auth: AuthViewModel

  var body: some View {
    VStack(spacing: 16) {
      Image(systemName: "heart.circle.fill")
        .font(.system(size: 48))
        .foregroundStyle(GammyTheme.primary)

      Text(String(localized: "You’re signed in"))
        .font(.title3.weight(.semibold))

      if let email = auth.session?.user.email {
        Text(email)
          .font(.body)
          .foregroundStyle(.secondary)
      }

      Button(String(localized: "Sign out")) {
        Task { await auth.signOut() }
      }
      .buttonStyle(.borderedProminent)
      .tint(GammyTheme.primary)
      .disabled(auth.isBusy)
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(GammyTheme.surface)
  }
}

#Preview {
  ContentView()
    .environmentObject(AuthViewModel())
}
