import AVFoundation
import Combine
import Foundation
import PhotosUI
import Supabase
import SwiftUI
import UIKit

private enum DiaryPhotoKind: String, CaseIterable {
  case daily
  case food
  case outfit
}

private enum DiaryJournalRules {
  static let minChars = 50
  static let maxChars = 50_000

  /// CRLF → LF; **ardışık boş satırlar** için en fazla tek boş satır (`\n\n`). İki satırda metin varsa aradaki tek `\n` korunur.
  static func normalizeNewlines(_ raw: String) -> String {
    var s = raw.replacingOccurrences(of: "\r\n", with: "\n")
    s = s.replacingOccurrences(of: "\r", with: "\n")
    guard let regex = try? NSRegularExpression(pattern: "\n{3,}", options: []) else { return s }
    let range = NSRange(s.startIndex..., in: s)
    return regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: "\n\n")
  }
}

private struct DiarySelectedImage: Identifiable {
  let id = UUID()
  let image: UIImage
  let rawData: Data
  let fileName: String
  let contentType: String
  /// Galeri seçimi yenilendiğinde korunur (`loadSelectedPhotos` birleşimi).
  var isFromCamera = false
}

private struct DiaryEntryDraft {
  var entryDate: String = DiaryCreationFlowView.makeEntryDateString(dayOffset: 0, timeZone: .current)
  var dailyPhotos: [DiarySelectedImage] = []
  var outfitPhotos: [DiarySelectedImage] = []
  var foodPhotos: [DiarySelectedImage] = []
  var moodStressedRelaxed: Int = 5
  var moodSadHappy: Int = 5
  var moodTiredEnergetic: Int = 5
  var journalHighlight = ""
  var journalLowlight = ""
  /// Serbest günlük metni (`journal_daily` API).
  var journalDaily = ""
  /// `spotify:track:…` URI — `diary_entries.spotify_track_url`.
  var spotifyTrackUri: String?
  var spotifyTrackSummary: String?
  /// UI-only metadata for the chosen track (not sent to API beyond URI).
  var spotifyTrackTitle: String?
  var spotifyArtistLine: String?
  var spotifyAlbumName: String?
  var spotifyArtworkUrlString: String?
  var spotifyDurationMs: Int?
}

private struct DiaryEntryDraftSnapshot: Codable {
  var entryDate: String
  var moodStressedRelaxed: Int
  var moodSadHappy: Int
  var moodTiredEnergetic: Int
  var journalDaily: String
  var spotifyTrackUri: String?
  var spotifyTrackSummary: String?
  var spotifyTrackTitle: String?
  var spotifyArtistLine: String?
  var spotifyAlbumName: String?
  var spotifyArtworkUrlString: String?
}

private enum DiaryDraftStore {
  private static let prefix = "gammy.diary.draft."

  static func load(entryDate: String) -> DiaryEntryDraftSnapshot? {
    guard let data = UserDefaults.standard.data(forKey: prefix + entryDate) else { return nil }
    return try? JSONDecoder().decode(DiaryEntryDraftSnapshot.self, from: data)
  }

  static func save(_ draft: DiaryEntryDraft) {
    let snapshot = DiaryEntryDraftSnapshot(
      entryDate: draft.entryDate,
      moodStressedRelaxed: draft.moodStressedRelaxed,
      moodSadHappy: draft.moodSadHappy,
      moodTiredEnergetic: draft.moodTiredEnergetic,
      journalDaily: draft.journalDaily,
      spotifyTrackUri: draft.spotifyTrackUri,
      spotifyTrackSummary: draft.spotifyTrackSummary,
      spotifyTrackTitle: draft.spotifyTrackTitle,
      spotifyArtistLine: draft.spotifyArtistLine,
      spotifyAlbumName: draft.spotifyAlbumName,
      spotifyArtworkUrlString: draft.spotifyArtworkUrlString
    )
    guard let data = try? JSONEncoder().encode(snapshot) else { return }
    UserDefaults.standard.set(data, forKey: prefix + draft.entryDate)
  }

  static func clear(entryDate: String) {
    UserDefaults.standard.removeObject(forKey: prefix + entryDate)
  }

  static func pruneOlderThanFourDays(now: Date = Date(), timeZone: TimeZone = .current) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let cutoff = calendar.date(byAdding: .day, value: -4, to: calendar.startOfDay(for: now)) ?? now
    for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
      let dateString = String(key.dropFirst(prefix.count))
      guard let date = DiaryCreationFlowView.dateFromYyyyMmDd(dateString, timeZone: timeZone), date <= cutoff else { continue }
      UserDefaults.standard.removeObject(forKey: key)
    }
  }
}

@MainActor
private final class DiaryCreationViewModel: ObservableObject {
  static let diaryStepCount = 7

  @Published var draft = DiaryEntryDraft()
  @Published var currentStepIndex = 0
  @Published var isBusy = false
  @Published var errorMessage: String?

  var isLastStep: Bool { currentStepIndex == Self.diaryStepCount - 1 }
  var hasSelectedSong: Bool { draft.spotifyTrackUri != nil }

  func validateCurrentStep(localization: AppLocalization) -> Bool {
    if currentStepIndex == 1 {
      let normalized = DiaryJournalRules.normalizeNewlines(draft.journalDaily)
      let trimmedCount = normalized.trimmingCharacters(in: .whitespacesAndNewlines).count
      if trimmedCount < DiaryJournalRules.minChars {
        errorMessage = localization.string("Please write at least 50 characters for your diary.")
        return false
      }
      if normalized.count > DiaryJournalRules.maxChars {
        errorMessage = localization.string("Diary entry must be at most 50,000 characters.")
        return false
      }
    }
    errorMessage = nil
    return true
  }
}

struct DiaryCreationFlowView: View {
  let session: Session
  let pairId: UUID
  let initialEntryDate: String?
  let viewerIanaTimeZone: String?
  let onSubmitted: () async -> Void

  @StateObject private var vm = DiaryCreationViewModel()
  @State private var selectedDailyItems: [PhotosPickerItem] = []
  @State private var selectedOutfitItems: [PhotosPickerItem] = []
  @State private var selectedFoodItems: [PhotosPickerItem] = []
  @State private var moodSliderStressedRelaxed = 5.0
  @State private var moodSliderSadHappy = 5.0
  @State private var moodSliderTiredEnergetic = 5.0
  @State private var spotifySearchQuery = ""
  @State private var spotifyResults: [APIClient.SpotifyTrackSearchResult] = []
  @State private var spotifySearchLoading = false
  @State private var spotifySearchTask: Task<Void, Never>?
  @FocusState private var focusedField: FocusField?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject private var localization: AppLocalization

  private var diaryStepTitles: [String] {
    [
      localization.string("How was your mood?"),
      localization.string("Your diary"),
      localization.string("Daily photo"),
      localization.string("Food photo"),
      localization.string("Outfit photo"),
      localization.string("Daily song"),
      localization.string("Review"),
    ]
  }

  private let maxUploadPayloadBytes = 4_000_000
  private let preferredUploadBytes = 2_800_000

  private enum FocusField: Hashable {
    case highlight
    case lowlight
    case diaryBody
  }

  init(
    session: Session,
    pairId: UUID,
    initialEntryDate: String? = nil,
    viewerIanaTimeZone: String? = nil,
    onSubmitted: @escaping () async -> Void
  ) {
    self.session = session
    self.pairId = pairId
    self.initialEntryDate = initialEntryDate
    self.viewerIanaTimeZone = viewerIanaTimeZone
    self.onSubmitted = onSubmitted
  }

  private func entryTimeZone() -> TimeZone {
    guard
      let id = viewerIanaTimeZone?.trimmingCharacters(in: .whitespacesAndNewlines),
      !id.isEmpty,
      let tz = TimeZone(identifier: id)
    else {
      return .current
    }
    return tz
  }

  private var flowAnimation: Animation {
    reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.35, dampingFraction: 0.86)
  }

  private var normalizedJournalDaily: String {
    DiaryJournalRules.normalizeNewlines(vm.draft.journalDaily)
  }

  private var trimmedJournalDailyCount: Int {
    normalizedJournalDaily.trimmingCharacters(in: .whitespacesAndNewlines).count
  }

  private var isJournalDailyStepValid: Bool {
    let trimmedCount = trimmedJournalDailyCount
    guard trimmedCount >= DiaryJournalRules.minChars else { return false }
    return normalizedJournalDaily.count <= DiaryJournalRules.maxChars
  }

  private var primaryDisabled: Bool {
    if vm.currentStepIndex == 1 && !isJournalDailyStepValid { return true }
    if isDailySongStep, !vm.hasSelectedSong, !spotifySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return true
    }
    return false
  }

  private var isOptionalPhotoStep: Bool {
    vm.currentStepIndex == 2 || vm.currentStepIndex == 3 || vm.currentStepIndex == 4
  }

  private var optionalStepHasPhotos: Bool {
    switch vm.currentStepIndex {
    case 2: return !vm.draft.dailyPhotos.isEmpty
    case 3: return !vm.draft.foodPhotos.isEmpty
    case 4: return !vm.draft.outfitPhotos.isEmpty
    default: return false
    }
  }

  private var isDailySongStep: Bool {
    vm.currentStepIndex == 5
  }

  /// Opsiyonel foto adımlarında veri yoksa ana CTA **Skip** (gri), varsa **Continue** (gradient).
  private var primaryUsesMutedStyle: Bool {
    (isOptionalPhotoStep && !optionalStepHasPhotos) || (isDailySongStep && !vm.hasSelectedSong)
  }

  private var diaryPrimaryTitle: String {
    if vm.isLastStep { return localization.string("Done") }
    if isDailySongStep && !vm.hasSelectedSong { return localization.string("Skip") }
    if primaryUsesMutedStyle { return localization.string("Skip") }
    return localization.string("Continue")
  }

  private var primaryAccessibilityHint: String? {
    if primaryDisabled {
      if vm.currentStepIndex == 1 {
        return localization.string("Write between 50 and 50,000 characters for your diary to continue.")
      }
      if isDailySongStep {
        return localization.string("Choose a song or clear the search to skip.")
      }
    }
    if primaryUsesMutedStyle {
      return localization.string("Skips adding photos for this step.")
    }
    return nil
  }

  /// Nav bar: `Create Diary` + seçilen günün tarihi (menüden gelen `initialEntryDate` veya bugün).
  private var createDiaryNavigationTitle: String {
    let dayMonth = formattedDayMonth(for: vm.draft.entryDate)
    return String(format: localization.string("Create Diary — %@"), dayMonth)
  }

  var body: some View {
    GammySteppedFlowChrome(
      currentStepOneBased: vm.currentStepIndex + 1,
      totalSteps: diaryStepTitles.count,
      progressAccessibilityLabel: localization.string("Diary creation progress"),
      content: { scrollContent },
      primaryButtonTitle: diaryPrimaryTitle,
      isPrimaryDisabled: primaryDisabled,
      isPrimaryLoading: vm.isBusy,
      onPrimaryTap: {
        runPrimaryAction()
      },
      primaryAccessibilityHint: primaryAccessibilityHint,
      showsBottomBack: vm.currentStepIndex > 0,
      onBottomBack: { runBackStep() },
      isBottomBackDisabled: vm.isBusy,
      primaryUsesMutedStyle: primaryUsesMutedStyle,
      onBackgroundTap: {
        focusedField = nil
        GammyKeyboard.dismiss()
      }
    )
    .overlay {
      if vm.isBusy {
        ZStack {
          Color.black.opacity(0.22)
            .ignoresSafeArea()
          VStack(spacing: GammyTheme.Spacing.md) {
            ProgressView()
            Text(localization.string("Saving your diary…"))
              .font(GammyTheme.Typography.bodyStrong)
              .foregroundStyle(GammyTheme.onSurface)
          }
          .padding(GammyTheme.Spacing.xl)
          .background(
            RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
              .fill(GammyTheme.elevatedSurface)
          )
        }
      }
    }
    .animation(flowAnimation, value: vm.currentStepIndex)
    .gammyGlassBackground()
    .navigationTitle(createDiaryNavigationTitle)
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      applyInitialEntryDateIfNeeded()
      DiaryDraftStore.pruneOlderThanFourDays(timeZone: entryTimeZone())
      restoreLocalDraftIfAvailable()
      syncMoodSlidersFromDraft()
    }
    .onChange(of: vm.draft.entryDate) { _, _ in persistLocalDraft() }
    .onChange(of: vm.draft.moodStressedRelaxed) { _, _ in persistLocalDraft() }
    .onChange(of: vm.draft.moodSadHappy) { _, _ in persistLocalDraft() }
    .onChange(of: vm.draft.moodTiredEnergetic) { _, _ in persistLocalDraft() }
    .onChange(of: vm.draft.journalDaily) { _, _ in persistLocalDraft() }
    .onChange(of: vm.draft.spotifyTrackUri) { _, _ in persistLocalDraft() }
    .onChange(of: vm.currentStepIndex) { _, newValue in
      if newValue == 0 {
        syncMoodSlidersFromDraft()
      }
    }
    .onChange(of: selectedDailyItems) { _, _ in
      Task { await loadSelectedPhotos(kind: .daily) }
    }
    .onChange(of: selectedOutfitItems) { _, _ in
      Task { await loadSelectedPhotos(kind: .outfit) }
    }
    .onChange(of: selectedFoodItems) { _, _ in
      Task { await loadSelectedPhotos(kind: .food) }
    }
  }

  private var scrollContent: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
      Text(diaryStepTitles[vm.currentStepIndex])
        .font(GammyTheme.Typography.flowStepTitle)
        .foregroundStyle(GammyTheme.onSurface)
        .id(vm.currentStepIndex)

      Text(stepSubtitle(for: vm.currentStepIndex))
        .font(GammyTheme.Typography.flowSupporting)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .fixedSize(horizontal: false, vertical: true)

      stepBody
        .id(vm.currentStepIndex)

      errorView
    }
  }

  private func stepSubtitle(for index: Int) -> String {
    switch index {
    case 0:
      return localization.string("Adjust stress, happiness, and energy. 5 is neutral.")
    case 1:
      return localization.string("Required — at least 50 characters, at most 50,000. Leading or trailing spaces don’t count.")
    case 2:
      return localization.string("Add daily photos if you’d like, or tap Skip below to continue.")
    case 3:
      return localization.string("Add a food photo if you’d like, or tap Skip below to continue.")
    case 4:
      return localization.string("Add an outfit snap if you’d like, or tap Skip below to continue.")
    case 5:
      return localization.string("Search Spotify (3+ characters), pick a track, or skip.")
    default:
      return localization.string("Preview how this entry will look, then save it.")
    }
  }

  /// `yyyy-MM-dd` → görünen başlık için iki haneli gün + ay adı (yerel ayar).
  private func formattedDayMonth(for yyyyMmDd: String) -> String {
    let tz = entryTimeZone()
    let parser = DateFormatter()
    parser.calendar = Calendar(identifier: .gregorian)
    parser.locale = Locale(identifier: "en_US_POSIX")
    parser.timeZone = tz
    parser.dateFormat = "yyyy-MM-dd"
    guard let date = parser.date(from: yyyyMmDd) else { return yyyyMmDd }

    let out = DateFormatter()
    out.calendar = Calendar(identifier: .gregorian)
    out.locale = localization.locale
    out.timeZone = tz
    out.setLocalizedDateFormatFromTemplate("ddMMMM")
    return out.string(from: date)
  }

  /// Takvimden gelen tarih varsa onu kullan; yoksa izleyici zaman diliminde bugün.
  private func applyInitialEntryDateIfNeeded() {
    let tz = entryTimeZone()
    let today = Self.makeEntryDateString(dayOffset: 0, timeZone: tz)
    guard let raw = initialEntryDate?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
      vm.draft.entryDate = today
      return
    }
    vm.draft.entryDate = Self.normalizedYyyyMmDd(raw) ?? today
  }

  private func restoreLocalDraftIfAvailable() {
    guard let saved = DiaryDraftStore.load(entryDate: vm.draft.entryDate) else { return }
    vm.draft.moodStressedRelaxed = saved.moodStressedRelaxed
    vm.draft.moodSadHappy = saved.moodSadHappy
    vm.draft.moodTiredEnergetic = saved.moodTiredEnergetic
    vm.draft.journalDaily = saved.journalDaily
    vm.draft.spotifyTrackUri = saved.spotifyTrackUri
    vm.draft.spotifyTrackSummary = saved.spotifyTrackSummary
    vm.draft.spotifyTrackTitle = saved.spotifyTrackTitle
    vm.draft.spotifyArtistLine = saved.spotifyArtistLine
    vm.draft.spotifyAlbumName = saved.spotifyAlbumName
    vm.draft.spotifyArtworkUrlString = saved.spotifyArtworkUrlString
  }

  private func persistLocalDraft() {
    DiaryDraftStore.save(vm.draft)
  }

  /// Geçerli `yyyy-MM-dd` döndürür; aksi halde `nil`.
  private static func normalizedYyyyMmDd(_ raw: String) -> String? {
    let parts = raw.split(separator: "-")
    guard parts.count == 3,
      let y = Int(parts[0]), let mo = Int(parts[1]), let d = Int(parts[2]),
      parts[0].count == 4
    else { return nil }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone.gmt
    guard cal.date(from: DateComponents(year: y, month: mo, day: d)) != nil else { return nil }
    return String(format: "%04d-%02d-%02d", y, mo, d)
  }

  static func dateFromYyyyMmDd(_ value: String, timeZone: TimeZone) -> Date? {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: value)
  }

  private var errorView: some View {
    Group {
      if let error = vm.errorMessage, !error.isEmpty {
        Text(error)
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.error)
      }
    }
  }

  @ViewBuilder
  private var stepBody: some View {
    switch vm.currentStepIndex {
    case 0:
      moodStep
    case 1:
      journalDailyStep
    case 2:
      photoStep(kind: .daily, selection: $selectedDailyItems, images: vm.draft.dailyPhotos)
    case 3:
      photoStep(kind: .food, selection: $selectedFoodItems, images: vm.draft.foodPhotos)
    case 4:
      photoStep(kind: .outfit, selection: $selectedOutfitItems, images: vm.draft.outfitPhotos)
    case 5:
      dailySongStep
    default:
      diaryOverviewStep
    }
  }

  private func photoStep(
    kind: DiaryPhotoKind,
    selection: Binding<[PhotosPickerItem]>,
    images: [DiarySelectedImage]
  ) -> some View {
    DiaryPhotoSourceSection(
      pickerSelection: selection,
      images: images,
      onCameraImage: { appendCameraImage($0, kind: kind) },
      onRemove: { removePhoto(id: $0, kind: kind) }
    )
  }

  private func appendCameraImage(_ image: UIImage, kind: DiaryPhotoKind) {
    vm.errorMessage = nil
    guard let data = image.jpegData(compressionQuality: 0.92) else {
      vm.errorMessage = localization.string("Could not use this photo.")
      return
    }
    let item = DiarySelectedImage(
      image: image,
      rawData: data,
      fileName: "photo-\(UUID().uuidString).jpg",
      contentType: "image/jpeg",
      isFromCamera: true
    )
    switch kind {
    case .daily: vm.draft.dailyPhotos.append(item)
    case .outfit: vm.draft.outfitPhotos.append(item)
    case .food: vm.draft.foodPhotos.append(item)
    }
  }

  private var moodStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
      moodAxisSlider(
        leftLabel: localization.string("Stressed"),
        rightLabel: localization.string("Relaxed"),
        value: $moodSliderStressedRelaxed,
        accessibilityLabel: localization.string("Stressed to relaxed"),
        onEditingEnded: { vm.draft.moodStressedRelaxed = Int(moodSliderStressedRelaxed.rounded()) }
      )
      moodAxisSlider(
        leftLabel: localization.string("Sad"),
        rightLabel: localization.string("Happy"),
        value: $moodSliderSadHappy,
        accessibilityLabel: localization.string("Sad to happy"),
        onEditingEnded: { vm.draft.moodSadHappy = Int(moodSliderSadHappy.rounded()) }
      )
      moodAxisSlider(
        leftLabel: localization.string("Tired"),
        rightLabel: localization.string("Energetic"),
        value: $moodSliderTiredEnergetic,
        accessibilityLabel: localization.string("Tired to energetic"),
        onEditingEnded: { vm.draft.moodTiredEnergetic = Int(moodSliderTiredEnergetic.rounded()) }
      )
    }
  }

  private func moodAxisSlider(
    leftLabel: String,
    rightLabel: String,
    value: Binding<Double>,
    accessibilityLabel: String,
    onEditingEnded: @escaping () -> Void
  ) -> some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
      HStack {
        Text(leftLabel)
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
        Spacer()
        Text(rightLabel)
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
      }
      Slider(
        value: value,
        in: 0 ... 10,
        step: 1,
        onEditingChanged: { isEditing in
          if !isEditing {
            onEditingEnded()
          }
        }
      )
      .accessibilityLabel(accessibilityLabel)
    }
  }

  private func syncMoodSlidersFromDraft() {
    moodSliderStressedRelaxed = Double(vm.draft.moodStressedRelaxed)
    moodSliderSadHappy = Double(vm.draft.moodSadHappy)
    moodSliderTiredEnergetic = Double(vm.draft.moodTiredEnergetic)
  }

  private var highlightStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
      TextField(localization.string("Best moment of the day"), text: $vm.draft.journalHighlight, axis: .vertical)
        .lineLimit(3 ... 6)
        .gammyInputField()
        .focused($focusedField, equals: .highlight)
        .submitLabel(.next)
    }
  }

  private var lowlightStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
      TextField(localization.string("Hardest moment of the day"), text: $vm.draft.journalLowlight, axis: .vertical)
        .lineLimit(3 ... 6)
        .gammyInputField()
        .focused($focusedField, equals: .lowlight)
        .submitLabel(.done)
        .onSubmit { Task { await handleNext() } }
    }
  }

  private var journalDailyBinding: Binding<String> {
    Binding(
      get: { vm.draft.journalDaily },
      set: { vm.draft.journalDaily = String($0.prefix(DiaryJournalRules.maxChars)) }
    )
  }

  private var journalDailyStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
      TextField(
        localization.string("Write anything about your day…"),
        text: journalDailyBinding,
        axis: .vertical
      )
      .lineLimit(10 ... 28)
      .gammyInputField()
      .frame(maxHeight: 220, alignment: .topLeading)
      .focused($focusedField, equals: .diaryBody)
      .submitLabel(.next)

      HStack {
        Text("\(trimmedJournalDailyCount) / \(DiaryJournalRules.maxChars) · min \(DiaryJournalRules.minChars)")
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(
            isJournalDailyStepValid ? GammyTheme.onSurfaceSecondary : GammyTheme.error
          )
        Spacer(minLength: 0)
      }

      if trimmedJournalDailyCount > 0, trimmedJournalDailyCount < DiaryJournalRules.minChars {
        Text(localization.string("Keep typing — at least 50 characters required."))
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.error)
      }
    }
  }

  private var dailySongStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      if let summary = vm.draft.spotifyTrackSummary, vm.draft.spotifyTrackUri != nil {
        HStack(alignment: .center, spacing: GammyTheme.Spacing.sm) {
          spotifySelectedArtwork(urlString: vm.draft.spotifyArtworkUrlString)
          VStack(alignment: .leading, spacing: GammyTheme.Spacing.xxs) {
            Text(vm.draft.spotifyTrackTitle ?? summary)
              .font(GammyTheme.Typography.bodyStrong)
              .foregroundStyle(GammyTheme.onSurface)
              .lineLimit(3)
            if let artists = vm.draft.spotifyArtistLine, !artists.isEmpty {
              Text(artists)
                .font(GammyTheme.Typography.footnote)
                .foregroundStyle(GammyTheme.primary.opacity(0.92))
                .lineLimit(2)
            }
            HStack(spacing: GammyTheme.Spacing.xs) {
              if let alb = vm.draft.spotifyAlbumName, !alb.isEmpty {
                Text(alb)
                  .font(GammyTheme.Typography.footnote)
                  .foregroundStyle(GammyTheme.onSurfaceSecondary)
                  .lineLimit(1)
              }
              Spacer(minLength: 0)
            }
          }
          Spacer(minLength: 0)
          Button {
            clearSpotifySelection()
          } label: {
            Image(systemName: "xmark.circle.fill")
              .symbolRenderingMode(.palette)
              .foregroundStyle(GammyTheme.onSurfaceVariant, GammyTheme.surfaceContainerHigh.opacity(0.95))
              .font(.title2)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(localization.string("Remove song"))
        }
      } else {
        TextField(localization.string("Search artist or song…"), text: $spotifySearchQuery)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .gammyInputField()
          .onChange(of: spotifySearchQuery) { _, newValue in
            spotifySearchTask?.cancel()
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count < 3 {
              spotifyResults = []
              spotifySearchLoading = false
              vm.errorMessage = nil
              return
            }

            spotifySearchTask = Task {
              try? await Task.sleep(nanoseconds: 450_000_000)
              guard !Task.isCancelled else { return }
              await MainActor.run {
                spotifySearchLoading = true
                vm.errorMessage = nil
              }
              do {
                let r = try await APIClient.searchSpotifyTracks(session: session, query: trimmed)
                await MainActor.run {
                  spotifySearchLoading = false
                  spotifyResults = Array(r.prefix(5))
                }
              } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                  spotifySearchLoading = false
                  vm.errorMessage = error.localizedDescription
                }
              }
            }
          }

        let trimmedQuery = spotifySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty, trimmedQuery.count < 3 {
          Text(localization.string("Enter at least 3 characters."))
            .font(GammyTheme.Typography.footnote)
            .foregroundStyle(GammyTheme.onSurfaceSecondary)
        }

        if spotifySearchLoading {
          ProgressView()
            .frame(maxWidth: .infinity, minHeight: 180, alignment: .center)
        }

        if !spotifyResults.isEmpty {
          VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
            ForEach(spotifyResults) { track in
              Button {
                let artists = track.artists.map(\.name).joined(separator: ", ")
                vm.draft.spotifyTrackUri = track.uri
                vm.draft.spotifyTrackSummary = artists.isEmpty ? track.name : "\(artists) — \(track.name)"
                vm.draft.spotifyTrackTitle = track.name
                vm.draft.spotifyArtistLine = track.artistsDisplayLine
                vm.draft.spotifyAlbumName = track.album.name.nilIfBlank
                vm.draft.spotifyArtworkUrlString = track.preferredArtworkURL?.absoluteString
                vm.draft.spotifyDurationMs = nil
                spotifyResults = []
                spotifySearchQuery = ""
                GammyFeedback.stepChanged()
              } label: {
                SpotifyTrackSearchCard(track: track)
              }
              .buttonStyle(.plain)
            }
          }
        }
      }
    }
  }

  private func clearSpotifySelection() {
    vm.draft.spotifyTrackUri = nil
    vm.draft.spotifyTrackSummary = nil
    vm.draft.spotifyTrackTitle = nil
    vm.draft.spotifyArtistLine = nil
    vm.draft.spotifyAlbumName = nil
    vm.draft.spotifyArtworkUrlString = nil
    vm.draft.spotifyDurationMs = nil
    GammyFeedback.stepChanged()
  }

  @ViewBuilder
  private func spotifySelectedArtwork(urlString: String?) -> some View {
    if let s = urlString, let u = URL(string: s) {
      AsyncImage(url: u) { phase in
        switch phase {
        case .success(let img):
          img.resizable().scaledToFill()
        case .failure:
          spotifyArtworkPlaceholder(side: 88)
        case .empty:
          ZStack { ProgressView() }
        @unknown default:
          spotifyArtworkPlaceholder(side: 88)
        }
      }
      .frame(width: 88, height: 88)
      .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .stroke(GammyTheme.outlineVariant.opacity(0.45), lineWidth: 1)
      )
    } else {
      spotifyArtworkPlaceholder(side: 88)
    }
  }

  private func spotifyArtworkPlaceholder(side: CGFloat) -> some View {
    ZStack {
      LinearGradient(
        colors: [GammyTheme.primary.opacity(0.42), GammyTheme.secondary.opacity(0.32)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )
      Image(systemName: "music.note")
        .font(.system(size: side * 0.28, weight: .medium))
        .foregroundStyle(.white.opacity(0.95))
    }
    .frame(width: side, height: side)
    .clipShape(RoundedRectangle(cornerRadius: side * 0.16, style: .continuous))
  }

  private var diaryOverviewStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(localization.string("Preview"))
        .font(GammyTheme.Typography.flowCardTitle)
        .foregroundStyle(GammyTheme.onSurface)

      VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
        moodPreviewBars
        previewPhotos(title: localization.string("Daily"), images: vm.draft.dailyPhotos)
        previewPhotos(title: localization.string("Food"), images: vm.draft.foodPhotos)
        previewPhotos(title: localization.string("Outfit"), images: vm.draft.outfitPhotos)
        textBlockPreview(title: localization.string("Diary"), text: normalizedJournalDaily)
        selectedSongPreview
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .gammyCard()
    }
  }

  private var moodPreviewBars: some View {
    VStack(spacing: GammyTheme.Spacing.sm) {
      moodPreviewBar(label: localization.string("Stressed–Relaxed"), value: vm.draft.moodStressedRelaxed)
      moodPreviewBar(label: localization.string("Sad–Happy"), value: vm.draft.moodSadHappy)
      moodPreviewBar(label: localization.string("Tired–Energetic"), value: vm.draft.moodTiredEnergetic)
    }
  }

  private func moodPreviewBar(label: String, value: Int) -> some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.xs) {
      Text(label)
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          Capsule().fill(GammyTheme.surfaceContainerHigh)
          Capsule()
            .fill(moodGradient(for: value))
            .frame(width: max(8, geo.size.width * CGFloat(max(0, min(10, value))) / 10))
        }
      }
      .frame(height: 8)
    }
  }

  private func moodGradient(for value: Int) -> LinearGradient {
    let colors: [Color]
    if value <= 3 {
      colors = [GammyTheme.error.opacity(0.55), GammyTheme.error]
    } else if value <= 6 {
      colors = [GammyTheme.warning.opacity(0.58), GammyTheme.warning]
    } else {
      colors = [GammyTheme.success.opacity(0.55), GammyTheme.success]
    }
    return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
  }

  @ViewBuilder
  private func previewPhotos(title: String, images: [DiarySelectedImage]) -> some View {
    if !images.isEmpty {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.xs) {
        Text(title)
          .font(.subheadline.weight(.semibold))
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: GammyTheme.Spacing.sm) {
            ForEach(images) { item in
              Image(uiImage: item.image)
                .resizable()
                .scaledToFill()
                .frame(width: 108, height: 108)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
          }
        }
      }
    }
  }

  @ViewBuilder
  private func textBlockPreview(title: String, text: String?) -> some View {
    if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.xs) {
        Text(title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
        Text(text)
          .font(.body)
          .foregroundStyle(GammyTheme.onSurface)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  @ViewBuilder
  private var selectedSongPreview: some View {
    if let summary = vm.draft.spotifyTrackSummary, vm.draft.spotifyTrackUri != nil {
      HStack(spacing: GammyTheme.Spacing.sm) {
        spotifySelectedArtwork(urlString: vm.draft.spotifyArtworkUrlString)
        VStack(alignment: .leading, spacing: GammyTheme.Spacing.xxs) {
          Text(vm.draft.spotifyTrackTitle ?? summary)
            .font(GammyTheme.Typography.bodyStrong)
            .foregroundStyle(GammyTheme.onSurface)
          if let artists = vm.draft.spotifyArtistLine, !artists.isEmpty {
            Text(artists)
              .font(GammyTheme.Typography.footnote)
              .foregroundStyle(GammyTheme.primary.opacity(0.92))
          }
          if let album = vm.draft.spotifyAlbumName, !album.isEmpty {
            Text(album)
              .font(GammyTheme.Typography.footnote)
              .foregroundStyle(GammyTheme.onSurfaceSecondary)
          }
        }
      }
    }
  }

  private func overviewSnippet(_ text: String, empty: String) -> String {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return empty }
    if t.count <= 100 { return t }
    return String(t.prefix(100)) + "…"
  }

  private func overviewSummaryRow(title: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.xxs) {
      Text(title)
        .font(GammyTheme.Typography.bodyStrong)
      Text(value)
        .font(GammyTheme.Typography.body)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func skipOptionalStep() {
    vm.errorMessage = nil
    withAnimation(flowAnimation) {
      vm.currentStepIndex += 1
    }
    GammyFeedback.stepChanged()
  }

  private func runPrimaryAction() {
    guard !primaryDisabled else { return }
    if isOptionalPhotoStep && !optionalStepHasPhotos {
      skipOptionalStep()
      return
    }
    if isDailySongStep && !vm.hasSelectedSong {
      skipOptionalStep()
      return
    }
    Task { await handleNext() }
  }

  private func handleNext() async {
    guard !vm.isBusy else { return }
    if vm.currentStepIndex == 0 {
      vm.draft.moodStressedRelaxed = Int(moodSliderStressedRelaxed.rounded())
      vm.draft.moodSadHappy = Int(moodSliderSadHappy.rounded())
      vm.draft.moodTiredEnergetic = Int(moodSliderTiredEnergetic.rounded())
      persistLocalDraft()
    }
    guard vm.validateCurrentStep(localization: localization) else { return }
    if vm.isLastStep {
      await submit()
      return
    }
    withAnimation(flowAnimation) { vm.currentStepIndex += 1 }
    GammyFeedback.stepChanged()
  }

  private func runBackStep() {
    if vm.currentStepIndex > 0 {
      vm.errorMessage = nil
      withAnimation(flowAnimation) {
        vm.currentStepIndex -= 1
      }
      GammyFeedback.stepChanged()
      return
    }
    dismiss()
  }

  private func loadSelectedPhotos(kind: DiaryPhotoKind) async {
    vm.errorMessage = nil
    let selected: [PhotosPickerItem]
    switch kind {
    case .daily: selected = selectedDailyItems
    case .outfit: selected = selectedOutfitItems
    case .food: selected = selectedFoodItems
    }

    var output: [DiarySelectedImage] = []
    for item in selected {
      if let data = try? await item.loadTransferable(type: Data.self),
        let image = UIImage(data: data)
      {
        output.append(
          DiarySelectedImage(
            image: image,
            rawData: data,
            fileName: "photo-\(UUID().uuidString).jpg",
            contentType: "image/jpeg",
            isFromCamera: false
          )
        )
      }
    }

    switch kind {
    case .daily:
      let kept = vm.draft.dailyPhotos.filter(\.isFromCamera)
      vm.draft.dailyPhotos = output + kept
    case .outfit:
      let kept = vm.draft.outfitPhotos.filter(\.isFromCamera)
      vm.draft.outfitPhotos = output + kept
    case .food:
      let kept = vm.draft.foodPhotos.filter(\.isFromCamera)
      vm.draft.foodPhotos = output + kept
    }
  }

  private func removePhoto(id: UUID, kind: DiaryPhotoKind) {
    switch kind {
    case .daily:
      guard let index = vm.draft.dailyPhotos.firstIndex(where: { $0.id == id }) else { return }
      let wasCamera = vm.draft.dailyPhotos[index].isFromCamera
      let librarySlot = vm.draft.dailyPhotos.prefix(index).filter { !$0.isFromCamera }.count
      vm.draft.dailyPhotos.remove(at: index)
      if !wasCamera, selectedDailyItems.indices.contains(librarySlot) {
        selectedDailyItems.remove(at: librarySlot)
      }
    case .outfit:
      guard let index = vm.draft.outfitPhotos.firstIndex(where: { $0.id == id }) else { return }
      let wasCamera = vm.draft.outfitPhotos[index].isFromCamera
      let librarySlot = vm.draft.outfitPhotos.prefix(index).filter { !$0.isFromCamera }.count
      vm.draft.outfitPhotos.remove(at: index)
      if !wasCamera, selectedOutfitItems.indices.contains(librarySlot) {
        selectedOutfitItems.remove(at: librarySlot)
      }
    case .food:
      guard let index = vm.draft.foodPhotos.firstIndex(where: { $0.id == id }) else { return }
      let wasCamera = vm.draft.foodPhotos[index].isFromCamera
      let librarySlot = vm.draft.foodPhotos.prefix(index).filter { !$0.isFromCamera }.count
      vm.draft.foodPhotos.remove(at: index)
      if !wasCamera, selectedFoodItems.indices.contains(librarySlot) {
        selectedFoodItems.remove(at: librarySlot)
      }
    }
  }

  private func submit() async {
    vm.isBusy = true
    vm.errorMessage = nil
    defer { vm.isBusy = false }

    do {
      let dailyUrls = try await uploadImages(vm.draft.dailyPhotos, kind: .daily)
      let outfitUrls = try await uploadImages(vm.draft.outfitPhotos, kind: .outfit)
      let foodUrls = try await uploadImages(vm.draft.foodPhotos, kind: .food)

      let body = APIClient.DiaryEntryUpsertBody(
        entryDate: vm.draft.entryDate,
        moodStressedRelaxed: vm.draft.moodStressedRelaxed,
        moodSadHappy: vm.draft.moodSadHappy,
        moodTiredEnergetic: vm.draft.moodTiredEnergetic,
        photoDailyUrls: dailyUrls,
        photoFoodUrls: foodUrls,
        photoOutfitUrls: outfitUrls,
        journalHighlight: nil,
        journalLowlight: nil,
        journalDaily: DiaryJournalRules.normalizeNewlines(vm.draft.journalDaily).nilIfBlank,
        spotifyTrackUrl: vm.draft.spotifyTrackUri,
        spotifyTrackTitle: vm.draft.spotifyTrackTitle,
        spotifyTrackArtist: vm.draft.spotifyArtistLine,
        spotifyTrackAlbumName: vm.draft.spotifyAlbumName,
        spotifyTrackArtworkUrl: vm.draft.spotifyArtworkUrlString
      )

      let todayEntries = try await APIClient.getDiaryEntries(
        session: session,
        pairId: pairId,
        from: vm.draft.entryDate,
        to: vm.draft.entryDate
      )
      let mine = todayEntries.first { $0.authorUserId == session.user.id }
      if let mine {
        _ = try await APIClient.patchDiaryEntry(
          session: session,
          pairId: pairId,
          entryId: mine.id,
          body: body
        )
      } else {
        _ = try await APIClient.createDiaryEntry(
          session: session,
          pairId: pairId,
          body: body
        )
      }

      NotificationCenter.default.post(name: .gammyTimelineNeedsRefresh, object: nil)
      DiaryDraftStore.clear(entryDate: vm.draft.entryDate)
      await onSubmitted()
      GammyFeedback.completed()
      dismiss()
    } catch {
      vm.errorMessage = error.localizedDescription
    }
  }

  private func uploadImages(_ images: [DiarySelectedImage], kind: DiaryPhotoKind) async throws -> [String] {
    if images.isEmpty { return [] }

    let maxConcurrentUploads = 3
    var urls = Array(repeating: "", count: images.count)

    var startIndex = 0
    while startIndex < images.count {
      let endIndex = min(startIndex + maxConcurrentUploads, images.count)
      try await withThrowingTaskGroup(of: (Int, String).self) { group in
        for index in startIndex..<endIndex {
          let image = images[index]
          group.addTask {
            let preparedData = image.image.preparedUploadData(
              originalData: image.rawData,
              maxPayloadBytes: maxUploadPayloadBytes,
              preferredBytes: preferredUploadBytes
            )
            let uploaded = try await APIClient.uploadDiaryImage(
              session: session,
              pairId: pairId,
              kind: kind.rawValue,
              entryDate: vm.draft.entryDate,
              data: preparedData,
              fileName: image.fileName,
              contentType: image.contentType
            )
            return (index, "\(uploaded.bucket)/\(uploaded.objectPath)")
          }
        }

        for try await (index, url) in group {
          urls[index] = url
        }
      }
      startIndex = endIndex
    }

    return urls
  }

  static func makeEntryDateString(dayOffset: Int, timeZone: TimeZone) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let date = calendar.date(byAdding: .day, value: dayOffset, to: Date()) ?? Date()
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }
}

// MARK: - Photo source (library vs camera)

private struct DiaryPhotoSourceSection: View {
  @EnvironmentObject private var localization: AppLocalization

  @Binding var pickerSelection: [PhotosPickerItem]
  let images: [DiarySelectedImage]
  let onCameraImage: (UIImage) -> Void
  let onRemove: (UUID) -> Void

  @State private var showSourceDialog = false
  @State private var showLibraryPicker = false
  @State private var showCameraCapture = false
  @State private var cameraCapturedUIImage: UIImage?
  @State private var showCameraAccessDenied = false
  @State private var showCameraUnavailable = false
  @State private var pendingRemovalPhotoId: UUID?

  var body: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Button {
        showSourceDialog = true
      } label: {
        Label(localization.string("Choose photo"), systemImage: "photo.on.rectangle.angled")
      }
      .buttonStyle(GammySecondaryButtonStyle())

      if images.isEmpty {
        Text(localization.string("No photo selected yet."))
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: GammyTheme.Spacing.sm) {
            ForEach(images) { item in
              Button {
                pendingRemovalPhotoId = item.id
              } label: {
                ZStack(alignment: .topTrailing) {
                  Image(uiImage: item.image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                  Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, GammyTheme.error)
                    .font(.title3)
                    .padding(5)
                }
              }
              .buttonStyle(.plain)
              .accessibilityLabel(localization.string("Remove photo"))
              .accessibilityHint(localization.string("Tap the photo to remove it from this diary entry."))
            }
          }
          .padding(.vertical, GammyTheme.Spacing.xs)
        }
      }
    }
    .photosPicker(
      isPresented: $showLibraryPicker,
      selection: $pickerSelection,
      maxSelectionCount: 5,
      matching: .images
    )
    .confirmationDialog(
      localization.string("Add a photo"),
      isPresented: $showSourceDialog,
      titleVisibility: .visible
    ) {
      Button(localization.string("Photo Library")) {
        showLibraryPicker = true
      }
      Button(localization.string("Take Photo")) {
        Task { await requestCameraAccessAndCapture() }
      }
      Button(localization.string("Cancel"), role: .cancel) {}
    } message: {
      Text(localization.string("Choose whether to pick from your library or use the camera."))
    }
    .fullScreenCover(isPresented: $showCameraCapture) {
      ZStack {
        Color.black
          .ignoresSafeArea()
        GammyCameraImagePicker(capturedImage: $cameraCapturedUIImage, isPresented: $showCameraCapture)
          .ignoresSafeArea()
      }
    }
    .onChange(of: cameraCapturedUIImage) { _, new in
      guard let new else { return }
      onCameraImage(new)
      cameraCapturedUIImage = nil
    }
    .alert(localization.string("Camera access"), isPresented: $showCameraAccessDenied) {
      Button(localization.string("Open Settings")) {
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
      }
      Button(localization.string("Cancel"), role: .cancel) {}
    } message: {
      Text(localization.string("Allow camera access in Settings to take photos for your diary."))
    }
    .alert(localization.string("Camera unavailable"), isPresented: $showCameraUnavailable) {
      Button(localization.string("OK"), role: .cancel) {}
    } message: {
      Text(localization.string("Camera isn’t available on this device."))
    }
    .alert(
      localization.string("Remove photo?"),
      isPresented: Binding(
        get: { pendingRemovalPhotoId != nil },
        set: { if !$0 { pendingRemovalPhotoId = nil } }
      )
    ) {
      Button(localization.string("Cancel"), role: .cancel) {
        pendingRemovalPhotoId = nil
      }
      Button(localization.string("Delete"), role: .destructive) {
        if let id = pendingRemovalPhotoId {
          onRemove(id)
        }
        pendingRemovalPhotoId = nil
      }
    } message: {
      Text(localization.string("Are you sure you want to remove this selection?"))
    }
  }

  @MainActor
  private func requestCameraAccessAndCapture() async {
    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
      showCameraUnavailable = true
      return
    }

    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      showCameraCapture = true
    case .notDetermined:
      let granted = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
        AVCaptureDevice.requestAccess(for: .video) { c.resume(returning: $0) }
      }
      if granted {
        showCameraCapture = true
      } else {
        showCameraAccessDenied = true
      }
    case .denied, .restricted:
      showCameraAccessDenied = true
    @unknown default:
      showCameraAccessDenied = true
    }
  }
}

private struct SpotifyTrackSearchCard: View {
  let track: APIClient.SpotifyTrackSearchResult

  var body: some View {
    HStack(alignment: .center, spacing: GammyTheme.Spacing.sm) {
      artwork
      VStack(alignment: .leading, spacing: 4) {
        Text(track.name)
          .font(GammyTheme.Typography.bodyStrong)
          .foregroundStyle(GammyTheme.onSurface)
          .multilineTextAlignment(.leading)
          .lineLimit(2)
        Text(track.artistsDisplayLine)
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.primary.opacity(0.92))
          .lineLimit(2)
        HStack(spacing: GammyTheme.Spacing.xs) {
          if !track.album.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(track.album.name)
              .font(GammyTheme.Typography.footnote)
              .foregroundStyle(GammyTheme.onSurfaceSecondary)
              .lineLimit(1)
          }
          Spacer(minLength: 0)
        }
      }
    }
    .padding(GammyTheme.Spacing.sm)
    .background(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
        .fill(GammyTheme.surfaceContainerHigh.opacity(0.94))
    )
    .overlay(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
        .stroke(
          LinearGradient(
            colors: [
              GammyTheme.primary.opacity(0.38),
              GammyTheme.secondary.opacity(0.18),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          ),
          lineWidth: 1
        )
    )
    .shadow(color: GammyTheme.primary.opacity(0.06), radius: 10, y: 5)
  }

  @ViewBuilder
  private var artwork: some View {
    if let u = track.preferredArtworkURL {
      AsyncImage(url: u) { phase in
        switch phase {
        case .success(let img):
          img.resizable().scaledToFill()
        case .failure:
          artworkPlaceholder
        case .empty:
          ZStack { ProgressView().scaleEffect(0.75) }
        @unknown default:
          artworkPlaceholder
        }
      }
      .frame(width: 64, height: 64)
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .stroke(GammyTheme.outlineVariant.opacity(0.5), lineWidth: 1)
      )
    } else {
      artworkPlaceholder
    }
  }

  private var artworkPlaceholder: some View {
    ZStack {
      LinearGradient(
        colors: [GammyTheme.primary.opacity(0.38), GammyTheme.secondary.opacity(0.28)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )
      Image(systemName: "music.note")
        .font(.title2.weight(.medium))
        .foregroundStyle(.white.opacity(0.95))
    }
    .frame(width: 64, height: 64)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
  }
}

private extension String {
  var nilIfBlank: String? {
    let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}

private extension UIImage {
  func preparedUploadData(
    originalData: Data,
    maxPayloadBytes: Int,
    preferredBytes: Int
  ) -> Data {
    if originalData.count <= maxPayloadBytes {
      return originalData
    }

    var quality: CGFloat = 0.8
    var maxEdge: CGFloat = 2200
    var best = jpegData(compressionQuality: quality) ?? originalData

    while best.count > preferredBytes, quality >= 0.45 {
      if let next = downscaledJPEGData(maxEdge: maxEdge, compressionQuality: quality) {
        best = next
      }
      quality -= 0.1
      maxEdge = max(1280, maxEdge - 220)
    }

    return best
  }

  func downscaledJPEGData(maxEdge: CGFloat, compressionQuality: CGFloat) -> Data? {
    let longest = max(size.width, size.height)
    guard longest > 0 else { return nil }
    if longest <= maxEdge {
      return jpegData(compressionQuality: compressionQuality)
    }
    let scale = maxEdge / longest
    let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
    let renderer = UIGraphicsImageRenderer(size: target)
    let rendered = renderer.image { _ in
      self.draw(in: CGRect(origin: .zero, size: target))
    }
    return rendered.jpegData(compressionQuality: compressionQuality)
  }
}
