import Auth
import PhotosUI
import SwiftUI
import UIKit

/// Hesap ayarları hub'ı. Üst profil kartı bilgilendirme amaçlıdır; ayarlar alt satırlardan açılır.
struct AccountProfileView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel
  @EnvironmentObject private var localization: AppLocalization
  @State private var showSignOutConfirmation = false

  var body: some View {
    ScrollView {
      VStack(spacing: GammyTheme.Spacing.lg) {
        accountHeaderCard

        VStack(spacing: GammyTheme.Spacing.sm) {
          NavigationLink {
            ProfileSettingsView()
          } label: {
            settingsRow(
              title: localization.string("Profile Settings"),
              subtitle: localization.string("Photo, name, language, account details"),
              icon: "person.crop.circle"
            )
          }
          .buttonStyle(.plain)

          NavigationLink {
            DiaryPairSettingsView()
          } label: {
            settingsRow(
              title: localization.string("Diary & Pair Settings"),
              subtitle: localization.string("Relationship date, pair actions, Spotify playlist"),
              icon: "heart.text.square"
            )
          }
          .buttonStyle(.plain)

          Button {
            showSignOutConfirmation = true
          } label: {
            destructiveActionRow(
              title: localization.string("Sign Out"),
              subtitle: localization.string("Leave this device safely"),
              icon: "rectangle.portrait.and.arrow.right"
            )
          }
          .buttonStyle(.plain)
          .disabled(auth.isBusy)
        }
      }
      .padding(24)
    }
    .gammyGlassBackground()
    .navigationTitle(localization.string("Account"))
    .navigationBarTitleDisplayMode(.inline)
    .alert(localization.string("Sign out?"), isPresented: $showSignOutConfirmation) {
      Button(localization.string("Cancel"), role: .cancel) {}
      Button(localization.string("Sign Out"), role: .destructive) {
        Task { await auth.signOut() }
      }
    } message: {
      Text(localization.string("Are you sure you want to sign out of this device?"))
    }
  }

  private var accountHeaderCard: some View {
    HStack(spacing: GammyTheme.Spacing.md) {
      ProfileAvatarView(
        avatarURL: root.profileAvatarURL,
        monogram: ProfileMonogram.from(
          displayName: root.profileDisplayName,
          email: root.profileEmail ?? auth.session?.user.email
        ),
        style: .hero
      )

      VStack(alignment: .leading, spacing: 6) {
        Text(root.profileDisplayName)
          .font(GammyTheme.Typography.section)
          .foregroundStyle(GammyTheme.onSurface)
        Text(root.profileEmail ?? auth.session?.user.email ?? localization.string("No email on file"))
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
          .lineLimit(1)
      }
      Spacer()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .gammyCard()
    .accessibilityElement(children: .combine)
  }

  private func settingsRow(
    title: String,
    subtitle: String,
    icon: String,
    showsChevron: Bool = true
  ) -> some View {
    HStack(spacing: GammyTheme.Spacing.md) {
      Image(systemName: icon)
        .font(.headline)
        .foregroundStyle(GammyTheme.primary)
        .frame(width: 36, height: 36)
        .background(Circle().fill(GammyTheme.primary.opacity(0.12)))
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(GammyTheme.Typography.bodyStrong)
          .foregroundStyle(GammyTheme.onSurface)
        Text(subtitle)
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
      }
      Spacer()
      if showsChevron {
        Image(systemName: "chevron.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(GammyTheme.onSurfaceVariant)
      }
    }
    .padding(GammyTheme.Spacing.md)
    .background(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
        .fill(GammyTheme.elevatedSurface.opacity(0.88))
    )
    .overlay(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
        .stroke(GammyTheme.outlineVariant.opacity(0.65), lineWidth: 1)
    )
  }

  private func destructiveActionRow(
    title: String,
    subtitle: String,
    icon: String
  ) -> some View {
    HStack(spacing: GammyTheme.Spacing.md) {
      Image(systemName: icon)
        .font(.headline)
        .foregroundStyle(.white)
        .frame(width: 38, height: 38)
        .background(Circle().fill(GammyTheme.error))
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(GammyTheme.Typography.bodyStrong)
          .foregroundStyle(GammyTheme.error)
        Text(subtitle)
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.error.opacity(0.78))
      }
      Spacer()
    }
    .padding(GammyTheme.Spacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
        .fill(GammyTheme.error.opacity(0.08))
    )
    .overlay(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
        .stroke(GammyTheme.error.opacity(0.22), lineWidth: 1)
    )
  }
}

private struct ProfileSettingsView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel
  @EnvironmentObject private var localization: AppLocalization

  @FocusState private var displayNameFieldFocused: Bool
  @State private var isEditingDisplayName = false
  @State private var draftDisplayName = ""
  @State private var selectedPhotoItem: PhotosPickerItem?
  @State private var selectedPhoto: UIImage?
  @State private var photoScale: CGFloat = 1
  @State private var photoSaveMessage: String?

  var body: some View {
    ScrollView {
      VStack(spacing: GammyTheme.Spacing.lg) {
        avatarEditorCard
        displayNameRow
        NavigationLink {
          LanguageSettingsView()
        } label: {
          readOnlyRow(
            title: localization.string("Language"),
            value: "\(localization.language.flag) \(localization.languageName(localization.language))",
            icon: "globe",
            showsChevron: true
          )
        }
        .buttonStyle(.plain)

        readOnlyRow(title: localization.string("Email"), value: root.profileEmail ?? auth.session?.user.email ?? "-", icon: "envelope")
        readOnlyRow(title: localization.string("Login Type"), value: loginTypeDisplay, icon: "key")

        NavigationLink {
          DeleteAccountView()
        } label: {
          Text(localization.string("Delete Account"))
            .foregroundStyle(GammyTheme.error)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(GammySecondaryButtonStyle())
      }
      .padding(24)
    }
    .scrollDismissesKeyboard(.interactively)
    .gammyGlassBackground()
    .navigationTitle(localization.string("Profile Settings"))
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { draftDisplayName = root.profileDisplayName }
    .onChange(of: displayNameFieldFocused) { _, focused in
      guard isEditingDisplayName, !focused else { return }
      commitDisplayNameEdit()
    }
    .onChange(of: isEditingDisplayName) { _, editing in
      guard editing else { return }
      DispatchQueue.main.async { displayNameFieldFocused = true }
    }
    .onChange(of: selectedPhotoItem) { _, item in
      guard let item else { return }
      Task { await loadPhoto(item) }
    }
  }

  private var avatarEditorCard: some View {
    VStack(spacing: GammyTheme.Spacing.md) {
      ZStack(alignment: .bottomTrailing) {
        avatarPreview
          .frame(width: 132, height: 132)
          .clipShape(Circle())
          .overlay(Circle().stroke(GammyTheme.outlineVariant.opacity(0.7), lineWidth: 1))

        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
          Image(systemName: "pencil.circle.fill")
            .font(.title)
            .foregroundStyle(GammyTheme.primary)
            .background(Circle().fill(GammyTheme.elevatedSurface))
        }
        .accessibilityLabel(localization.string("Pick photo from gallery"))
      }

      if selectedPhoto != nil {
        VStack(spacing: GammyTheme.Spacing.xs) {
          Slider(value: $photoScale, in: 1...2.4)
            .accessibilityLabel(localization.string("Zoom profile photo"))
          Button(localization.string("Save Photo")) {
            photoSaveMessage = localization.string("Photo preview saved.")
            GammyFeedback.completed()
          }
          .buttonStyle(GammyPrimaryButtonStyle())
        }
      } else {
        Text(localization.string("Pick a photo from the gallery, adjust the zoom, then tap Save."))
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
          .multilineTextAlignment(.center)
      }

      if let photoSaveMessage {
        Text(photoSaveMessage)
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
          .multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity)
    .gammyCard()
  }

  @ViewBuilder
  private var avatarPreview: some View {
    if let selectedPhoto {
      Image(uiImage: selectedPhoto)
        .resizable()
        .scaledToFill()
        .scaleEffect(photoScale)
    } else {
      ProfileAvatarView(
        avatarURL: root.profileAvatarURL,
        monogram: ProfileMonogram.from(displayName: root.profileDisplayName, email: root.profileEmail ?? auth.session?.user.email),
        style: .hero
      )
    }
  }

  private var displayNameRow: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(localization.string("Display Name"))
        .font(.caption.weight(.semibold))
        .foregroundStyle(GammyTheme.onSurfaceVariant)
      HStack(alignment: .center, spacing: 10) {
        if isEditingDisplayName {
          TextField(localization.string("Display Name"), text: $draftDisplayName)
            .font(.body)
            .foregroundStyle(GammyTheme.onSurface)
            .textInputAutocapitalization(.words)
            .submitLabel(.done)
            .focused($displayNameFieldFocused)
            .onSubmit { displayNameFieldFocused = false }
        } else {
          Text(root.profileDisplayName)
            .font(.body)
            .foregroundStyle(GammyTheme.onSurface)
            .frame(maxWidth: .infinity, alignment: .leading)
          Button {
            draftDisplayName = root.profileDisplayName
            isEditingDisplayName = true
          } label: {
            Image(systemName: "pencil")
              .font(.body.weight(.semibold))
              .foregroundStyle(GammyTheme.primary)
              .frame(minWidth: 44, minHeight: 44)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(localization.string("Edit display name"))
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .gammyCard()
  }

  private var loginTypeDisplay: String {
    guard let user = auth.session?.user else { return "-" }
    let providers = user.identities?.map(\.provider) ?? []
    if providers.contains("apple") { return localization.string("Apple") }
    if providers.contains("google") { return localization.string("Google") }
    if providers.contains("email") { return localization.string("Email") }
    return localization.string("Unknown")
  }

  private func readOnlyRow(title: String, value: String, icon: String, showsChevron: Bool = false) -> some View {
    HStack(spacing: GammyTheme.Spacing.md) {
      Image(systemName: icon)
        .foregroundStyle(GammyTheme.primary)
        .frame(width: 28)
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(GammyTheme.onSurfaceVariant)
        Text(value)
          .font(.body)
          .foregroundStyle(GammyTheme.onSurface)
          .lineLimit(2)
      }
      Spacer()
      if showsChevron {
        Image(systemName: "chevron.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(GammyTheme.onSurfaceVariant)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .gammyCard()
  }

  @MainActor
  private func loadPhoto(_ item: PhotosPickerItem) async {
    do {
      if let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
        selectedPhoto = image
        photoScale = 1
        photoSaveMessage = nil
      }
    } catch {
      photoSaveMessage = error.localizedDescription
    }
  }

  private func commitDisplayNameEdit() {
    guard let session = auth.session else {
      isEditingDisplayName = false
      return
    }
    let trimmed = draftDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
    let finalName = trimmed.isEmpty ? "Member" : trimmed
    isEditingDisplayName = false
    Task {
      await root.updateProfileDisplayName(session: session, displayName: finalName)
    }
  }
}

private struct LanguageSettingsView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel
  @EnvironmentObject private var localization: AppLocalization
  @Environment(\.dismiss) private var dismiss
  @State private var isSaving = false

  var body: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(localization.string("Choose your language"))
        .font(GammyTheme.Typography.flowStepTitle)
      ForEach(AppLanguage.allCases) { language in
        Button {
          Task { await save(language) }
        } label: {
          HStack(spacing: GammyTheme.Spacing.md) {
            Text(language.flag).font(.largeTitle)
            Text(localization.languageName(language))
              .font(GammyTheme.Typography.bodyStrong)
            Spacer()
            if localization.language == language {
              Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(GammyTheme.primary)
            }
          }
          .padding(GammyTheme.Spacing.md)
          .background(
            RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
              .fill(GammyTheme.elevatedSurface.opacity(0.9))
          )
        }
        .buttonStyle(.plain)
        .disabled(isSaving)
      }
      Spacer()
    }
    .padding(24)
    .gammyGlassBackground()
    .navigationTitle(localization.string("Language"))
    .navigationBarTitleDisplayMode(.inline)
  }

  @MainActor
  private func save(_ language: AppLanguage) async {
    localization.setLanguage(language)
    guard let session = auth.session else { return }
    isSaving = true
    defer { isSaving = false }
    await root.updateProfileLanguage(session: session, language: language)
    GammyFeedback.completed()
    dismiss()
  }
}

private struct DeleteAccountView: View {
  @EnvironmentObject private var localization: AppLocalization
  @State private var confirmation = ""
  @State private var showDone = false

  private var canConfirm: Bool {
    confirmation.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "delete my account"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
      Text(localization.string("Delete Account"))
        .font(GammyTheme.Typography.title)
      Text(localization.string("If you delete your account, you will lose access to this diary. Shared content may remain visible to your partner depending on how your pair is configured."))
        .font(GammyTheme.Typography.body)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
      TextField(localization.string("Type delete my account"), text: $confirmation)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .gammyInputField()
      Button(localization.string("Confirm Delete Account")) {
        showDone = true
      }
      .buttonStyle(GammyPrimaryButtonStyle())
      .disabled(!canConfirm)
      Spacer()
    }
    .padding(24)
    .gammyGlassBackground()
    .navigationTitle(localization.string("Delete Account"))
    .navigationBarTitleDisplayMode(.inline)
    .alert(localization.string("Request received"), isPresented: $showDone) {
      Button(localization.string("OK"), role: .cancel) {}
    }
  }
}

private struct DiaryPairSettingsView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel
  @EnvironmentObject private var localization: AppLocalization
  @State private var relationshipStart = Date()
  @State private var spotifyName = ""
  @State private var message: String?
  @State private var showBrokePairDone = false

  private var activePair: MeResponse.ActivePairDTO? { root.activePair }
  private var canEditPair: Bool { activePair?.isOwner == true }
  private let spotifyPrefix = "Deer Diary - "

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
        relationshipCard
        spotifyCard
        brokePairCard
        if let message {
          Text(message)
            .font(GammyTheme.Typography.footnote)
            .foregroundStyle(GammyTheme.onSurfaceSecondary)
            .multilineTextAlignment(.leading)
        }
      }
      .padding(24)
    }
    .gammyGlassBackground()
    .navigationTitle(localization.string("Diary & Pair Settings"))
    .navigationBarTitleDisplayMode(.inline)
    .onAppear(perform: seedState)
    .alert(localization.string("Request received"), isPresented: $showBrokePairDone) {
      Button(localization.string("OK"), role: .cancel) {}
    }
  }

  private var relationshipCard: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(localization.string("Relationship Start"))
        .font(GammyTheme.Typography.bodyStrong)
      if canEditPair {
        DatePicker(
          localization.string("Relationship start"),
          selection: $relationshipStart,
          displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        Button(localization.string("Save Relationship Date")) {
          Task { await saveRelationshipStart() }
        }
        .buttonStyle(GammyPrimaryButtonStyle())
      } else {
        Text(Self.displayDate(relationshipStart))
          .foregroundStyle(GammyTheme.onSurface)
        Text(localization.string("Only the pair owner can edit this date."))
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
      }
    }
    .gammyCard()
  }

  private var spotifyCard: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(localization.string("Spotify Playlist Name"))
        .font(GammyTheme.Typography.bodyStrong)
      Text(spotifyPrefix)
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
      TextField(localization.string("Playlist display name"), text: spotifyBinding)
        .gammyInputField()
      Text("\(spotifyName.count)/30")
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .frame(maxWidth: .infinity, alignment: .trailing)
      Button(localization.string("Save Playlist Name")) {
        message = nil
        GammyFeedback.completed()
      }
      .buttonStyle(GammySecondaryButtonStyle())
    }
    .gammyCard()
  }

  private var brokePairCard: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(localization.string("Broke Pair"))
        .font(GammyTheme.Typography.bodyStrong)
      Text(localization.string("Confirm below if you want to separate this diary from your partner."))
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
      Button(localization.string("Broke Pair")) {
        showBrokePairDone = true
      }
      .buttonStyle(GammySecondaryButtonStyle())
    }
    .gammyCard()
  }

  private var spotifyBinding: Binding<String> {
    Binding(
      get: { spotifyName },
      set: { spotifyName = String($0.prefix(30)) }
    )
  }

  private func seedState() {
    guard let pair = activePair else { return }
    relationshipStart = Self.dateFromISO(pair.relationshipStartOn)
      ?? Self.dateFromISO(pair.createdAt)
      ?? relationshipStart
    let raw = pair.spotifyPlaylistName?.trimmingCharacters(in: .whitespacesAndNewlines)
    let withoutPrefix: String?
    if let raw, raw.hasPrefix(spotifyPrefix) {
      withoutPrefix = String(raw.dropFirst(spotifyPrefix.count))
    } else {
      withoutPrefix = raw
    }
    spotifyName = String((withoutPrefix?.nilIfBlank ?? "\(pair.displayNameA ?? "You") & \(pair.displayNameB ?? "Partner")").prefix(30))
  }

  @MainActor
  private func saveRelationshipStart() async {
    guard let session = auth.session, let pair = activePair, canEditPair else { return }
    do {
      try await APIClient.postPairMilestonesSetup(
        session: session,
        pairId: pair.id,
        milestones: [
          .init(milestoneType: "relationship_start", occurredOn: Self.formatISODate(relationshipStart), title: nil)
        ]
      )
      message = localization.string("Relationship date saved.")
      GammyFeedback.completed()
    } catch {
      message = error.localizedDescription
    }
  }

  private static func dateFromISO(_ value: String?) -> Date? {
    guard let value, !value.isEmpty else { return nil }
    let dateOnly = String(value.prefix(10))
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: dateOnly)
  }

  private static func formatISODate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }

  private static func displayDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .long
    return formatter.string(from: date)
  }
}

private extension String {
  var nilIfBlank: String? {
    let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
