import Supabase
import SwiftUI

struct EntryDetailView: View {
  let session: Session
  let pairId: UUID
  let date: String

  @State private var detail: DiaryEntryDetailResponse?
  @State private var isLoading = true
  @State private var errorMessage: String?

  var body: some View {
    ScrollView {
      VStack(spacing: GammyTheme.Spacing.lg) {
        headerCard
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
    .navigationTitle(date)
    .navigationBarTitleDisplayMode(.inline)
    .task { await load() }
  }

  private var headerCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(String(localized: "Shared Day Story"))
        .font(GammyTheme.Typography.section)
      Text(date)
        .font(.headline)
        .foregroundStyle(GammyTheme.onSurfaceVariant)

      if let detail {
        lockBadge(detail: detail)
      } else if isLoading {
        Text(String(localized: "Loading details…"))
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .gammyCard()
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
      if detail.lockReason == "delayed_reveal", let sec = detail.countdownSeconds {
        Text("Partner unlocks in \(formatCountdown(sec))")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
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
      entryCard(
        title: String(localized: "You"),
        accent: GammyTheme.accent,
        entry: detail.viewerEntry,
        placeholder: String(localized: "You did not submit an entry for this day.")
      )

      if detail.canViewPartnerContent {
        entryCard(
          title: String(localized: "Partner"),
          accent: GammyTheme.primary,
          entry: detail.partnerEntry,
          placeholder: String(localized: "Your partner has not submitted yet.")
        )
      } else {
        lockedPartnerCard(detail)
      }
    }
  }

  private func lockedPartnerCard(_ detail: DiaryEntryDetailResponse) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(String(localized: "Partner"))
        .font(.title3.weight(.semibold))
      Text(lockDescription(detail.lockReason))
        .font(.subheadline)
        .foregroundStyle(.secondary)
      if detail.lockReason == "delayed_reveal", let sec = detail.countdownSeconds {
        Text("Unlocks in \(formatCountdown(sec))")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(GammyTheme.primary)
      }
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
        moodAxesSummary(entry: entry, accent: accent)
      }

      if let entry {
        mediaSection(title: String(localized: "Daily"), urls: entry.photoDailyUrls)
        mediaSection(title: String(localized: "Outfit"), urls: entry.photoOutfitUrls)
        mediaSection(title: String(localized: "Food"), urls: entry.photoFoodUrls)
        textBlock(title: String(localized: "Highlight"), text: entry.journalHighlight)
        textBlock(title: String(localized: "Lowlight"), text: entry.journalLowlight)
        textBlock(title: String(localized: "Diary"), text: entry.journalDaily)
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
  private func moodAxesSummary(entry: DiaryEntryDTO?, accent: Color) -> some View {
    if let entry {
      VStack(alignment: .trailing, spacing: 2) {
        Text("\(String(localized: "Stressed–Relaxed")) \(entry.moodStressedRelaxed)")
        Text("\(String(localized: "Sad–Happy")) \(entry.moodSadHappy)")
        Text("\(String(localized: "Tired–Energetic")) \(entry.moodTiredEnergetic)")
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(accent)
    } else {
      Text(String(localized: "No mood"))
        .font(.caption.weight(.semibold))
        .foregroundStyle(accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(accent.opacity(0.12)))
    }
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
              mediaThumb(url: url)
            }
          }
        }
      }
    }
  }

  private func mediaThumb(url: String) -> some View {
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
    case "delayed_reveal":
      return String(localized: "Both entries are submitted. Partner content unlocks after the reveal delay.")
    default:
      return String(localized: "Partner content is not available yet.")
    }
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
