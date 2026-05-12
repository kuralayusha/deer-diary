import Supabase
import SwiftUI
import UIKit

struct EntryDetailView: View {
  let session: Session
  let pairId: UUID
  let date: String

  @State private var detail: DiaryEntryDetailResponse?
  @State private var isLoading = true
  @State private var errorMessage: String?
  @State private var zoomedPhotoURL: String?
  @State private var carouselPhotoURLs: [String] = []
  @State private var selectedCarouselURL: String?
  @EnvironmentObject private var root: RootFlowViewModel

  var body: some View {
    ScrollView {
      VStack(spacing: GammyTheme.Spacing.lg) {
        headerRow
        if isLoading {
          ProgressView()
            .padding(.vertical, 24)
        } else if let errorMessage {
          VStack(spacing: 8) {
            Text(errorMessage)
              .foregroundStyle(GammyTheme.error)
            Button(String(localized: "Retry")) {
              Task { await load() }
            }
            .buttonStyle(GammyPrimaryButtonStyle())
          }
          .gammyCard()
        } else if let detail {
          compareCards(detail)
        } else {
          Text(String(localized: "No details available"))
            .foregroundStyle(.secondary)
            .gammyCard()
        }
      }
      .padding(GammyTheme.Spacing.md)
    }
    .gammyGlassBackground()
    .navigationTitle(Self.displayDate(date))
    .navigationBarTitleDisplayMode(.inline)
    .task { await load() }
    .overlay {
      if let zoomedPhotoURL {
        Color.black.opacity(0.32)
          .ignoresSafeArea()
          .onTapGesture { self.zoomedPhotoURL = nil }
        zoomedPhoto(url: zoomedPhotoURL)
          .padding(GammyTheme.Spacing.lg)
      }
    }
    .fullScreenCover(
      isPresented: Binding(
        get: { selectedCarouselURL != nil },
        set: { if !$0 { selectedCarouselURL = nil } }
      )
    ) {
      photoCarousel
    }
  }

  private var headerRow: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(Self.displayDate(date))
        .font(GammyTheme.Typography.section)
        .foregroundStyle(GammyTheme.onSurface)
      Spacer()
      if let detail {
        lockBadge(detail: detail)
      } else if isLoading {
        Text(String(localized: "Loading…"))
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .top)
  }

  @ViewBuilder
  private func lockBadge(detail: DiaryEntryDetailResponse) -> some View {
    if detail.canViewPartnerContent {
      Label(String(localized: "Both entries unlocked"), systemImage: "lock.open.fill")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(GammyTheme.success)
    } else if detail.canOpen {
      Label(String(localized: "Your entry is visible"), systemImage: "person.fill")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(GammyTheme.primary)
    } else {
      Label(String(localized: "Locked"), systemImage: "lock.fill")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(GammyTheme.warning)
      Text(lockDescription(detail.lockReason))
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }

  private func compareCards(_ detail: DiaryEntryDetailResponse) -> some View {
    VStack(spacing: GammyTheme.Spacing.md) {
      if detail.canViewPartnerContent {
        entryCard(
          title: partnerName(detail),
          accent: GammyTheme.primary,
          entry: detail.partnerEntry,
          placeholder: String(localized: "Your partner has not submitted yet.")
        )
      } else {
        lockedPartnerCard(detail)
      }

      entryCard(
        title: viewerName(detail),
        accent: GammyTheme.accent,
        entry: detail.viewerEntry,
        placeholder: String(localized: "You did not submit an entry for this day.")
      )
    }
  }

  private func lockedPartnerCard(_ detail: DiaryEntryDetailResponse) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(partnerName(detail))
        .font(.title3.weight(.semibold))
      Text(lockDescription(detail.lockReason))
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .gammyCard()
    .accessibilityLabel(String(localized: "Partner card locked"))
  }

  private func entryCard(
    title: String,
    accent: Color,
    entry: DiaryEntryDTO?,
    placeholder: String
  ) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(title)
          .font(.title3.weight(.semibold))
        Spacer()
      }

      if let entry {
        moodAxesSummary(entry: entry)
        mediaSection(title: String(localized: "Daily"), urls: entry.photoDailyUrls)
        mediaSection(title: String(localized: "Food"), urls: entry.photoFoodUrls)
        mediaSection(title: String(localized: "Outfit"), urls: entry.photoOutfitUrls)
        textBlock(title: String(localized: "Diary"), text: entry.journalDaily)
        songCard(uri: entry.spotifyTrackUrl)
      } else {
        Text(placeholder)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .gammyCard()
    .overlay(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
        .stroke(accent.opacity(0.25), lineWidth: 1)
    )
    .accessibilityLabel(Text(title))
  }

  @ViewBuilder
  private func moodAxesSummary(entry: DiaryEntryDTO) -> some View {
    VStack(spacing: GammyTheme.Spacing.sm) {
      moodBar(label: String(localized: "Stressed–Relaxed"), value: entry.moodStressedRelaxed)
      moodBar(label: String(localized: "Sad–Happy"), value: entry.moodSadHappy)
      moodBar(label: String(localized: "Tired–Energetic"), value: entry.moodTiredEnergetic)
    }
  }

  private func moodBar(label: String, value: Int) -> some View {
    VStack(alignment: .leading, spacing: 4) {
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
  private func mediaSection(title: String, urls: [String]) -> some View {
    if !urls.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        Text(title)
          .font(.subheadline.weight(.semibold))
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 10) {
            ForEach(Array(urls.enumerated()), id: \.offset) { _, url in
              mediaThumb(url: url, allUrls: urls)
            }
          }
        }
      }
    }
  }

  private func mediaThumb(url: String, allUrls: [String]) -> some View {
    AsyncImage(url: URL(string: url)) { phase in
      switch phase {
      case .success(let image):
        image
          .resizable()
          .scaledToFill()
      case .failure:
        placeholderThumb
      case .empty:
        ZStack {
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(GammyTheme.surfaceContainerHigh)
          ProgressView()
        }
      @unknown default:
        placeholderThumb
      }
    }
    .frame(width: 108, height: 108)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .onTapGesture {
      carouselPhotoURLs = allUrls
      selectedCarouselURL = url
    }
    .onLongPressGesture(minimumDuration: 0.35) {
      GammyFeedback.stepChanged()
      zoomedPhotoURL = url
    }
  }

  private var placeholderThumb: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(GammyTheme.surfaceContainerHigh)
      Image(systemName: "photo.fill")
        .foregroundStyle(.secondary)
    }
  }

  @ViewBuilder
  private func textBlock(title: String, text: String?) -> some View {
    if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
        Text(text)
          .font(.body)
          .foregroundStyle(GammyTheme.onSurface)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  @MainActor
  private func load() async {
    isLoading = true
    errorMessage = nil
    defer { isLoading = false }
    do {
      detail = try await APIClient.getDiaryEntryDetail(
        session: session,
        pairId: pairId,
        date: date
      )
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  private func lockDescription(_ reason: String?) -> String {
    switch reason {
    case "missing_own_entry":
      return String(localized: "Submit your own entry first to unlock partner content.")
    default:
      return String(localized: "Partner content is not available yet.")
    }
  }

  @ViewBuilder
  private func songCard(uri: String?) -> some View {
    if let uri, !uri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      Button {
        // TODO: Backend needs playlist context (playlist id/uri + track uri) so Spotify opens the pair playlist at this song.
        if let url = URL(string: uri) {
          UIApplication.shared.open(url)
        }
      } label: {
        HStack(spacing: GammyTheme.Spacing.sm) {
          ZStack {
            LinearGradient(
              colors: [GammyTheme.primary.opacity(0.42), GammyTheme.secondary.opacity(0.32)],
              startPoint: .topLeading,
              endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
              .font(.title2.weight(.medium))
              .foregroundStyle(.white.opacity(0.95))
          }
          .frame(width: 64, height: 64)
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

          VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: "Daily song"))
              .font(GammyTheme.Typography.bodyStrong)
              .foregroundStyle(GammyTheme.onSurface)
            Text(uri)
              .font(GammyTheme.Typography.footnote)
              .foregroundStyle(GammyTheme.onSurfaceSecondary)
              .lineLimit(2)
          }
          Spacer()
          Image(systemName: "arrow.up.right")
            .foregroundStyle(GammyTheme.primary)
        }
        .padding(GammyTheme.Spacing.sm)
        .background(
          RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
            .fill(GammyTheme.surfaceContainerHigh.opacity(0.94))
        )
      }
      .buttonStyle(.plain)
    }
  }

  private var photoCarousel: some View {
    ZStack(alignment: .topTrailing) {
      Color.black.ignoresSafeArea()
      TabView(selection: $selectedCarouselURL) {
        ForEach(carouselPhotoURLs, id: \.self) { url in
          AsyncImage(url: URL(string: url)) { phase in
            switch phase {
            case .success(let image):
              image.resizable().scaledToFit()
            case .empty:
              ProgressView().tint(.white)
            default:
              Image(systemName: "photo.fill")
                .font(.largeTitle)
                .foregroundStyle(.white.opacity(0.7))
            }
          }
          .tag(Optional(url))
          .padding()
        }
      }
      .tabViewStyle(.page)
      Button(String(localized: "Close")) {
        selectedCarouselURL = nil
      }
      .foregroundStyle(.white)
      .padding()
    }
  }

  private func zoomedPhoto(url: String) -> some View {
    AsyncImage(url: URL(string: url)) { phase in
      switch phase {
      case .success(let image):
        image.resizable().scaledToFit()
      case .empty:
        ProgressView()
      default:
        placeholderThumb
      }
    }
    .frame(maxWidth: .infinity, maxHeight: 420)
    .clipShape(RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous))
    .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
  }

  private func viewerName(_ detail: DiaryEntryDetailResponse) -> String {
    detail.viewerDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
      ?? name(for: detail.viewerUserId)
      ?? String(localized: "You")
  }

  private func partnerName(_ detail: DiaryEntryDetailResponse) -> String {
    detail.partnerDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfBlank
      ?? name(for: detail.partnerUserId)
      ?? String(localized: "Partner")
  }

  private func name(for userId: UUID) -> String? {
    guard let pair = root.activePair else { return nil }
    if pair.userAId == userId { return pair.displayNameA?.nilIfBlank }
    if pair.userBId == userId { return pair.displayNameB?.nilIfBlank }
    return nil
  }

  private static func displayDate(_ isoDate: String) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    guard let date = formatter.date(from: isoDate) else { return isoDate }
    let out = DateFormatter()
    out.calendar = Calendar(identifier: .gregorian)
    out.locale = .current
    out.dateFormat = "dd MMMM yyyy"
    return out.string(from: date)
  }

  private func formatCountdown(_ seconds: Int) -> String {
    let d = seconds / 86_400
    let h = (seconds % 86_400) / 3600
    if d > 0 { return "\(d)d \(h)h" }
    let m = (seconds % 3600) / 60
    if h > 0 { return "\(h)h \(m)m" }
    return "\(m)m"
  }
}

private extension String {
  var nilIfBlank: String? {
    let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
