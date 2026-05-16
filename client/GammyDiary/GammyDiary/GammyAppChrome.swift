import Auth
import SwiftUI

/// Oturum açık ana ekranlar için üst bar: sağda profil; tıklanınca hesap ekranına (push) gider.
struct GammyAppChrome<Content: View>: View {
  private enum BottomTab: Hashable {
    case home
    case diary
    case create
  }

  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel
  @EnvironmentObject private var localization: AppLocalization
  @State private var selectedTab: BottomTab = .home
  @State private var shouldPushCreateFlow = false
  @State private var diaryCreationInitialDate: String?
  @State private var diaryCreationViewerIanaTimezone: String?

  @ViewBuilder var content: () -> Content

  var body: some View {
    NavigationStack {
      Group {
        if let activePair = root.activePair, activePair.pairSetupComplete {
          TabView(selection: $selectedTab) {
            Tab(localization.string("Home"), systemImage: "house.fill", value: .home) {
              DashboardHomeView()
            }

            Tab(localization.string("Diary"), systemImage: "book.pages", value: .diary) {
              content()
            }

            // Tab(String(localized: "Create"), systemImage: "book.pages.fill", value: .create, role: .search) {
            //   Color.clear
            //     .accessibilityHidden(true)
            // }
          }
          .onChange(of: selectedTab) { _, newValue in
            guard newValue == .create else { return }
            GammyFeedback.stepChanged()
            diaryCreationInitialDate = nil
            diaryCreationViewerIanaTimezone = nil
            shouldPushCreateFlow = true
            selectedTab = .diary
          }
          .onReceive(NotificationCenter.default.publisher(for: .gammyOpenDiaryCreation)) { note in
            let raw = note.userInfo?[GammyNotificationUserInfoKey.entryDate] as? String
            let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            diaryCreationInitialDate = trimmed.isEmpty ? nil : trimmed
            let tzRaw = note.userInfo?[GammyNotificationUserInfoKey.viewerIanaTimezone] as? String
            let tzTrim = tzRaw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            diaryCreationViewerIanaTimezone = tzTrim.isEmpty ? nil : tzTrim
            shouldPushCreateFlow = true
            selectedTab = .diary
          }
          .navigationDestination(isPresented: $shouldPushCreateFlow) {
            if let session = auth.session {
              DiaryCreationFlowView(
                session: session,
                pairId: activePair.id,
                initialEntryDate: diaryCreationInitialDate,
                viewerIanaTimeZone: diaryCreationViewerIanaTimezone
              ) {
                await root.loadMe(session: session)
              }
            }
          }
        } else {
          content()
        }
      }
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          NavigationLink {
            AccountProfileView()
          } label: {
            ProfileAvatarView(
              avatarURL: root.profileAvatarURL,
              monogram: ProfileMonogram.from(
                displayName: root.profileDisplayName,
                email: root.profileEmail ?? auth.session?.user.email
              ),
              style: .toolbar
            )
          }
          .buttonStyle(.plain)
          .accessibilityLabel(localization.string("Account"))
        }
      }
      .tint(GammyTheme.primary)
    }
  }
}
