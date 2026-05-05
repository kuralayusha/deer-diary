import SwiftUI
import Supabase

/// Pair kurulumu bittikten sonra: kart zaman çizelgesi.
struct PairDiaryHomeView: View {
  let session: Session
  let pairId: UUID

  @State private var timeline: DiaryTimelineResponse?
  @State private var loadError: String?
  @State private var isLoading = true

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        if isLoading {
          ProgressView()
            .padding(.vertical, 32)
        } else if let loadError {
          Text(loadError)
            .foregroundStyle(GammyTheme.error)
          Button(String(localized: "Retry")) {
            Task { await load() }
          }
          .buttonStyle(.borderedProminent)
          .tint(GammyTheme.primary)
        } else if let timeline {
          ForEach(timeline.segments, id: \.segmentId) { seg in
            timelineCard(seg: seg, timeline: timeline)
          }
        } else {
          Text(String(localized: "No timeline data"))
            .foregroundStyle(.secondary)
        }
      }
      .padding(16)
    }
    .background(GammyTheme.surface)
    .navigationTitle(String(localized: "Shared diary"))
    .navigationBarTitleDisplayMode(.inline)
    .task { await load() }
  }

  @MainActor
  private func load() async {
    isLoading = true
    loadError = nil
    defer { isLoading = false }
    do {
      timeline = try await APIClient.getPairDiaryTimeline(session: session, pairId: pairId)
    } catch {
      loadError = error.localizedDescription
    }
  }

  @ViewBuilder
  private func timelineCard(seg: TimelineSegmentDTO, timeline: DiaryTimelineResponse) -> some View {
    switch seg.kind {
    case "day":
      dayCard(seg: seg, timeline: timeline)
    case "gap":
      gapCard(seg: seg)
    default:
      EmptyView()
    }
  }

  private func dayCard(seg: TimelineSegmentDTO, timeline: DiaryTimelineResponse) -> some View {
    let dateLabel = seg.date ?? "—"
    let canOpen = seg.canOpen ?? false
    let sideA = seg.sideASubmitted ?? false
    let sideB = seg.sideBSubmitted ?? false

    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .center, spacing: 12) {
        tickCircle(filled: sideA)
        Spacer(minLength: 8)
        Text(dateLabel)
          .font(.headline)
          .multilineTextAlignment(.center)
        Spacer(minLength: 8)
        tickCircle(filled: sideB)
      }

      if let sec = seg.countdownSeconds, sec > 0, seg.lockReason == "delayed_reveal" {
        Text("Unlocks in \(Self.formatCountdown(sec))")
          .font(.caption.weight(.medium))
          .foregroundStyle(GammyTheme.primary)
          .frame(maxWidth: .infinity)
      }

      if !canOpen, seg.lockReason == "missing_own_entry" {
        Text(String(localized: "You didn’t submit that day — you can’t open this entry yet."))
          .font(.caption)
          .foregroundStyle(GammyTheme.onSurfaceVariant)
      }

      if canOpen {
        NavigationLink {
          Text(String(localized: "Entry detail"))
            .navigationTitle(dateLabel)
        } label: {
          Text(String(localized: "Open"))
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(GammyTheme.primary)
      }
    }
    .padding(16)
    .background(
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .fill(GammyTheme.surfaceContainerHigh.opacity(0.9))
    )
    .opacity(canOpen ? 1 : 0.85)
  }

  private func gapCard(seg: TimelineSegmentDTO) -> some View {
    let from = seg.fromDate ?? ""
    let to = seg.toDate ?? ""
    let days = seg.gapDays ?? 0
    return HStack(spacing: 12) {
      Image(systemName: "exclamationmark.circle.fill")
        .foregroundStyle(GammyTheme.error)
      VStack(alignment: .leading, spacing: 4) {
        Text(String(localized: "No entries"))
          .font(.headline)
        Text("\(from) – \(to) · \(days)d")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      Spacer()
      Image(systemName: "exclamationmark.circle.fill")
        .foregroundStyle(GammyTheme.error)
    }
    .padding(16)
    .background(
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .fill(GammyTheme.surfaceContainerHigh.opacity(0.6))
    )
  }

  private func tickCircle(filled: Bool) -> some View {
    ZStack {
      Circle()
        .strokeBorder(GammyTheme.outlineVariant, lineWidth: 2)
        .frame(width: 28, height: 28)
      if filled {
        Image(systemName: "checkmark")
          .font(.caption.weight(.bold))
          .foregroundStyle(GammyTheme.primary)
      }
    }
  }

  private static func formatCountdown(_ seconds: Int) -> String {
    let d = seconds / 86_400
    let h = (seconds % 86_400) / 3600
    if d > 0 { return "\(d)d \(h)h" }
    let m = (seconds % 3600) / 60
    if h > 0 { return "\(h)h \(m)m" }
    return "\(m)m"
  }
}
