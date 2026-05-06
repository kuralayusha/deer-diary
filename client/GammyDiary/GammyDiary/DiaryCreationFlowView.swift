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

  var title: String {
    switch self {
    case .daily: return String(localized: "Daily photo")
    case .outfit: return String(localized: "Optional outfit photo")
    case .food: return String(localized: "Optional food photo")
    }
  }
}

private struct DiarySelectedImage: Identifiable {
  let id = UUID()
  let image: UIImage
  let rawData: Data
  let fileName: String
  let contentType: String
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
    String(localized: "Step 1 - Daily photo"),
    String(localized: "Step 2 - Optional outfit photo"),
    String(localized: "Step 3 - Optional food photo"),
    String(localized: "Step 4 - Mood & notes"),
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
  /// Karttan açıldığında API günü (`yyyy-MM-dd`); yoksa bugün/dün seçicide varsayılan bugün.
  let initialEntryDate: String?
  /// Zaman çizelgesi ile aynı IANA TZ; bugün/dün ve kart günü bu takvime göre.
  let viewerIanaTimeZone: String?
  let onSubmitted: () async -> Void

  @StateObject private var vm = DiaryCreationViewModel()
  @State private var selectedDailyItems: [PhotosPickerItem] = []
  @State private var selectedOutfitItems: [PhotosPickerItem] = []
  @State private var selectedFoodItems: [PhotosPickerItem] = []
  @State private var moodSliderValue = 5.0
  @FocusState private var focusedField: FocusField?
  @Environment(\.dismiss) private var dismiss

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

  private var progressCurrent: Double { Double(vm.currentStepIndex + 1) }
  private var progressTotal: Double { Double(vm.steps.count) }
  private var progressAccessibilityText: String {
    "Step \(vm.currentStepIndex + 1) of \(vm.steps.count)"
  }
  private var backButtonText: Text { Text(String(localized: "Back")) }
  private var nextButtonText: Text {
    vm.isLastStep ? Text(String(localized: "Finish")) : Text(String(localized: "Next"))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
        Text(String(localized: "Diary Creation"))
          .font(GammyTheme.Typography.section)

        entryDayPicker

        ProgressView(value: progressCurrent, total: progressTotal)
          .tint(GammyTheme.primary)
          .accessibilityLabel(String(localized: "Diary creation progress"))
          .accessibilityValue(progressAccessibilityText)

        Text(vm.steps[vm.currentStepIndex])
          .font(.headline)
          .id(vm.currentStepIndex)

        stepBody

        errorView

        HStack(spacing: GammyTheme.Spacing.sm) {
          Button(action: runBackStep) {
            backButtonText
          }
          .buttonStyle(GammySecondaryButtonStyle())
          .disabled(vm.isBusy)

          Spacer()

          Button(action: runNextStep) {
            nextButtonText
          }
          .buttonStyle(GammyPrimaryButtonStyle())
          .disabled(vm.isBusy)
        }
      }
    }
    .gammyCard()
    .padding(GammyTheme.Spacing.xl)
    .gammyGlassBackground()
    .navigationTitle(String(localized: "Create Diary"))
    .navigationBarTitleDisplayMode(.inline)
    .scrollDismissesKeyboard(.interactively)
    .onTapGesture {
      focusedField = nil
    }
    .onAppear {
      applyInitialEntryDateIfNeeded()
      moodSliderValue = Double(vm.draft.moodScore)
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

  private var entryDayPicker: some View {
    let tz = entryTimeZone()
    let today = Self.makeEntryDateString(dayOffset: 0, timeZone: tz)
    let yesterday = Self.makeEntryDateString(dayOffset: -1, timeZone: tz)
    return VStack(alignment: .leading, spacing: GammyTheme.Spacing.xs) {
      Text(String(localized: "Which day?"))
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(GammyTheme.onSurfaceVariant)
      Picker(String(localized: "Entry day"), selection: entryDayPickerBinding(today: today, yesterday: yesterday)) {
        Text(String(localized: "Today")).tag(today)
        Text(String(localized: "Yesterday")).tag(yesterday)
      }
      .pickerStyle(.segmented)
    }
    .accessibilityElement(children: .combine)
  }

  private func entryDayPickerBinding(today: String, yesterday: String) -> Binding<String> {
    Binding(
      get: { vm.draft.entryDate == yesterday ? yesterday : today },
      set: { vm.draft.entryDate = $0 }
    )
  }

  private func applyInitialEntryDateIfNeeded() {
    let tz = entryTimeZone()
    let today = Self.makeEntryDateString(dayOffset: 0, timeZone: tz)
    let yesterday = Self.makeEntryDateString(dayOffset: -1, timeZone: tz)
    guard let raw = initialEntryDate?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
      vm.draft.entryDate = today
      return
    }
    if raw == yesterday || raw == today {
      vm.draft.entryDate = raw
    } else {
      vm.draft.entryDate = today
    }
  }

  private var errorView: some View {
    Group {
      if let error = vm.errorMessage, !error.isEmpty {
        Text(error)
          .font(.footnote)
          .foregroundStyle(GammyTheme.error)
      }
    }
  }

  private var stepBody: AnyView {
    switch vm.currentStepIndex {
    case 0:
      return AnyView(photoStep(kind: .daily, selection: $selectedDailyItems, images: vm.draft.dailyPhotos))
    case 1:
      return AnyView(photoStep(kind: .outfit, selection: $selectedOutfitItems, images: vm.draft.outfitPhotos))
    case 2:
      return AnyView(photoStep(kind: .food, selection: $selectedFoodItems, images: vm.draft.foodPhotos))
    default:
      return AnyView(notesStep)
    }
  }

  private func photoStep(
    kind: DiaryPhotoKind,
    selection: Binding<[PhotosPickerItem]>,
    images: [DiarySelectedImage]
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(kind.title)
        .font(.headline)
      PhotosPicker(selection: selection, maxSelectionCount: 5, matching: .images) {
        Label(String(localized: "Choose photos"), systemImage: "photo.on.rectangle.angled")
      }
      .buttonStyle(GammySecondaryButtonStyle())

      if images.isEmpty {
        Text(String(localized: "No photo selected yet."))
          .font(.footnote)
          .foregroundStyle(GammyTheme.onSurfaceVariant)
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: 8) {
            ForEach(images) { item in
              ZStack(alignment: .topTrailing) {
                Image(uiImage: item.image)
                  .resizable()
                  .scaledToFill()
                  .frame(width: 88, height: 88)
                  .clipShape(RoundedRectangle(cornerRadius: 10))

                Button {
                  removePhoto(id: item.id, kind: kind)
                } label: {
                  Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.white, .black.opacity(0.6))
                }
                .offset(x: 6, y: -6)
              }
            }
          }
          .padding(.vertical, 4)
        }
      }
    }
  }

  private var notesStep: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(String(localized: "Mood score"))
        .font(.headline)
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
      Text("\(Int(moodSliderValue.rounded()))/10")
        .font(.footnote)
        .foregroundStyle(.secondary)

      Text(String(localized: "Highlight"))
        .font(.headline)
      TextField(String(localized: "Best moment of the day"), text: $vm.draft.journalHighlight, axis: .vertical)
        .lineLimit(3 ... 6)
        .gammyInputField()
        .focused($focusedField, equals: .highlight)

      Text(String(localized: "Lowlight"))
        .font(.headline)
      TextField(String(localized: "Hardest moment of the day"), text: $vm.draft.journalLowlight, axis: .vertical)
        .lineLimit(3 ... 6)
        .gammyInputField()
        .focused($focusedField, equals: .lowlight)
    }
  }

  private func handleNext() async {
    guard !vm.isBusy else { return }
    guard vm.validateCurrentStep() else { return }
    if vm.isLastStep {
      await submit()
      return
    }
    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { vm.currentStepIndex += 1 }
    GammyFeedback.stepChanged()
  }

  private func runNextStep() {
    Task {
      await handleNext()
    }
  }

  private func runBackStep() {
    if vm.currentStepIndex > 0 {
      withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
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
            contentType: "image/jpeg"
          )
        )
      }
    }

    switch kind {
    case .daily: vm.draft.dailyPhotos = output
    case .outfit: vm.draft.outfitPhotos = output
    case .food: vm.draft.foodPhotos = output
    }
  }

  private func removePhoto(id: UUID, kind: DiaryPhotoKind) {
    switch kind {
    case .daily:
      if let index = vm.draft.dailyPhotos.firstIndex(where: { $0.id == id }) {
        vm.draft.dailyPhotos.remove(at: index)
        if selectedDailyItems.indices.contains(index) {
          selectedDailyItems.remove(at: index)
        }
      }
    case .outfit:
      if let index = vm.draft.outfitPhotos.firstIndex(where: { $0.id == id }) {
        vm.draft.outfitPhotos.remove(at: index)
        if selectedOutfitItems.indices.contains(index) {
          selectedOutfitItems.remove(at: index)
        }
      }
    case .food:
      if let index = vm.draft.foodPhotos.firstIndex(where: { $0.id == id }) {
        vm.draft.foodPhotos.remove(at: index)
        if selectedFoodItems.indices.contains(index) {
          selectedFoodItems.remove(at: index)
        }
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

