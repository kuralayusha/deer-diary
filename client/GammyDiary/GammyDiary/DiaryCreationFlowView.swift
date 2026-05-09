import AVFoundation
import Combine
import Foundation
import PhotosUI
import Supabase
import SwiftUI
import UIKit

private enum DiaryPhotoKind: String, CaseIterable {
  case daily
  case outfit
  case food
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
  var moodScore: Int = 5
  var journalHighlight = ""
  var journalLowlight = ""
}

@MainActor
private final class DiaryCreationViewModel: ObservableObject {
  @Published var draft = DiaryEntryDraft()
  @Published var currentStepIndex = 0
  @Published var isBusy = false
  @Published var errorMessage: String?

  let steps: [String] = [
    String(localized: "Add your daily photo"),
    String(localized: "Optional outfit photo"),
    String(localized: "Optional food photo"),
    String(localized: "How was your mood?"),
    String(localized: "Best moment"),
    String(localized: "Hardest moment"),
  ]

  var isLastStep: Bool { currentStepIndex == steps.count - 1 }

  func validateCurrentStep() -> Bool {
    if currentStepIndex == 0, draft.dailyPhotos.isEmpty {
      errorMessage = String(localized: "Please add at least one daily photo.")
      return false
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
  @State private var moodSliderValue = 5.0
  @FocusState private var focusedField: FocusField?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private let maxUploadPayloadBytes = 4_000_000
  private let preferredUploadBytes = 2_800_000

  private enum FocusField: Hashable {
    case highlight
    case lowlight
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

  private var primaryDisabled: Bool {
    vm.currentStepIndex == 0 && vm.draft.dailyPhotos.isEmpty
  }

  private var isOptionalPhotoStep: Bool {
    vm.currentStepIndex == 1 || vm.currentStepIndex == 2
  }

  private var optionalStepHasPhotos: Bool {
    switch vm.currentStepIndex {
    case 1: return !vm.draft.outfitPhotos.isEmpty
    case 2: return !vm.draft.foodPhotos.isEmpty
    default: return false
    }
  }

  /// Opsiyonel foto adımlarında veri yoksa ana CTA **Skip** (gri), varsa **Continue** (gradient).
  private var primaryUsesMutedStyle: Bool {
    isOptionalPhotoStep && !optionalStepHasPhotos
  }

  private var diaryPrimaryTitle: String {
    if vm.isLastStep { return String(localized: "Finish") }
    if primaryUsesMutedStyle { return String(localized: "Skip") }
    return String(localized: "Continue")
  }

  private var primaryAccessibilityHint: String? {
    if primaryDisabled {
      return String(localized: "Add at least one daily photo to continue.")
    }
    if primaryUsesMutedStyle {
      return String(localized: "Skips adding photos for this step.")
    }
    return nil
  }

  /// Nav bar: `Create Diary` + seçilen günün tarihi (menüden gelen `initialEntryDate` veya bugün).
  private var createDiaryNavigationTitle: String {
    let dayMonth = formattedDayMonth(for: vm.draft.entryDate)
    return String(localized: "Create Diary — \(dayMonth)", comment: "Title with entry date, e.g. Create Diary — 09 May")
  }

  var body: some View {
    GammySteppedFlowChrome(
      currentStepOneBased: vm.currentStepIndex + 1,
      totalSteps: vm.steps.count,
      progressAccessibilityLabel: String(localized: "Diary creation progress"),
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
      primaryUsesMutedStyle: primaryUsesMutedStyle
    )
    .animation(flowAnimation, value: vm.currentStepIndex)
    .gammyGlassBackground()
    .navigationTitle(createDiaryNavigationTitle)
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      applyInitialEntryDateIfNeeded()
      moodSliderValue = Double(vm.draft.moodScore)
    }
    .onChange(of: vm.currentStepIndex) { _, newValue in
      if newValue == 3 {
        moodSliderValue = Double(vm.draft.moodScore)
      }
      if newValue == 4 {
        focusedField = .highlight
      } else if newValue == 5 {
        focusedField = .lowlight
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
      Text(vm.steps[vm.currentStepIndex])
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
      return String(localized: "Add at least one photo for this entry.")
    case 1:
      return String(localized: "Add an outfit snap if you’d like, or tap Skip below to continue.")
    case 2:
      return String(localized: "Add a food photo if you’d like, or tap Skip below to continue.")
    case 3:
      return String(localized: "Drag the slider to capture how the day felt overall.")
    case 4:
      return String(localized: "Optional — a sentence about the highlight of your day.")
    default:
      return String(localized: "Optional — a sentence about the toughest moment.")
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
    out.locale = .current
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
      photoStep(kind: .daily, selection: $selectedDailyItems, images: vm.draft.dailyPhotos)
    case 1:
      photoStep(kind: .outfit, selection: $selectedOutfitItems, images: vm.draft.outfitPhotos)
    case 2:
      photoStep(kind: .food, selection: $selectedFoodItems, images: vm.draft.foodPhotos)
    case 3:
      moodStep
    case 4:
      highlightStep
    default:
      lowlightStep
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
      vm.errorMessage = String(localized: "Could not use this photo.")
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
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Slider(
        value: $moodSliderValue,
        in: 1 ... 10,
        step: 1,
        onEditingChanged: { isEditing in
          if !isEditing {
            vm.draft.moodScore = Int(moodSliderValue.rounded())
          }
        }
      )
      .accessibilityLabel(String(localized: "Mood score"))

      Text("\(Int(moodSliderValue.rounded()))/10")
        .font(GammyTheme.Typography.footnote)
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
    }
  }

  private var highlightStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
      Text(String(localized: "Highlight"))
        .font(GammyTheme.Typography.flowCardTitle)

      TextField(String(localized: "Best moment of the day"), text: $vm.draft.journalHighlight, axis: .vertical)
        .lineLimit(3 ... 6)
        .gammyInputField()
        .focused($focusedField, equals: .highlight)
        .submitLabel(.next)
    }
  }

  private var lowlightStep: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
      Text(String(localized: "Lowlight"))
        .font(GammyTheme.Typography.flowCardTitle)

      TextField(String(localized: "Hardest moment of the day"), text: $vm.draft.journalLowlight, axis: .vertical)
        .lineLimit(3 ... 6)
        .gammyInputField()
        .focused($focusedField, equals: .lowlight)
        .submitLabel(.done)
        .onSubmit { Task { await handleNext() } }
    }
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
    Task { await handleNext() }
  }

  private func handleNext() async {
    guard !vm.isBusy else { return }
    guard vm.validateCurrentStep() else { return }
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
        moodScore: vm.draft.moodScore,
        photoDailyUrls: dailyUrls,
        photoFoodUrls: foodUrls,
        photoOutfitUrls: outfitUrls,
        journalHighlight: vm.draft.journalHighlight.nilIfBlank,
        journalLowlight: vm.draft.journalLowlight.nilIfBlank,
        spotifyTrackUrl: nil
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

  var body: some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Button {
        showSourceDialog = true
      } label: {
        Label(String(localized: "Choose photo"), systemImage: "photo.on.rectangle.angled")
      }
      .buttonStyle(GammySecondaryButtonStyle())

      if images.isEmpty {
        Text(String(localized: "No photo selected yet."))
          .font(GammyTheme.Typography.footnote)
          .foregroundStyle(GammyTheme.onSurfaceSecondary)
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: GammyTheme.Spacing.sm) {
            ForEach(images) { item in
              Button {
                onRemove(item.id)
              } label: {
                Image(uiImage: item.image)
                  .resizable()
                  .scaledToFill()
                  .frame(width: 88, height: 88)
                  .clipShape(RoundedRectangle(cornerRadius: 10))
              }
              .buttonStyle(.plain)
              .accessibilityLabel(String(localized: "Remove photo"))
              .accessibilityHint(String(localized: "Tap the photo to remove it from this diary entry."))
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
      String(localized: "Add a photo"),
      isPresented: $showSourceDialog,
      titleVisibility: .visible
    ) {
      Button(String(localized: "Photo Library")) {
        showLibraryPicker = true
      }
      Button(String(localized: "Take Photo")) {
        Task { await requestCameraAccessAndCapture() }
      }
      Button(String(localized: "Cancel"), role: .cancel) {}
    } message: {
      Text(String(localized: "Choose whether to pick from your library or use the camera."))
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
    .alert(String(localized: "Camera access"), isPresented: $showCameraAccessDenied) {
      Button(String(localized: "Open Settings")) {
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
      }
      Button(String(localized: "Cancel"), role: .cancel) {}
    } message: {
      Text(String(localized: "Allow camera access in Settings to take photos for your diary."))
    }
    .alert(String(localized: "Camera unavailable"), isPresented: $showCameraUnavailable) {
      Button(String(localized: "OK"), role: .cancel) {}
    } message: {
      Text(String(localized: "Camera isn’t available on this device."))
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
