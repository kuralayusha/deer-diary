import SwiftUI
import Supabase

/// Pair kurulumu bittikten sonra: kart zaman çizelgesi.
struct PairDiaryHomeView: View {
  let session: Session?
  let pairId: UUID

  @EnvironmentObject private var timelineStore: PairDiaryTimelineStore
  @EnvironmentObject private var localization: AppLocalization

  /// Sadece SwiftUI Preview; canlıda `timelineStore` kullanılır.
  @State private var previewTimeline: DiaryTimelineResponse?

  @State private var visibleSegmentLimit = PairDiaryHomeView.segmentPageSize

  /// Gönderim ikonlarında `drawOn` animasyonunu veri yenilenince yeniden oynatmak için.
  @State private var submissionGlyphEpoch = 0

  private static let segmentPageSize = 24

  init(session: Session, pairId: UUID) {
    self.session = session
    self.pairId = pairId
    _previewTimeline = State(initialValue: nil)
  }

  init(previewTimeline: DiaryTimelineResponse, pairId: UUID = UUID()) {
    self.session = nil
    self.pairId = pairId
    _previewTimeline = State(initialValue: previewTimeline)
  }

  private var effectiveTimeline: DiaryTimelineResponse? {
    if session == nil { return previewTimeline }
    return timelineStore.timeline(for: pairId)
  }

  private var effectiveError: String? {
    if session == nil { return nil }
    return timelineStore.error(for: pairId)
  }

  private var showBlockingLoader: Bool {
    guard session != nil, AppConfig.shouldEnableLiveServices else { return false }
    return effectiveTimeline == nil && timelineStore.isLoading(pairId: pairId)
  }

  var body: some View {
    ScrollView {
      LazyVStack(spacing: GammyTheme.Spacing.md) {
        if showBlockingLoader {
          ProgressView()
            .padding(.vertical, 32)
            .frame(maxWidth: .infinity)
        } else if let err = effectiveError, effectiveTimeline == nil {
          Text(err)
            .foregroundStyle(GammyTheme.error)
          Button(localization.string("Retry")) {
            Task { await retryLoad() }
          }
          .buttonStyle(GammyPrimaryButtonStyle())
        } else if let timeline = effectiveTimeline {
          let segments = Array(timeline.segments.prefix(visibleSegmentLimit))
          ForEach(segments, id: \.segmentId) { seg in
            timelineCard(seg: seg)
          }
          if visibleSegmentLimit < timeline.segments.count {
            timelineLoadMoreTrigger(total: timeline.segments.count)
          }
        } else {
          Text(localization.string("No timeline data"))
            .foregroundStyle(.secondary)
        }
      }
      .padding(GammyTheme.Spacing.md)
    }
    .gammyGlassBackground()
    .refreshable {
      await refreshFromServer()
    }
    .task(id: pairId) {
      guard AppConfig.shouldEnableLiveServices, let session else { return }
      await timelineStore.loadIfNeeded(session: session, pairId: pairId)
      submissionGlyphEpoch &+= 1
    }
    .onChange(of: pairId) { _, _ in
      visibleSegmentLimit = Self.segmentPageSize
      submissionGlyphEpoch &+= 1
    }
    .onReceive(NotificationCenter.default.publisher(for: .gammyTimelineNeedsRefresh)) { _ in
      guard AppConfig.shouldEnableLiveServices else { return }
      Task { await refreshFromServer() }
    }
  }

  @ViewBuilder
  private func timelineLoadMoreTrigger(total: Int) -> some View {
    Color.clear
      .frame(height: 1)
      .onAppear {
        visibleSegmentLimit = min(visibleSegmentLimit + Self.segmentPageSize, total)
      }
  }

  @MainActor
  private func refreshFromServer() async {
    guard let session, AppConfig.shouldEnableLiveServices else { return }
    await timelineStore.forceRefresh(session: session, pairId: pairId)
    submissionGlyphEpoch &+= 1
  }

  @MainActor
  private func retryLoad() async {
    guard let session, AppConfig.shouldEnableLiveServices else { return }
    await timelineStore.forceRefresh(session: session, pairId: pairId)
    submissionGlyphEpoch &+= 1
  }

  @ViewBuilder
  private func timelineCard(seg: TimelineSegmentDTO) -> some View {
    switch seg.kind {
    case "day":
      dayCard(seg: seg)
    case "gap":
      gapCard(seg: seg)
    case "gap_collapsed":
      gapCollapsedCard(seg: seg)
    default:
      EmptyView()
    }
  }

  private func dayCard(seg: TimelineSegmentDTO) -> some View {
    let rawDate = seg.date ?? ""
    let dateLabel = rawDate.isEmpty ? "—" : Self.displayDate(rawDate, locale: localization.locale)
    let canOpen = seg.canOpen ?? false
    let sideA = seg.sideASubmitted ?? false
    let sideB = seg.sideBSubmitted ?? false
    /// API `side_a` / `side_b` çiftin User A ve B’sidir; kart metinleri izleyiciye göre olmalı.
    let viewerIsA = effectiveTimeline.map { $0.viewerUserId == $0.userAId } ?? true
    let viewerWrote = viewerIsA ? sideA : sideB
    let partnerWrote = viewerIsA ? sideB : sideA
    let viewerTimeZone = resolvedViewerTimeZone()
    let dayCanAcceptNewEntry = Self.isWritableDate(rawDate, in: viewerTimeZone)
    let visual = dayCardVisual(
      seg: seg,
      rawDate: rawDate,
      viewerTimeZone: viewerTimeZone,
      canOpen: canOpen,
      viewerWrote: viewerWrote,
      partnerWrote: partnerWrote
    )

    return VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: visual.leadingIcon)
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(visual.iconColor)
          .frame(width: 36, height: 36)
          .background(
            Circle()
              .fill(visual.iconBackground.opacity(0.2))
          )

        VStack(alignment: .leading, spacing: 4) {
          Text(dateLabel)
            .font(.headline)
            .foregroundStyle(GammyTheme.onSurface)
          Text(visual.title)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(GammyTheme.onSurfaceVariant)
          Text(visual.subtitle)
            .font(.caption)
            .foregroundStyle(.secondary)
        }

        Spacer(minLength: 4)

        HStack(spacing: 6) {
          submissionIndicator(
            submitted: sideA,
            dayCanAcceptNewEntry: dayCanAcceptNewEntry,
            isSideA: true,
            rawDate: rawDate,
            viewerTimeZone: viewerTimeZone
          )
          submissionIndicator(
            submitted: sideB,
            dayCanAcceptNewEntry: dayCanAcceptNewEntry,
            isSideA: false,
            rawDate: rawDate,
            viewerTimeZone: viewerTimeZone
          )
        }
      }

      if visual.showYesterdayWarning {
        if let warningCTA = visual.warningCTA {
          Button {
            GammyFeedback.stepChanged()
            sendPartnerNudge(for: seg)
          } label: {
            Label {
              Text(warningCTA)
                .font(.caption.weight(.semibold))
            } icon: {
              Image(systemName: "bell.badge")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(visual.warningColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(visual.warningBackground)
            )
          }
          .buttonStyle(.plain)
        } else {
          Label {
            Text(localization.string("Final chance to complete yesterday."))
              .font(.caption.weight(.semibold))
          } icon: {
            Image(systemName: "clock.badge.exclamationmark")
          }
          .foregroundStyle(visual.warningColor)
          .padding(.horizontal, 10)
          .padding(.vertical, 6)
          .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
              .fill(visual.warningBackground)
          )
        }
      }

      actionRow(
        cta: visual.cta,
        actionEnabled: visual.isEnabled,
        dateLabel: rawDate,
        opensCreationFlow: visual.opensCreationFlow,
        viewerIanaTimezoneId: effectiveTimeline?.viewerIanaTimezone
      )
      .opacity(visual.isEnabled ? 1 : 0.7)
    }
    .padding(14)
    .background(
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .fill(visual.background)
        .overlay(
          RoundedRectangle(cornerRadius: 20, style: .continuous)
            .stroke(visual.border, lineWidth: 1)
        )
    )
    .shadow(color: visual.shadow.opacity(0.18), radius: 16, x: 0, y: 8)
    .opacity(visual.isEnabled ? 1 : 0.86)
  }

  @ViewBuilder
  private func actionRow(
    cta: String,
    actionEnabled: Bool,
    dateLabel: String,
    opensCreationFlow: Bool,
    viewerIanaTimezoneId: String?
  ) -> some View {
    if actionEnabled, let session {
      if opensCreationFlow {
        Button {
          GammyFeedback.stepChanged()
          var info: [String: Any] = [GammyNotificationUserInfoKey.entryDate: dateLabel]
          if let tz = viewerIanaTimezoneId?.trimmingCharacters(in: .whitespacesAndNewlines), !tz.isEmpty {
            info[GammyNotificationUserInfoKey.viewerIanaTimezone] = tz
          }
          NotificationCenter.default.post(
            name: .gammyOpenDiaryCreation,
            object: nil,
            userInfo: info
          )
        } label: {
          HStack(spacing: 8) {
            Text(cta)
              .font(.subheadline.weight(.semibold))
            Spacer()
            Image(systemName: "chevron.right")
              .font(.caption.weight(.bold))
              .foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity)
          .padding(.horizontal, 12)
          .padding(.vertical, 10)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(.white.opacity(0.35))
          )
        }
        .buttonStyle(.plain)
      } else {
        NavigationLink {
          EntryDetailView(session: session, pairId: pairId, date: dateLabel)
        } label: {
          HStack(spacing: 8) {
            Text(cta)
              .font(.subheadline.weight(.semibold))
            Spacer()
            Image(systemName: "chevron.right")
              .font(.caption.weight(.bold))
              .foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity)
          .padding(.horizontal, 12)
          .padding(.vertical, 10)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(.white.opacity(0.35))
          )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { GammyFeedback.stepChanged() })
      }
    } else {
      HStack(spacing: 8) {
        Text(cta)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.secondary)
        Spacer()
        Image(systemName: "chevron.right")
          .font(.caption.weight(.bold))
          .foregroundStyle(.tertiary)
      }
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(.white.opacity(0.18))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .stroke(Color.white.opacity(0.3), lineWidth: 1)
      )
      .allowsHitTesting(false)
      .accessibilityHint(localization.string("This action is currently unavailable."))
    }
  }

  private func dayCardVisual(
    seg: TimelineSegmentDTO,
    rawDate: String,
    viewerTimeZone: TimeZone,
    canOpen: Bool,
    viewerWrote: Bool,
    partnerWrote: Bool
  ) -> DayCardVisual {
    let isToday = Self.isToday(rawDate, in: viewerTimeZone)
    let isYesterday = Self.isYesterday(rawDate, in: viewerTimeZone)
    if viewerWrote && partnerWrote {
      return DayCardVisual(
        title: isToday ? localization.string("Today") : (isYesterday ? localization.string("Yesterday") : localization.string("Completed")),
        subtitle: isYesterday
          ? localization.string("You showed up for each other, that's everything.")
          : localization.string("Ready! You can open this diary together."),
        cta: localization.string("Open diary"),
        opensCreationFlow: false,
        leadingIcon: "checkmark.seal.fill",
        iconColor: Color(red: 0.21, green: 0.62, blue: 0.39),
        iconBackground: Color(red: 0.74, green: 0.9, blue: 0.79),
        background: Color.white.opacity(0.5),
        border: Color.white.opacity(0.62),
        shadow: Color(red: 0.21, green: 0.62, blue: 0.39),
        showYesterdayWarning: false,
        warningColor: .clear,
        warningBackground: .clear,
        warningCTA: nil,
        isEnabled: true
      )
    }

    if isToday {
      if !viewerWrote && !partnerWrote {
        return DayCardVisual(
          title: localization.string("Today"),
          subtitle: localization.string("No one has written yet. Take the first step ✨"),
          cta: localization.string("Write your daily diary"),
          opensCreationFlow: true,
          leadingIcon: "square.and.pencil",
          iconColor: GammyTheme.primary,
          iconBackground: GammyTheme.primary.opacity(0.35),
          background: Color.white.opacity(0.5),
          border: GammyTheme.primary.opacity(0.32),
          shadow: GammyTheme.primary,
          showYesterdayWarning: false,
          warningColor: .clear,
          warningBackground: .clear,
          warningCTA: nil,
          isEnabled: true
        )
      }

      if viewerWrote && !partnerWrote {
        return DayCardVisual(
          title: localization.string("Today"),
          subtitle: localization.string("You wrote. Now waiting for your partner 💭"),
          cta: localization.string("View your daily diary"),
          opensCreationFlow: false,
          leadingIcon: "checkmark.circle.fill",
          iconColor: Color(red: 0.22, green: 0.6, blue: 0.4),
          iconBackground: Color(red: 0.78, green: 0.92, blue: 0.83),
          background: Color.white.opacity(0.44),
          border: Color.white.opacity(0.62),
          shadow: Color.black,
          showYesterdayWarning: false,
          warningColor: .clear,
          warningBackground: .clear,
          warningCTA: nil,
          isEnabled: canOpen
        )
      }

      return DayCardVisual(
        title: localization.string("Today"),
        subtitle: localization.string("Your partner wrote today. Add yours to unlock together ✨"),
        cta: localization.string("Add your daily diary"),
        opensCreationFlow: true,
        leadingIcon: "sparkles",
        iconColor: Color(red: 0.49, green: 0.35, blue: 0.78),
        iconBackground: Color(red: 0.9, green: 0.84, blue: 0.98),
        background: Color.white.opacity(0.48),
        border: Color(red: 0.7, green: 0.6, blue: 0.92).opacity(0.55),
        shadow: Color(red: 0.54, green: 0.42, blue: 0.82),
        showYesterdayWarning: false,
        warningColor: .clear,
        warningBackground: .clear,
        warningCTA: nil,
        isEnabled: true
      )
    }

    if isYesterday {
      let urgentIconColor = Color(red: 0.9, green: 0.34, blue: 0.2)
      let urgentIconBackground = Color(red: 1.0, green: 0.84, blue: 0.74)
      let urgentCardBackground = Color(red: 1.0, green: 0.96, blue: 0.92)
      let urgentCardBorder = Color(red: 0.97, green: 0.68, blue: 0.55)
      let urgentCardShadow = Color(red: 0.9, green: 0.42, blue: 0.24)
      let urgentWarningColor = Color(red: 0.88, green: 0.3, blue: 0.17)
      let urgentWarningBackground = Color(red: 1.0, green: 0.89, blue: 0.82)

      if !viewerWrote && !partnerWrote {
        return DayCardVisual(
          title: localization.string("Yesterday"),
          subtitle: localization.string("No one wrote yet. Today is your last chance ⏳"),
          cta: localization.string("Write your daily diary"),
          opensCreationFlow: true,
          leadingIcon: "exclamationmark.triangle.fill",
          iconColor: urgentIconColor,
          iconBackground: urgentIconBackground,
          background: urgentCardBackground,
          border: urgentCardBorder,
          shadow: urgentCardShadow,
          showYesterdayWarning: true,
          warningColor: urgentWarningColor,
          warningBackground: urgentWarningBackground,
          warningCTA: nil,
          isEnabled: true
        )
      }

      if viewerWrote && !partnerWrote {
        return DayCardVisual(
          title: localization.string("Yesterday"),
          subtitle: localization.string("You wrote. Final day for your partner to complete ⏳"),
          cta: localization.string("View your daily diary"),
          opensCreationFlow: false,
          leadingIcon: "clock.arrow.trianglehead.counterclockwise.rotate.90",
          iconColor: urgentIconColor,
          iconBackground: urgentIconBackground,
          background: urgentCardBackground,
          border: urgentCardBorder,
          shadow: urgentCardShadow,
          showYesterdayWarning: true,
          warningColor: urgentWarningColor,
          warningBackground: urgentWarningBackground,
          warningCTA: localization.string("Remind your partner"),
          isEnabled: canOpen
        )
      }

      return DayCardVisual(
        title: localization.string("Yesterday"),
        subtitle: localization.string("Your partner wrote yesterday. Last day: add yours now ✨"),
        cta: localization.string("Add your daily diary"),
        opensCreationFlow: true,
        leadingIcon: "exclamationmark.bubble.fill",
        iconColor: urgentIconColor,
        iconBackground: urgentIconBackground,
        background: urgentCardBackground,
        border: urgentCardBorder,
        shadow: urgentCardShadow,
        showYesterdayWarning: true,
        warningColor: urgentWarningColor,
        warningBackground: urgentWarningBackground,
        warningCTA: nil,
        isEnabled: true
      )
    }

    if !viewerWrote && !partnerWrote {
      return DayCardVisual(
        title: localization.string("Locked"),
        subtitle: localization.string("This day stayed empty. Some days are just for living."),
        cta: localization.string("Locked"),
        opensCreationFlow: false,
        leadingIcon: "lock.fill",
        iconColor: Color(red: 0.52, green: 0.54, blue: 0.61),
        iconBackground: Color(red: 0.86, green: 0.88, blue: 0.93),
        background: Color.white.opacity(0.3),
        border: Color.white.opacity(0.45),
        shadow: Color.black,
        showYesterdayWarning: false,
        warningColor: .clear,
        warningBackground: .clear,
        warningCTA: nil,
        isEnabled: false
      )
    }

    if viewerWrote && !partnerWrote {
      return DayCardVisual(
        title: localization.string("Incomplete"),
        subtitle: localization.string("You wrote but your partner did not. This day stayed incomplete."),
        cta: localization.string("View your daily diary"),
        opensCreationFlow: false,
        leadingIcon: "lock.open.fill",
        iconColor: Color(red: 0.26, green: 0.55, blue: 0.87),
        iconBackground: Color(red: 0.78, green: 0.87, blue: 0.98),
        background: Color.white.opacity(0.32),
        border: Color.white.opacity(0.45),
        shadow: Color(red: 0.24, green: 0.5, blue: 0.83),
        showYesterdayWarning: false,
        warningColor: .clear,
        warningBackground: .clear,
        warningCTA: nil,
        isEnabled: canOpen
      )
    }

    return DayCardVisual(
      title: localization.string("Locked"),
      subtitle: localization.string("Your partner wrote but you did not. Your daily diary is locked now."),
      cta: localization.string("Locked"),
      opensCreationFlow: false,
      leadingIcon: "lock.fill",
      iconColor: Color(red: 0.52, green: 0.54, blue: 0.61),
      iconBackground: Color(red: 0.86, green: 0.88, blue: 0.93),
      background: Color.white.opacity(0.3),
      border: Color.white.opacity(0.45),
      shadow: Color.black,
      showYesterdayWarning: false,
      warningColor: .clear,
      warningBackground: .clear,
      warningCTA: nil,
      isEnabled: false
    )
  }

  private struct DayCardVisual {
    let title: String
    let subtitle: String
    let cta: String
    /// `Write your…` / `Add your…` → `DiaryCreationFlowView`; diğerleri günlük detay.
    let opensCreationFlow: Bool
    let leadingIcon: String
    let iconColor: Color
    let iconBackground: Color
    let background: Color
    let border: Color
    let shadow: Color
    let showYesterdayWarning: Bool
    let warningColor: Color
    let warningBackground: Color
    let warningCTA: String?
    let isEnabled: Bool
  }

  private func sendPartnerNudge(for seg: TimelineSegmentDTO) {
    // TODO: connect this CTA to backend push notification endpoint.
    print("Nudge requested for date: \(seg.date ?? "-")")
  }

  private func resolvedViewerTimeZone() -> TimeZone {
    guard
      let id = effectiveTimeline?.viewerIanaTimezone,
      !id.isEmpty,
      let tz = TimeZone(identifier: id)
    else {
      return .autoupdatingCurrent
    }
    return tz
  }

  private static func isToday(_ dateText: String, in timeZone: TimeZone) -> Bool {
    guard !dateText.isEmpty else { return false }
    return dateText == isoDateString(for: Date(), in: timeZone)
  }

  private static func isYesterday(_ dateText: String, in timeZone: TimeZone) -> Bool {
    guard !dateText.isEmpty else { return false }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let yesterday = calendar.date(byAdding: .day, value: -1, to: Date()) ?? Date()
    return dateText == isoDateString(for: yesterday, in: timeZone)
  }

  private static func isWritableDate(_ dateText: String, in timeZone: TimeZone) -> Bool {
    isToday(dateText, in: timeZone) || isYesterday(dateText, in: timeZone)
  }

  private static func isoDateString(for date: Date, in timeZone: TimeZone) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }

  private static func dateFromISO(_ value: String) -> Date? {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: value)
  }

  private static func displayDate(_ isoDate: String, locale: Locale) -> String {
    guard let date = Self.dateFromISO(isoDate) else { return isoDate }
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = locale
    formatter.dateFormat = "dd MMMM yyyy"
    return formatter.string(from: date)
  }

  private func gapCollapsedCard(seg: TimelineSegmentDTO) -> some View {
    let from = Self.displayDate(seg.fromDate ?? "", locale: localization.locale)
    let to = Self.displayDate(seg.toDate ?? "", locale: localization.locale)
    let muted = Color(red: 0.55, green: 0.57, blue: 0.6)
    return VStack(spacing: 6) {
      Text("\(to)")
        .font(.caption.weight(.medium))
        .foregroundStyle(muted.opacity(0.92))
        .multilineTextAlignment(.center)
      Text(localization.string("These Days You Were Not Here"))
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(muted)
        .multilineTextAlignment(.center)
      Text("\(from)")
        .font(.caption.weight(.medium))
        .foregroundStyle(muted.opacity(0.92))
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 10)
  }

  private func gapCard(seg: TimelineSegmentDTO) -> some View {
    let from = Self.displayDate(seg.fromDate ?? "", locale: localization.locale)
    let to = Self.displayDate(seg.toDate ?? "", locale: localization.locale)
    let days = seg.gapDays ?? 0
    return VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: "moon.zzz.fill")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(Color(red: 0.49, green: 0.51, blue: 0.57))
          .frame(width: 36, height: 36)
          .background(
            Circle()
              .fill(Color(red: 0.84, green: 0.86, blue: 0.91).opacity(0.35))
          )

        VStack(alignment: .leading, spacing: 4) {
          Text(localization.string("No diaries"))
            .font(.headline)
            .foregroundStyle(GammyTheme.onSurface)
          Text(localization.string("This day stayed empty. Some days are just for living."))
            .font(.caption)
            .foregroundStyle(GammyTheme.onSurfaceVariant)
          Text("\(from) – \(to) · \(days)d")
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
        }

        Spacer(minLength: 4)

        Image(systemName: "lock.fill")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.tertiary)
      }
    }
    .padding(14)
    .background(
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .fill(Color.white.opacity(0.34))
        .overlay(
          RoundedRectangle(cornerRadius: 20, style: .continuous)
            .stroke(Color.white.opacity(0.5), lineWidth: 1)
        )
    )
    .shadow(color: Color.black.opacity(0.12), radius: 14, x: 0, y: 7)
    .opacity(0.9)
  }

  private enum SubmissionIndicatorKind {
    case done
    /// Gün hâlâ yazılabilir; bu taraf henüz göndermemiş.
    case pendingWrite
    /// Artık yazılamıyor veya süre kapandı; gönderilmemiş.
    case missed
  }

  private func submissionIndicatorKind(submitted: Bool, dayCanAcceptNewEntry: Bool) -> SubmissionIndicatorKind {
    if submitted { return .done }
    if dayCanAcceptNewEntry { return .pendingWrite }
    return .missed
  }

  /// Timeline’daki A/B ile izleyiciyi eşleştirir (VoiceOver).
  private func accessibilityParticipantLabel(isSideA: Bool) -> String {
    guard let t = effectiveTimeline else {
      return isSideA ? localization.string("Side A") : localization.string("Side B")
    }
    let viewerIsA = t.viewerUserId == t.userAId
    let isYou = isSideA ? viewerIsA : !viewerIsA
    return isYou ? localization.string("You") : localization.string("Partner")
  }

  private func submissionAccessibilitySummary(kind: SubmissionIndicatorKind) -> String {
    switch kind {
    case .done:
      return localization.string("Daily diary submitted")
    case .pendingWrite:
      return localization.string("Not submitted yet — still open")
    case .missed:
      return localization.string("Not submitted")
    }
  }

  private func submissionIndicator(
    submitted: Bool,
    dayCanAcceptNewEntry: Bool,
    isSideA: Bool,
    rawDate: String,
    viewerTimeZone: TimeZone
  ) -> some View {
    let kind = submissionIndicatorKind(submitted: submitted, dayCanAcceptNewEntry: dayCanAcceptNewEntry)
    let participant = accessibilityParticipantLabel(isSideA: isSideA)
    let summary = submissionAccessibilitySummary(kind: kind)
    return SubmissionIndicatorGlyphView(
      kind: kind,
      accessibilityLabelText: "\(participant): \(summary)",
      rawDate: rawDate,
      viewerTimeZone: viewerTimeZone,
      animationEpoch: submissionGlyphEpoch
    )
  }

  /// Sağ üst gönderim ikonları. Renkler kart zeminiyle çakışmasın: tik daima mavi, çarpı gri, kum saati güne göre gri/turuncu.
  private struct SubmissionIndicatorGlyphView: View {
    let kind: SubmissionIndicatorKind
    let accessibilityLabelText: String
    let rawDate: String
    let viewerTimeZone: TimeZone
    let animationEpoch: Int

    private var glyph: (name: String, icon: Color, ring: Color, font: Font) {
      PairDiaryHomeView.submissionGlyphSpec(kind: kind, rawDate: rawDate, viewerTimeZone: viewerTimeZone)
    }

    var body: some View {
      let g = glyph
      ZStack {
        Circle()
          .strokeBorder(g.ring, lineWidth: 2)
          .frame(width: 28, height: 28)

        Image(systemName: g.name)
          .font(g.font)
          .foregroundStyle(g.icon)
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel(accessibilityLabelText)
      .id("\(animationEpoch)-\(accessibilityLabelText)")
    }
  }

  /// - Check: daima mavi (ikon + çember).
  /// - Kalem (bugün bekleyen): mavi.
  /// - Kum saati: kartın günü bugünse gri, dünse turuncu; diğer açık günler gri.
  /// - Çarpı: daima gri.
  private static func submissionGlyphSpec(
    kind: SubmissionIndicatorKind,
    rawDate: String,
    viewerTimeZone: TimeZone
  ) -> (name: String, icon: Color, ring: Color, font: Font) {
    let blue = GammyTheme.primary
    let blueRing = blue.opacity(0.42)
    let orange = GammyTheme.warning
    let orangeRing = orange.opacity(0.52)
    let grayIcon = GammyTheme.onSurfaceVariant.opacity(0.88)
    let grayRing = GammyTheme.outlineVariant.opacity(0.92)

    switch kind {
    case .done:
      return ("checkmark", blue, blueRing, .caption.weight(.bold))

    case .pendingWrite:
      if rawDate.isEmpty {
        return ("hourglass", grayIcon, grayRing, .caption.weight(.semibold))
      }
      if isToday(rawDate, in: viewerTimeZone) {
        return ("pencil.line", blue, blueRing, .caption.weight(.semibold))
      }
      if isYesterday(rawDate, in: viewerTimeZone) {
        return ("hourglass", orange, orangeRing, .caption.weight(.semibold))
      }
      return ("hourglass", grayIcon, grayRing, .caption.weight(.semibold))

    case .missed:
      return ("xmark", grayIcon, grayRing, .caption.weight(.bold))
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

// Ön izlemeler `#Preview` içinde fabrikayı kullanır; tip önce tanımlı olsun (Xcode Canvas daha stabil).
private enum PairDiaryPreviewFactory {
  private static let me = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
  private static let partner = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

  static var fullScenarioTimeline: DiaryTimelineResponse {
    DiaryTimelineResponse(
      segments: [
        // Today 1/4 | App user wrote, partner did not (A ✔ B ✖)
        day(
          date: isoDay(offsetFromToday: 0),
          sideA: true,
          sideB: false,
          canOpen: true,
          lockReason: nil
        ),

        // Today 2/4 | App user did not write, partner wrote (A ✖ B ✔)
        day(
          date: isoDay(offsetFromToday: 0),
          sideA: false,
          sideB: true,
          canOpen: false,
          lockReason: nil
        ),

        // Today 3/4 | Both did not write (A ✖ B ✖)
        day(
          date: isoDay(offsetFromToday: 0),
          sideA: false,
          sideB: false,
          canOpen: true,
          lockReason: nil
        ),

        // Today 4/4 | Both wrote (A ✔ B ✔)
        day(
          date: isoDay(offsetFromToday: 0),
          sideA: true,
          sideB: true,
          canOpen: true,
          lockReason: nil
        ),

        // Yesterday 1/4 | App user wrote, partner did not (A ✔ B ✖)
        day(
          date: isoDay(offsetFromToday: -1),
          sideA: true,
          sideB: false,
          canOpen: true,
          lockReason: nil
        ),

        // Yesterday 2/4 | App user did not write, partner wrote (A ✖ B ✔)
        day(
          date: isoDay(offsetFromToday: -1),
          sideA: false,
          sideB: true,
          canOpen: false,
          lockReason: nil
        ),

        // Yesterday 3/4 | Both did not write (A ✖ B ✖)
        day(
          date: isoDay(offsetFromToday: -1),
          sideA: false,
          sideB: false,
          canOpen: true,
          lockReason: nil
        ),

        // Yesterday 4/4 | Both wrote (A ✔ B ✔)
        day(
          date: isoDay(offsetFromToday: -1),
          sideA: true,
          sideB: true,
          canOpen: true,
          lockReason: nil
        ),

        // >2 days 1/4 | App user wrote, partner did not (A ✔ B ✖)
        day(
          date: isoDay(offsetFromToday: -2),
          sideA: true,
          sideB: false,
          canOpen: true,
          lockReason: nil
        ),

        // >2 days 2/4 | App user did not write, partner wrote (A ✖ B ✔)
        day(
          date: isoDay(offsetFromToday: -3),
          sideA: false,
          sideB: true,
          canOpen: false,
          lockReason: "missing_own_entry"
        ),

        // >2 days 3/4 | Both did not write (A ✖ B ✖)
        day(
          date: isoDay(offsetFromToday: -4),
          sideA: false,
          sideB: false,
          canOpen: false,
          lockReason: "missing_entries"
        ),

        // >2 days 4/4 | Both wrote (A ✔ B ✔)
        day(
          date: isoDay(offsetFromToday: -5),
          sideA: true,
          sideB: true,
          canOpen: true,
          lockReason: nil
        ),
      ],
      viewerUserId: me,
      userAId: me,
      userBId: partner,
      viewerIanaTimezone: "Europe/Istanbul"
    )
  }

  /// API sırası: en yeni üstte. Son dolu gün T-7; T-6…T-2 kilit bandı (ortası sandwich); T-1 dün; T bugün.
  static var gapSandwichTimeline: DiaryTimelineResponse {
    DiaryTimelineResponse(
      segments: [
        day(date: isoDay(offsetFromToday: 0), sideA: false, sideB: false, canOpen: true, lockReason: nil),
        day(date: isoDay(offsetFromToday: -1), sideA: true, sideB: false, canOpen: true, lockReason: nil),
        day(date: isoDay(offsetFromToday: -2), sideA: false, sideB: false, canOpen: false, lockReason: "missing_own_entry"),
        gapCollapsed(from: isoDay(offsetFromToday: -5), to: isoDay(offsetFromToday: -3), days: 3),
        day(date: isoDay(offsetFromToday: -6), sideA: false, sideB: false, canOpen: false, lockReason: "missing_own_entry"),
        day(date: isoDay(offsetFromToday: -7), sideA: true, sideB: true, canOpen: true, lockReason: nil),
      ],
      viewerUserId: me,
      userAId: me,
      userBId: partner,
      viewerIanaTimezone: "Europe/Istanbul"
    )
  }

  /// İki ardışık boş gün kilit; dün ve bugün hâlâ yazılabilir (T-4 dolu).
  static var twoLockedDaysTimeline: DiaryTimelineResponse {
    DiaryTimelineResponse(
      segments: [
        day(date: isoDay(offsetFromToday: 0), sideA: false, sideB: false, canOpen: true, lockReason: nil),
        day(date: isoDay(offsetFromToday: -1), sideA: false, sideB: false, canOpen: true, lockReason: nil),
        day(date: isoDay(offsetFromToday: -2), sideA: false, sideB: false, canOpen: false, lockReason: "missing_own_entry"),
        day(date: isoDay(offsetFromToday: -3), sideA: false, sideB: false, canOpen: false, lockReason: "missing_own_entry"),
        day(date: isoDay(offsetFromToday: -4), sideA: true, sideB: true, canOpen: true, lockReason: nil),
      ],
      viewerUserId: me,
      userAId: me,
      userBId: partner,
      viewerIanaTimezone: "Europe/Istanbul"
    )
  }

  private static func gapCollapsed(from: String, to: String, days: Int) -> TimelineSegmentDTO {
    TimelineSegmentDTO(
      kind: "gap_collapsed",
      date: nil,
      fromDate: from,
      toDate: to,
      gapDays: days,
      sideASubmitted: nil,
      sideBSubmitted: nil,
      submittedAtA: nil,
      submittedAtB: nil,
      unlockAt: nil,
      countdownSeconds: nil,
      canOpen: nil,
      canViewPartnerContent: nil,
      lockReason: nil
    )
  }

  private static func day(
    date: String,
    sideA: Bool,
    sideB: Bool,
    canOpen: Bool,
    lockReason: String?,
    countdownSeconds: Int? = nil
  ) -> TimelineSegmentDTO {
    TimelineSegmentDTO(
      kind: "day",
      date: date,
      fromDate: nil,
      toDate: nil,
      gapDays: nil,
      sideASubmitted: sideA,
      sideBSubmitted: sideB,
      submittedAtA: nil,
      submittedAtB: nil,
      unlockAt: nil,
      countdownSeconds: countdownSeconds,
      canOpen: canOpen,
      canViewPartnerContent: canOpen,
      lockReason: lockReason
    )
  }

  private static func gap(from: String, to: String, days: Int) -> TimelineSegmentDTO {
    TimelineSegmentDTO(
      kind: "gap",
      date: nil,
      fromDate: from,
      toDate: to,
      gapDays: days,
      sideASubmitted: nil,
      sideBSubmitted: nil,
      submittedAtA: nil,
      submittedAtB: nil,
      unlockAt: nil,
      countdownSeconds: nil,
      canOpen: nil,
      canViewPartnerContent: nil,
      lockReason: nil
    )
  }

  private static func isoDay(offsetFromToday days: Int) -> String {
    let date = Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
  }
}

private struct PairDiaryHomeChromePreview: View {
  @StateObject private var auth = AuthViewModel()
  @StateObject private var root = RootFlowViewModel()
  @StateObject private var pairDiaryTimelineStore = PairDiaryTimelineStore()

  private let pairId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
  private let userA = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
  private let userB = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

  private var previewTimeline: DiaryTimelineResponse {
    PairDiaryPreviewFactory.fullScenarioTimeline
  }

  var body: some View {
    GammyAppChrome {
      PairDiaryHomeView(previewTimeline: previewTimeline, pairId: pairId)
    }
    .environmentObject(auth)
    .environmentObject(root)
    .environmentObject(pairDiaryTimelineStore)
    .environmentObject(AppLocalization())
    .environmentObject(PairDashboardStore())
    .task {
      root.isLoadingMe = false
      root.onboardingCompleted = true
      root.profileDisplayName = "Preview User"
      root.profileEmail = "preview@gammy.app"
      root.activePair = MeResponse.ActivePairDTO(
        id: pairId,
        userAId: userA,
        userBId: userB,
        inviterUserId: nil,
        createdAt: "2026-05-01T10:00:00Z",
        isOwner: true,
        displayNameA: "You",
        displayNameB: "Partner",
        relationshipStartOn: "2026-05-01",
        spotifyPlaylistName: "Deer Diary - You & Partner",
        diarySettings: nil,
        pairSetupComplete: true,
        ownerMilestonesCompleted: true,
        ownerDiaryPrefsCompleted: true
      )
    }
  }
}

#Preview("Pair Diary Home - Mock Timeline") {
  NavigationStack {
    PairDiaryHomeView(previewTimeline: PairDiaryPreviewFactory.fullScenarioTimeline)
  }
  .environmentObject(PairDiaryTimelineStore())
  .environmentObject(AppLocalization())
}

#Preview("Pair Diary — gap sandwich (locked streak)") {
  NavigationStack {
    PairDiaryHomeView(previewTimeline: PairDiaryPreviewFactory.gapSandwichTimeline)
  }
  .environmentObject(PairDiaryTimelineStore())
  .environmentObject(AppLocalization())
}

#Preview("Pair Diary — two locked days") {
  NavigationStack {
    PairDiaryHomeView(previewTimeline: PairDiaryPreviewFactory.twoLockedDaysTimeline)
  }
  .environmentObject(PairDiaryTimelineStore())
  .environmentObject(AppLocalization())
}

#Preview("Pair Diary Home - With App Chrome") {
  PairDiaryHomeChromePreview()
}
