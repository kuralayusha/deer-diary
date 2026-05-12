import {
  addDaysYmd,
  compareYmd,
  formatZonedYmd,
  isYmdInInclusiveRange,
  mondayWeekStartForYmd,
  safeIanaTimeZone,
} from "@/lib/dashboard/timezone";

export type DiaryEntryDashboardRow = {
  entry_date: string;
  author_user_id: string;
  mood_stressed_relaxed: number;
  mood_sad_happy: number;
  mood_tired_energetic: number;
  photo_daily_urls: string[] | null;
  photo_food_urls: string[] | null;
  photo_outfit_urls: string[] | null;
  spotify_track_url: string | null;
  spotify_track_title: string | null;
  spotify_track_artist: string | null;
  spotify_track_album_name: string | null;
  spotify_track_artwork_url: string | null;
  submitted_at: string;
};

export type PairSpotifyPlaylistRow = {
  spotify_playlist_id: string | null;
  playlist_name: string | null;
};

type AxisKey = "stressed_relaxed" | "sad_happy" | "tired_energetic";

type WeeklyPoint = { week_start: string; value: number | null; sample_count: number };

type AxisTrend = {
  weekly_series: WeeklyPoint[];
  current_period_avg: number | null;
  previous_period_avg: number | null;
  delta: number | null;
  direction: "up" | "down" | "flat" | null;
};

export type PairDashboardPayload = {
  as_of: string;
  timezone: string;
  pulse_hint_key: string | null;
  pulse: {
    score: number;
    weights: { streak: number; participation: number; mood_sync: number; activity: number };
    components: {
      streak: number;
      participation: number;
      mood_sync: number;
      activity: number;
    };
    phrase_key: string;
  } | null;
  current_streak: { days: number; includes_today: boolean };
  shared_days: { total: number; both_wrote: number };
  emotional_sync: {
    all_time: { score: number | null; percentage: number | null; days_counted: number };
    last_30_days: { score: number | null; percentage: number | null; days_counted: number };
  };
  mood_trends: {
    stressed_relaxed: AxisTrend;
    sad_happy: AxisTrend;
    tired_energetic: AxisTrend;
  };
  this_month: {
    entries_count: number;
    photos_count: number;
    songs_count: number;
    window_start: string;
    window_end: string;
  };
  shared_soundtrack: {
    tracks: Array<{
      spotify_track_url: string;
      title: string;
      artist: string;
      album_name: string | null;
      artwork_url: string | null;
      entry_date: string;
      author_user_id: string;
    }>;
    playlist: {
      spotify_playlist_id: string | null;
      playlist_name: string | null;
      playlist_open_url: string | null;
    };
  };
};

const PULSE_WEIGHTS = {
  streak: 0.25,
  participation: 0.25,
  mood_sync: 0.25,
  activity: 0.25,
} as const;

const MIN_SHARED_DAYS_FOR_PULSE = 3;
const MIN_BOTH_WROTE_DAYS_FOR_SYNC = 3;
const ACTIVITY_TARGET_ENTRIES_30D = 40;
const STREAK_SATURATION_DAYS = 14;
const TREND_EPS = 0.12;

function clamp01(n: number): number {
  if (!Number.isFinite(n)) return 0;
  return Math.min(1, Math.max(0, n));
}

function roundToInt(n: number): number {
  return Math.round(n);
}

function phraseKeyForScore(score: number): string {
  if (score <= 39) return "dashboard.pulse.phrase.starting";
  if (score <= 59) return "dashboard.pulse.phrase.steady";
  if (score <= 79) return "dashboard.pulse.phrase.strong";
  return "dashboard.pulse.phrase.glowing";
}

function axisValue(row: DiaryEntryDashboardRow, axis: AxisKey): number {
  switch (axis) {
    case "stressed_relaxed":
      return row.mood_stressed_relaxed;
    case "sad_happy":
      return row.mood_sad_happy;
    case "tired_energetic":
      return row.mood_tired_energetic;
  }
}

function dayPairAxisAvg(
  byAuthor: Map<string, DiaryEntryDashboardRow>,
  userAId: string,
  userBId: string,
  axis: AxisKey,
): number | null {
  const a = byAuthor.get(userAId);
  const b = byAuthor.get(userBId);
  if (a && b) return (axisValue(a, axis) + axisValue(b, axis)) / 2;
  const one = a ?? b;
  if (!one) return null;
  return axisValue(one, axis);
}

function emotionalSyncForDates(
  dates: string[],
  byDate: Map<string, Map<string, DiaryEntryDashboardRow>>,
  userAId: string,
  userBId: string,
): { score: number | null; percentage: number | null; days_counted: number } {
  const qualifying = dates.filter((dt) => {
    const m = byDate.get(dt);
    if (!m) return false;
    return m.has(userAId) && m.has(userBId);
  });

  if (qualifying.length < MIN_BOTH_WROTE_DAYS_FOR_SYNC) {
    return { score: null, percentage: null, days_counted: qualifying.length };
  }

  let sum = 0;
  for (const dt of qualifying) {
    const m = byDate.get(dt);
    if (!m) continue;
    const a = m.get(userAId);
    const b = m.get(userBId);
    if (!a || !b) continue;
    const manhattan =
      Math.abs(a.mood_stressed_relaxed - b.mood_stressed_relaxed) +
      Math.abs(a.mood_sad_happy - b.mood_sad_happy) +
      Math.abs(a.mood_tired_energetic - b.mood_tired_energetic);
    const dist = manhattan / 3;
    const daySync = 1 - dist / 10;
    sum += clamp01(daySync);
  }
  const avg = sum / qualifying.length;
  return {
    score: avg,
    percentage: roundToInt(avg * 100),
    days_counted: qualifying.length,
  };
}

function meanNullable(values: number[]): number | null {
  if (values.length === 0) return null;
  const sum = values.reduce((a, b) => a + b, 0);
  return sum / values.length;
}

function directionFromDeltas(
  current: number | null,
  previous: number | null,
): { delta: number | null; direction: "up" | "down" | "flat" | null } {
  if (current === null || previous === null) {
    return { delta: null, direction: null };
  }
  const delta = current - previous;
  if (Math.abs(delta) < TREND_EPS) return { delta, direction: "flat" };
  return { delta, direction: delta > 0 ? "up" : "down" };
}

function buildWeeklySeries(
  axis: AxisKey,
  weekStartsOldestFirst: string[],
  byDate: Map<string, Map<string, DiaryEntryDashboardRow>>,
  userAId: string,
  userBId: string,
): WeeklyPoint[] {
  return weekStartsOldestFirst.map((weekStart) => {
    const dailyAvgs: number[] = [];
    for (const [dt, authors] of byDate.entries()) {
      if (mondayWeekStartForYmd(dt) !== weekStart) continue;
      const v = dayPairAxisAvg(authors, userAId, userBId, axis);
      if (v !== null) dailyAvgs.push(v);
    }
    const value = meanNullable(dailyAvgs);
    return { week_start: weekStart, value, sample_count: dailyAvgs.length };
  });
}

function periodAvgForAxis(
  axis: AxisKey,
  byDate: Map<string, Map<string, DiaryEntryDashboardRow>>,
  userAId: string,
  userBId: string,
  start: string,
  end: string,
): number | null {
  const vals: number[] = [];
  for (const [dt, authors] of byDate.entries()) {
    if (!isYmdInInclusiveRange(dt, start, end)) continue;
    const v = dayPairAxisAvg(authors, userAId, userBId, axis);
    if (v !== null) vals.push(v);
  }
  return meanNullable(vals);
}

function buildAxisTrend(
  axis: AxisKey,
  weekStartsOldestFirst: string[],
  byDate: Map<string, Map<string, DiaryEntryDashboardRow>>,
  userAId: string,
  userBId: string,
  windowStart: string,
  windowEnd: string,
  prevStart: string,
  prevEnd: string,
): AxisTrend {
  const weekly_series = buildWeeklySeries(axis, weekStartsOldestFirst, byDate, userAId, userBId);
  const current_period_avg = periodAvgForAxis(axis, byDate, userAId, userBId, windowStart, windowEnd);
  const previous_period_avg = periodAvgForAxis(axis, byDate, userAId, userBId, prevStart, prevEnd);
  const { delta, direction } = directionFromDeltas(current_period_avg, previous_period_avg);
  return {
    weekly_series,
    current_period_avg,
    previous_period_avg,
    delta,
    direction,
  };
}

function photoCountForRow(row: DiaryEntryDashboardRow): number {
  const daily = row.photo_daily_urls?.length ?? 0;
  const food = row.photo_food_urls?.length ?? 0;
  const outfit = row.photo_outfit_urls?.length ?? 0;
  return daily + food + outfit;
}

function computeCurrentStreak(args: {
  todayYmd: string;
  byDate: Map<string, Map<string, DiaryEntryDashboardRow>>;
  userAId: string;
  userBId: string;
}): { days: number; includes_today: boolean } {
  const { todayYmd, byDate, userAId, userBId } = args;

  const bothOn = (ymd: string): boolean => {
    const m = byDate.get(ymd);
    if (!m) return false;
    return m.has(userAId) && m.has(userBId);
  };

  let days = 0;
  if (bothOn(todayYmd)) {
    let cursor = todayYmd;
    while (bothOn(cursor)) {
      days += 1;
      cursor = addDaysYmd(cursor, -1);
    }
    return { days, includes_today: true };
  }

  let cursor = addDaysYmd(todayYmd, -1);
  while (bothOn(cursor)) {
    days += 1;
    cursor = addDaysYmd(cursor, -1);
  }
  return { days, includes_today: false };
}

export function computePairDashboard(input: {
  entries: DiaryEntryDashboardRow[];
  userAId: string;
  userBId: string;
  defaultTimezone: string | null | undefined;
  playlist: PairSpotifyPlaylistRow | null;
  now?: Date;
}): PairDashboardPayload {
  const now = input.now ?? new Date();
  const timezone = safeIanaTimeZone(input.defaultTimezone);
  const todayYmd = formatZonedYmd(now, timezone);

  const userAId = input.userAId;
  const userBId = input.userBId;

  const byDate = new Map<string, Map<string, DiaryEntryDashboardRow>>();
  for (const e of input.entries) {
    const dt = e.entry_date;
    if (!/^\d{4}-\d{2}-\d{2}$/.test(dt)) continue;
    let m = byDate.get(dt);
    if (!m) {
      m = new Map();
      byDate.set(dt, m);
    }
    m.set(e.author_user_id, e);
  }

  const sharedDateList = [...byDate.keys()].sort((a, b) => compareYmd(a, b));
  const sharedTotal = sharedDateList.length;
  let bothWrote = 0;
  for (const dt of sharedDateList) {
    const m = byDate.get(dt);
    if (m && m.has(userAId) && m.has(userBId)) bothWrote += 1;
  }

  const current_streak = computeCurrentStreak({ todayYmd, byDate, userAId, userBId });

  const allTimeSync = emotionalSyncForDates(sharedDateList, byDate, userAId, userBId);

  const windowEnd = todayYmd;
  const windowStart = addDaysYmd(todayYmd, -29);
  const prevEnd = addDaysYmd(windowStart, -1);
  const prevStart = addDaysYmd(prevEnd, -29);

  const last30Dates = sharedDateList.filter((d) => isYmdInInclusiveRange(d, windowStart, windowEnd));
  const last30Sync = emotionalSyncForDates(last30Dates, byDate, userAId, userBId);

  let entries30 = 0;
  let photos30 = 0;
  let songs30 = 0;
  for (const e of input.entries) {
    if (!isYmdInInclusiveRange(e.entry_date, windowStart, windowEnd)) continue;
    entries30 += 1;
    photos30 += photoCountForRow(e);
    if (e.spotify_track_url && e.spotify_track_url.trim().length > 0) songs30 += 1;
  }

  const mondayThisWeek = mondayWeekStartForYmd(todayYmd);
  const weekStartsOldestFirst: string[] = [];
  for (let i = 0; i < 12; i += 1) {
    weekStartsOldestFirst.push(addDaysYmd(mondayThisWeek, -7 * (11 - i)));
  }

  const mood_trends = {
    stressed_relaxed: buildAxisTrend(
      "stressed_relaxed",
      weekStartsOldestFirst,
      byDate,
      userAId,
      userBId,
      windowStart,
      windowEnd,
      prevStart,
      prevEnd,
    ),
    sad_happy: buildAxisTrend("sad_happy", weekStartsOldestFirst, byDate, userAId, userBId, windowStart, windowEnd, prevStart, prevEnd),
    tired_energetic: buildAxisTrend(
      "tired_energetic",
      weekStartsOldestFirst,
      byDate,
      userAId,
      userBId,
      windowStart,
      windowEnd,
      prevStart,
      prevEnd,
    ),
  } satisfies PairDashboardPayload["mood_trends"];

  const streakScore = clamp01(current_streak.days / STREAK_SATURATION_DAYS);
  const participationScore = sharedTotal > 0 ? clamp01(bothWrote / sharedTotal) : 0;
  const moodSyncScore = allTimeSync.score === null ? 0 : clamp01(allTimeSync.score);
  const activityScore = clamp01(entries30 / ACTIVITY_TARGET_ENTRIES_30D);

  let pulse: PairDashboardPayload["pulse"] = null;
  let pulse_hint_key: string | null = null;

  if (sharedTotal < MIN_SHARED_DAYS_FOR_PULSE) {
    pulse_hint_key = "dashboard.pulse.insufficientDataHint";
  } else {
    /**
     * Relationship Pulse (documented contract):
     * Each component is 0–1; equal weights (25%). Final = round(mean * 100).
     * - streakScore = min(current_streak_days / 14, 1)
     * - participationScore = both_wrote_days / shared_days (else 0)
     * - moodSyncScore = all-time emotional sync mean (0–1); missing sync → 0
     * - activityScore = min(entries_last_30_days / 40, 1)
     */
    const mean01 =
      (streakScore + participationScore + moodSyncScore + activityScore) / 4;
    const score = roundToInt(mean01 * 100);
    pulse = {
      score,
      weights: { ...PULSE_WEIGHTS },
      components: {
        streak: streakScore,
        participation: participationScore,
        mood_sync: moodSyncScore,
        activity: activityScore,
      },
      phrase_key: phraseKeyForScore(score),
    };
  }

  const playlistIdRaw = input.playlist?.spotify_playlist_id?.trim() ?? "";
  const playlistNameRaw = input.playlist?.playlist_name?.trim() ?? "";
  const playlistId = playlistIdRaw.length > 0 ? playlistIdRaw : null;
  const playlistName = playlistNameRaw.length > 0 ? playlistNameRaw : null;
  const playlist_open_url =
    playlistId !== null ? `https://open.spotify.com/playlist/${playlistId}` : null;

  const soundtrackCandidates = input.entries
    .filter((e) => e.spotify_track_url && e.spotify_track_url.trim().length > 0)
    .sort((a, b) => {
      const dc = compareYmd(b.entry_date, a.entry_date);
      if (dc !== 0) return dc;
      return b.submitted_at.localeCompare(a.submitted_at);
    })
    .slice(0, 10)
    .map((e) => ({
      spotify_track_url: e.spotify_track_url as string,
      title: (e.spotify_track_title ?? "").trim(),
      artist: (e.spotify_track_artist ?? "").trim(),
      album_name: e.spotify_track_album_name?.trim() ? e.spotify_track_album_name : null,
      artwork_url: e.spotify_track_artwork_url?.trim() ? e.spotify_track_artwork_url : null,
      entry_date: e.entry_date,
      author_user_id: e.author_user_id,
    }));

  return {
    as_of: now.toISOString(),
    timezone,
    pulse_hint_key,
    pulse,
    current_streak,
    shared_days: { total: sharedTotal, both_wrote: bothWrote },
    emotional_sync: {
      all_time: allTimeSync,
      last_30_days: last30Sync,
    },
    mood_trends,
    this_month: {
      entries_count: entries30,
      photos_count: photos30,
      songs_count: songs30,
      window_start: windowStart,
      window_end: windowEnd,
    },
    shared_soundtrack: {
      tracks: soundtrackCandidates,
      playlist: {
        spotify_playlist_id: playlistId,
        playlist_name: playlistName,
        playlist_open_url,
      },
    },
  };
}
