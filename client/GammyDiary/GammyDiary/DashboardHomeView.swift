import SwiftUI

/// Pair ana ekranında ilk sekme; ileride özet / widget alanı genişletilebilir.
struct DashboardHomeView: View {
  var body: some View {
    Text(String(localized: "Dashboard"))
      .font(.title.weight(.semibold))
      .foregroundStyle(GammyTheme.onSurface)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .gammyGlassBackground()
  }
}

#Preview {
  DashboardHomeView()
}
