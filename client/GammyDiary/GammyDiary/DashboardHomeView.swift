import Charts
import SwiftUI
import Supabase

/// `lib/dashboard/computePairDashboard.ts` ile aynı eşikler (istemci tarafı mesajlar).
private enum DashboardInsightsThresholds {
  static let minSharedDaysForPulse = 3
  static let minBothWroteDaysForSync = 3
  static let minWeeksWithTrendValues = 2
}

/// Pair ana ekranında Home sekmesi: ilişki özeti ve yumuşak metrikler.
struct DashboardHomeView: View {
  @EnvironmentObject private var auth: AuthViewModel
  @EnvironmentObject private var root: RootFlowViewModel
  @EnvironmentObject private var dashboardStore: PairDashboardStore
  @EnvironmentObject private var localization: AppLocalization

  @Environment(\.openURL) private var openURL

  /// DB snapshot boşken (eski entry'ler) `EntryDetailView` gibi canlı Spotify meta'sını çekip cache'leriz.
  @State private var spotifyTracksByURI: [String: APIClient.SpotifyTrackSearchResult] = [:]

  private var pairId: UUID? {
    root.activePair?.id
  }

  private func loc(_ key: String) -> String {
    localization.string(catalogKey: key)
  }

  var body: some View {
    Group {
      if let pairId {
        dashboardScroll(pairId: pairId)
      } else {
        Text(loc("dashboard.title"))
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .gammyGlassBackground()
  }

  @ViewBuilder
  private func dashboardScroll(pairId: UUID) -> some View {
    let snap = dashboardStore.snapshot(for: pairId)
    let err = dashboardStore.error(for: pairId)
    let loading = dashboardStore.isLoading(pairId: pairId)

    ScrollView {
      VStack(alignment: .leading, spacing: GammyTheme.Spacing.lg) {
        Text(loc("dashboard.title"))
          .font(GammyTheme.Typography.section)
          .foregroundStyle(GammyTheme.onSurface)

        if loading, snap == nil {
          ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else if let err, snap == nil {
          VStack(spacing: GammyTheme.Spacing.md) {
            Text(err)
              .foregroundStyle(GammyTheme.error)
              .multilineTextAlignment(.center)
            Button(loc("dashboard.retry")) {
              Task { await retry(pairId: pairId) }
            }
            .buttonStyle(GammyPrimaryButtonStyle())
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 24)
        } else if let snap {
          pulseSection(snap)
          statsStrip(snap)
          emotionalSyncSection(snap)
          moodTrendsSection(snap)
          thisMonthSection(snap)
          soundtrackSection(snap)
        }
      }
      .padding(GammyTheme.Spacing.md)
    }
    .refreshable {
      await refresh(pairId: pairId)
    }
    .task(id: pairId) {
      guard AppConfig.shouldEnableLiveServices, let session = auth.session else { return }
      await dashboardStore.loadIfNeeded(session: session, pairId: pairId)
      await hydrateSoundtrackMetadata(pairId: pairId)
    }
    .onChange(of: dashboardStore.snapshot(for: pairId)) { _, _ in
      Task { await hydrateSoundtrackMetadata(pairId: pairId) }
    }
  }

  @MainActor
  private func refresh(pairId: UUID) async {
    guard let session = auth.session, AppConfig.shouldEnableLiveServices else { return }
    await dashboardStore.forceRefresh(session: session, pairId: pairId)
    await hydrateSoundtrackMetadata(pairId: pairId)
  }

  @MainActor
  private func retry(pairId: UUID) async {
    guard let session = auth.session, AppConfig.shouldEnableLiveServices else { return }
    await dashboardStore.forceRefresh(session: session, pairId: pairId)
    await hydrateSoundtrackMetadata(pairId: pairId)
  }

  /// DB snapshot'ı eksik track'ler için Spotify'dan canlı meta çekip cache'ler (EntryDetailView ile aynı yaklaşım).
  @MainActor
  private func hydrateSoundtrackMetadata(pairId: UUID) async {
    guard
      AppConfig.shouldEnableLiveServices,
      let session = auth.session,
      let snap = dashboardStore.snapshot(for: pairId)
    else { return }

    let urisNeedingMeta: [String] = snap.sharedSoundtrack.tracks.compactMap { track in
      let needsTitle = track.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      let needsArtist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      let needsArt = (track.artworkUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
      guard needsTitle || needsArtist || needsArt else { return nil }
      let uri = track.spotifyTrackUrl.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !uri.isEmpty, spotifyTracksByURI[uri] == nil else { return nil }
      return uri
    }

    for uri in Set(urisNeedingMeta) {
      do {
        let result = try await APIClient.getSpotifyTrack(session: session, uri: uri)
        spotifyTracksByURI[uri] = result
        spotifyTracksByURI[result.uri] = result
      } catch {
        continue
      }
    }
  }

  // MARK: - Sections

  private func pulseSection(_ snap: PairDashboardSnapshot) -> some View {
    let needsBlur = snap.pulse == nil
    let needPulseDays = max(0, DashboardInsightsThresholds.minSharedDaysForPulse - snap.sharedDays.total)
    return VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(loc("dashboard.pulse.title"))
        .font(.headline)
        .foregroundStyle(GammyTheme.onSurface)

      ZStack {
        HStack(alignment: .center, spacing: GammyTheme.Spacing.lg) {
          if let pulse = snap.pulse {
            PulseScoreRing(progress: CGFloat(pulse.score) / 100)
            VStack(alignment: .leading, spacing: 6) {
              Text("\(pulse.score)")
                .font(GammyTheme.Typography.hero)
                .foregroundStyle(GammyTheme.onSurface)
              Text(loc(pulse.phraseKey))
                .font(.subheadline)
                .foregroundStyle(GammyTheme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            }
          } else {
            PulseScoreRing(progress: 0)
              .opacity(0.35)
            VStack(alignment: .leading, spacing: 8) {
              Text(loc("dashboard.emDash"))
                .font(GammyTheme.Typography.hero)
                .foregroundStyle(GammyTheme.onSurfaceVariant)
              Text(loc("dashboard.pulse.formingRhythm"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(GammyTheme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          Spacer(minLength: 0)
        }
        .blur(radius: needsBlur ? 6 : 0)
        .opacity(needsBlur ? 0.42 : 1)

        if needsBlur {
          DashboardInsightDimmedBlur(
            message: needPulseDays > 0
              ? String(format: loc("dashboard.blur.moreSharedDaysForPulse"), needPulseDays)
              : loc("dashboard.blur.pulseForming")
          )
        }
      }
      .frame(minHeight: 108)
    }
    .padding(GammyTheme.Spacing.lg)
    .background(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.lg, style: .continuous)
        .fill(.ultraThinMaterial)
    )
    .overlay(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.lg, style: .continuous)
        .stroke(GammyTheme.outlineVariant.opacity(0.55), lineWidth: 1)
    )
    .shadow(color: Color.black.opacity(0.08), radius: 14, y: 8)
  }

  private func statsStrip(_ snap: PairDashboardSnapshot) -> some View {
    HStack(alignment: .top, spacing: 0) {
      statsColumn(
        title: loc("dashboard.streak.title"),
        value: "\(snap.currentStreak.days)",
        subtitle: loc("dashboard.streak.subtitle")
      )
      statsColumnDivider
      statsColumn(
        title: loc("dashboard.sharedDays.title"),
        value: "\(snap.sharedDays.total)",
        subtitle: loc("dashboard.sharedDays.totalSubtitle")
      )
      statsColumnDivider
      statsColumn(
        title: loc("dashboard.sharedDays.bothTitle"),
        value: "\(snap.sharedDays.bothWrote)",
        subtitle: String(
          format: loc("dashboard.sharedDays.bothSubtitle"),
          snap.sharedDays.bothWrote,
          snap.sharedDays.total
        )
      )
    }
    .padding(.vertical, GammyTheme.Spacing.md)
    .padding(.horizontal, GammyTheme.Spacing.sm)
    .background(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
        .fill(.ultraThinMaterial)
    )
    .overlay(
      RoundedRectangle(cornerRadius: GammyTheme.Radius.md, style: .continuous)
        .stroke(GammyTheme.outlineVariant.opacity(0.55), lineWidth: 1)
    )
    .shadow(color: Color.black.opacity(0.08), radius: 14, y: 8)
  }

  private var statsColumnDivider: some View {
    Rectangle()
      .fill(GammyTheme.outlineVariant.opacity(0.55))
      .frame(width: 1)
      .padding(.vertical, 6)
  }

  private func statsColumn(title: String, value: String, subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(.caption.weight(.semibold))
        .foregroundStyle(GammyTheme.onSurfaceVariant)
        .lineLimit(1)
        .minimumScaleFactor(0.78)
      Text(value)
        .font(.title2.weight(.bold))
        .foregroundStyle(GammyTheme.onSurface)
      if !subtitle.isEmpty {
        Text(subtitle)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.78)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, GammyTheme.Spacing.xs)
  }

  private func emotionalSyncSection(_ snap: PairDashboardSnapshot) -> some View {
    let last30 = snap.emotionalSync.last30Days
    let needsBlur = last30.percentage == nil
    let needBothDays = max(0, DashboardInsightsThresholds.minBothWroteDaysForSync - last30.daysCounted)

    return VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
      Text(loc("dashboard.sync.title"))
        .font(.headline)
        .foregroundStyle(GammyTheme.onSurface)

      ZStack {
        VStack(alignment: .leading, spacing: GammyTheme.Spacing.xs) {
          if let pct = last30.percentage {
            Text(String(format: loc("dashboard.sync.percent"), pct))
              .font(.title.weight(.bold))
              .foregroundStyle(GammyTheme.onSurface)
            Text(loc("dashboard.sync.lastMonth"))
              .font(.footnote)
              .foregroundStyle(GammyTheme.onSurfaceVariant)
              .lineLimit(1)
              .minimumScaleFactor(0.85)
          } else {
            Spacer()
              .frame(height: 52)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .blur(radius: needsBlur ? 6 : 0)
        .opacity(needsBlur ? 0.35 : 1)

        if needsBlur {
          DashboardInsightDimmedBlur(
            message: needBothDays > 0
              ? String(format: loc("dashboard.blur.moreBothWroteDaysForSync"), needBothDays)
              : loc("dashboard.blur.syncNeedsData")
          )
          .frame(minHeight: 76)
        }
      }

      HStack(spacing: GammyTheme.Spacing.sm) {
        if let all = snap.emotionalSync.allTime.percentage {
          Text(String(format: loc("dashboard.sync.percent"), all))
            .font(.caption.weight(.semibold))
            .foregroundStyle(GammyTheme.onSurface)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
              Capsule(style: .continuous)
                .fill(GammyTheme.surfaceContainerHigh.opacity(0.9))
            )
          Text(loc("dashboard.sync.allTime"))
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
      }
      .padding(.top, 4)
    }
    .gammyCard()
  }

  private func moodTrendsSection(_ snap: PairDashboardSnapshot) -> some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      Text(loc("dashboard.trends.title"))
        .font(.headline)
        .foregroundStyle(GammyTheme.onSurface)

      axisTrendBlock(
        titleKey: "dashboard.trends.axis.stressedRelaxed",
        trend: snap.moodTrends.stressedRelaxed,
        summaryFamily: "relaxed",
        stroke: GammyTheme.primary
      )
      axisTrendBlock(
        titleKey: "dashboard.trends.axis.sadHappy",
        trend: snap.moodTrends.sadHappy,
        summaryFamily: "happy",
        stroke: GammyTheme.secondary
      )
      axisTrendBlock(
        titleKey: "dashboard.trends.axis.tiredEnergetic",
        trend: snap.moodTrends.tiredEnergetic,
        summaryFamily: "energetic",
        stroke: GammyTheme.accent
      )
    }
    .gammyCard()
  }

  private func axisTrendBlock(titleKey: String, trend: DashboardAxisTrend, summaryFamily: String, stroke: Color) -> some View {
    let weeksWithValues = trend.weeklySeries.filter { $0.value != nil }.count
    let needsBlur =
      trend.direction == nil || weeksWithValues < DashboardInsightsThresholds.minWeeksWithTrendValues

    return VStack(alignment: .leading, spacing: 8) {
      Text(loc(titleKey))
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(GammyTheme.onSurfaceSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.82)

      ZStack {
        if needsBlur {
          MoodTrendMiniChart(
            points: trend.weeklySeries,
            stroke: stroke,
            showsEmptyCaption: false
          )
          .frame(height: 76)
          .blur(radius: 5)
          .opacity(0.4)
        } else {
          VStack(alignment: .leading, spacing: 8) {
            MoodTrendMiniChart(
              points: trend.weeklySeries,
              stroke: stroke,
              showsEmptyCaption: true
            )
            Text(trendSummaryText(family: summaryFamily, direction: trend.direction))
              .font(.footnote)
              .foregroundStyle(GammyTheme.onSurfaceVariant)
              .lineLimit(1)
              .truncationMode(.tail)
              .minimumScaleFactor(0.82)
          }
        }

        if needsBlur {
          DashboardInsightDimmedBlur(message: loc("dashboard.blur.trendsNeedMoreData"))
        }
      }
      .frame(height: needsBlur ? 88 : 104)
      .clipShape(RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous))
    }
    .padding(.vertical, 4)
  }

  private func trendSummaryText(family: String, direction: String?) -> String {
    guard let direction else {
      return loc("dashboard.trends.summary.noCompare")
    }
    let key = "dashboard.trends.summary.\(family).\(direction)"
    return loc(key)
  }

  private func thisMonthSection(_ snap: PairDashboardSnapshot) -> some View {
    VStack(alignment: .leading, spacing: GammyTheme.Spacing.sm) {
      Text(loc("dashboard.thisMonth.title"))
        .font(.headline)
        .foregroundStyle(GammyTheme.onSurface)
      Text(String(format: loc("dashboard.windowFootnote"), snap.thisMonth.windowStart, snap.thisMonth.windowEnd))
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)

      HStack(alignment: .firstTextBaseline, spacing: 0) {
        thisMonthMetric(label: loc("dashboard.thisMonth.entries"), value: snap.thisMonth.entriesCount)
        thisMonthDivider
        thisMonthMetric(label: loc("dashboard.thisMonth.photos"), value: snap.thisMonth.photosCount)
        thisMonthDivider
        thisMonthMetric(label: loc("dashboard.thisMonth.songs"), value: snap.thisMonth.songsCount)
      }
      .padding(.vertical, GammyTheme.Spacing.xs)
      .background(
        RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
          .fill(GammyTheme.surfaceContainerHigh.opacity(0.42))
      )
    }
    .gammyCard()
  }

  private var thisMonthDivider: some View {
    Rectangle()
      .fill(GammyTheme.outlineVariant.opacity(0.5))
      .frame(width: 1)
      .padding(.vertical, 6)
  }

  private func thisMonthMetric(label: String, value: Int) -> some View {
    VStack(spacing: 4) {
      Text("\(value)")
        .font(.title3.weight(.bold))
        .foregroundStyle(GammyTheme.onSurface)
      Text(label)
        .font(.caption.weight(.medium))
        .foregroundStyle(GammyTheme.onSurfaceVariant)
        .multilineTextAlignment(.center)
        .lineLimit(1)
        .minimumScaleFactor(0.78)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, GammyTheme.Spacing.sm)
  }

  private func soundtrackSection(_ snap: PairDashboardSnapshot) -> some View {
    let rawName = snap.sharedSoundtrack.playlist.playlistName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let title = soundtrackPlaylistDisplayTitle(raw: rawName)

    return VStack(alignment: .leading, spacing: GammyTheme.Spacing.md) {
      HStack(alignment: .firstTextBaseline) {
        Text(loc("dashboard.soundtrack.title"))
          .font(.headline)
          .foregroundStyle(GammyTheme.onSurface)
          .lineLimit(1)
        Spacer(minLength: 8)
        Text(title)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(GammyTheme.onSurfaceVariant)
          .lineLimit(1)
          .minimumScaleFactor(0.82)
      }

      if snap.sharedSoundtrack.tracks.isEmpty {
        Text(loc("dashboard.notEnoughData"))
          .font(.footnote)
          .foregroundStyle(.secondary)
      } else {
        VStack(spacing: 0) {
          let tracks = snap.sharedSoundtrack.tracks
          let playlistId = snap.sharedSoundtrack.playlist.spotifyPlaylistId
          ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
            soundtrackRow(track, playlistId: playlistId)
            if idx < tracks.count - 1 {
              Divider().opacity(0.35)
            }
          }
        }
      }

      if let urlString = snap.sharedSoundtrack.playlist.playlistOpenUrl,
         let url = URL(string: urlString)
      {
        Button {
          GammyFeedback.stepChanged()
          openURL(url)
        } label: {
          Text(loc("dashboard.soundtrack.openPlaylist"))
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(GammySecondaryButtonStyle())
      }
    }
    .gammyCard()
  }

  private func soundtrackPlaylistDisplayTitle(raw: String) -> String {
    guard !raw.isEmpty else { return loc("dashboard.soundtrack.fallbackTitle") }
    return stripDeerDiaryPlaylistPrefix(raw)
  }

  /// Playlist başlığında yalnızca gösterim için ürün önekini kaldırır (`Deer Diary - `).
  private func stripDeerDiaryPlaylistPrefix(_ name: String) -> String {
    let prefix = "Deer Diary - "
    guard name.lowercased().hasPrefix(prefix.lowercased()) else { return name }
    let rest = String(name.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    return rest.isEmpty ? name : rest
  }

  private func soundtrackRow(_ track: DashboardSoundtrackTrack, playlistId: String?) -> some View {
    let liveMeta = spotifyTracksByURI[track.spotifyTrackUrl.trimmingCharacters(in: .whitespacesAndNewlines)]
    let dbTitle = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
    let dbArtist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
    let dbArtwork = track.artworkUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

    let resolvedTitle: String = {
      if !dbTitle.isEmpty { return dbTitle }
      if let live = liveMeta?.name, !live.isEmpty { return live }
      return loc("dashboard.soundtrack.unknownTitle")
    }()
    let resolvedArtist: String = {
      if !dbArtist.isEmpty { return dbArtist }
      if let live = liveMeta?.artistsDisplayLine, !live.isEmpty { return live }
      return loc("dashboard.soundtrack.unknownArtist")
    }()
    let resolvedArtworkURL: String? = {
      if !dbArtwork.isEmpty { return dbArtwork }
      if let live = liveMeta?.preferredArtworkURL?.absoluteString, !live.isEmpty { return live }
      return nil
    }()

    return Button {
      guard
        let u = SpotifyOpenLink.openTrackURLPreferringPlaylistContext(
          trackValue: track.spotifyTrackUrl,
          playlistId: playlistId
        )
      else { return }
      GammyFeedback.stepChanged()
      openURL(u)
    } label: {
      HStack(alignment: .center, spacing: GammyTheme.Spacing.sm) {
        artworkView(urlString: resolvedArtworkURL)
        VStack(alignment: .leading, spacing: 2) {
          Text(resolvedTitle)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(GammyTheme.onSurface)
            .lineLimit(1)
            .truncationMode(.tail)
          Text(resolvedArtist)
            .font(.caption)
            .foregroundStyle(GammyTheme.onSurfaceVariant)
            .lineLimit(1)
            .truncationMode(.tail)
          Text(track.entryDate)
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
        Spacer(minLength: 4)
        Image(systemName: "chevron.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(.tertiary)
      }
      .padding(.vertical, 10)
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder
  private func artworkView(urlString: String?) -> some View {
    let size: CGFloat = 56
    if let s = urlString?.trimmingCharacters(in: .whitespacesAndNewlines), let u = URL(string: s) {
      AsyncImage(url: u) { phase in
        switch phase {
        case .empty:
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(GammyTheme.surfaceContainerHigh)
            .overlay { ProgressView().scaleEffect(0.7) }
        case let .success(img):
          img
            .resizable()
            .scaledToFill()
        default:
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(GammyTheme.surfaceContainerHigh)
        }
      }
      .frame(width: size, height: size)
      .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    } else {
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(GammyTheme.surfaceContainerHigh)
        .frame(width: size, height: size)
        .overlay {
          Image(systemName: "music.note")
            .foregroundStyle(GammyTheme.onSurfaceVariant)
        }
    }
  }
}

// MARK: - Charts & ring

/// Yetersiz veri alanları: materyal + hafif karartma; iOS 15+ `.ultraThinMaterial`.
private struct DashboardInsightDimmedBlur: View {
  let message: String

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
        .fill(.ultraThinMaterial)
      RoundedRectangle(cornerRadius: GammyTheme.Radius.sm, style: .continuous)
        .fill(Color.black.opacity(0.1))
      Text(message)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(GammyTheme.onSurface)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.86)
        .padding(.horizontal, 14)
    }
    .allowsHitTesting(false)
  }
}

private struct MoodTrendMiniChart: View {
  let points: [DashboardWeeklyTrendPoint]
  let stroke: Color
  /// Üst katmanda blur mesajı varken küçük gri açıklama gösterme.
  var showsEmptyCaption: Bool = true

  @EnvironmentObject private var localization: AppLocalization

  private var marks: [(Date, Double)] {
    let formatter = Self.isoYmd
    return points.compactMap { p in
      guard let v = p.value, let d = formatter.date(from: p.weekStart) else { return nil }
      return (d, v)
    }
  }

  var body: some View {
    Group {
      if marks.isEmpty {
        if showsEmptyCaption {
          Text(localization.string(catalogKey: "dashboard.notEnoughData"))
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
        } else {
          Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 76)
        }
      } else {
        Chart {
          ForEach(Array(marks.enumerated()), id: \.offset) { _, item in
            let (date, value) = item
            AreaMark(
              x: .value("Week", date),
              y: .value("Avg", value)
            )
            .foregroundStyle(stroke.opacity(0.12))
            .interpolationMethod(.catmullRom)

            LineMark(
              x: .value("Week", date),
              y: .value("Avg", value)
            )
            .foregroundStyle(stroke)
            .lineStyle(.init(lineWidth: 2.2))
            .interpolationMethod(.catmullRom)
          }
        }
        .chartXAxis(.hidden)
        .chartYScale(domain: 0 ... 10)
        .chartYAxis(.hidden)
        .frame(height: 76)
      }
    }
  }

  private static let isoYmd: DateFormatter = {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyyy-MM-dd"
    return f
  }()
}

private struct PulseScoreRing: View {
  let progress: CGFloat

  var body: some View {
    ZStack {
      Circle()
        .stroke(GammyTheme.outlineVariant.opacity(0.4), lineWidth: 14)
      Circle()
        .trim(from: 0, to: min(1, max(0, progress)))
        .stroke(
          AngularGradient(
            colors: [GammyTheme.primary, GammyTheme.secondary, GammyTheme.accent, GammyTheme.primary],
            center: .center
          ),
          style: StrokeStyle(lineWidth: 14, lineCap: .round)
        )
        .rotationEffect(.degrees(-90))
        .animation(.easeOut(duration: 0.55), value: progress)
    }
    .frame(width: 118, height: 118)
  }
}

#Preview {
  DashboardHomeView()
    .environmentObject(AuthViewModel())
    .environmentObject(RootFlowViewModel())
    .environmentObject(PairDashboardStore())
    .environmentObject(AppLocalization())
}
