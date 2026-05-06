/** Pure timeline builder for pair diary cards (day + collapsed gap segments). */

export type RawDiaryEntry = {
  entry_date: string;
  author_user_id: string;
  submitted_at: string;
};

export type TimelineDaySegment = {
  kind: "day";
  date: string;
  side_a_submitted: boolean;
  side_b_submitted: boolean;
  submitted_at_a: string | null;
  submitted_at_b: string | null;
  unlock_at: string | null;
  countdown_seconds: number | null;
  can_open: boolean;
  can_view_partner_content: boolean;
  lock_reason: "missing_own_entry" | "delayed_reveal" | null;
};

/** Middle of a long empty streak (older than yesterday): "··· These days ···" */
export type TimelineGapCollapsedSegment = {
  kind: "gap_collapsed";
  from_date: string;
  to_date: string;
  gap_days: number;
};

export type TimelineSegment = TimelineDaySegment | TimelineGapCollapsedSegment;

function compareDate(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

function maxDate(a: string, b: string): string {
  return compareDate(a, b) >= 0 ? a : b;
}

function minDate(a: string, b: string): string {
  return compareDate(a, b) <= 0 ? a : b;
}

/** Proleptic Gregorian yyyy-MM-dd + day delta (matches stored entry_date calendar). */
function addCalendarDaysIso(isoDate: string, deltaDays: number): string {
  const [y, m, d] = isoDate.split("-").map((x) => parseInt(x, 10));
  const dt = new Date(Date.UTC(y, m - 1, d));
  dt.setUTCDate(dt.getUTCDate() + deltaDays);
  return dt.toISOString().slice(0, 10);
}

function* eachCalendarDayInclusive(from: string, to: string): Generator<string> {
  let cur = from;
  while (compareDate(cur, to) <= 0) {
    yield cur;
    cur = addCalendarDaysIso(cur, 1);
  }
}

function computeUnlockAt(
  submittedA: string | null,
  submittedB: string | null,
  revealDelayDays: number,
): string | null {
  if (revealDelayDays <= 0 || !submittedA || !submittedB) return null;
  const t = Math.max(new Date(submittedA).getTime(), new Date(submittedB).getTime());
  return new Date(t + revealDelayDays * 86_400_000).toISOString();
}

function enrichDay(
  date: string,
  sideA: boolean,
  sideB: boolean,
  submittedA: string | null,
  submittedB: string | null,
  viewerUserId: string,
  userAId: string,
  userBId: string,
  revealDelayDays: number,
  now: Date,
  todayStr: string,
  yesterdayStr: string,
): TimelineDaySegment {
  const both = sideA && sideB;
  const viewerIsA = viewerUserId === userAId;
  const hasOwn = viewerIsA ? sideA : sideB;

  const unlockAt = both ? computeUnlockAt(submittedA, submittedB, revealDelayDays) : null;
  const delayActive = revealDelayDays > 0;
  const mutualUnlocked =
    both && (!delayActive || (unlockAt != null && now.getTime() >= new Date(unlockAt).getTime()));

  const canViewPartnerContent = both && (!delayActive || mutualUnlocked);
  const isToday = date === todayStr;
  const isYesterday = date === yesterdayStr;

  let canOpen = hasOwn || canViewPartnerContent;
  if (!canOpen && (isToday || isYesterday) && !hasOwn) {
    canOpen = true;
  }

  let lock_reason: TimelineDaySegment["lock_reason"] = null;
  if (!canOpen) {
    lock_reason = "missing_own_entry";
  } else if (
    both &&
    delayActive &&
    unlockAt != null &&
    now.getTime() < new Date(unlockAt).getTime()
  ) {
    lock_reason = "delayed_reveal";
  }

  const countdown_seconds =
    unlockAt != null && both && delayActive && now.getTime() < new Date(unlockAt).getTime()
      ? Math.max(0, Math.floor((new Date(unlockAt).getTime() - now.getTime()) / 1000))
      : null;

  return {
    kind: "day",
    date,
    side_a_submitted: sideA,
    side_b_submitted: sideB,
    submitted_at_a: submittedA,
    submitted_at_b: submittedB,
    unlock_at: unlockAt,
    countdown_seconds,
    can_open: canOpen,
    can_view_partner_content: canViewPartnerContent,
    lock_reason,
  };
}

function flushLockedEmptyRun(
  run: string[],
  segments: TimelineSegment[],
  viewerUserId: string,
  userAId: string,
  userBId: string,
  revealDelayDays: number,
  now: Date,
  todayStr: string,
  yesterdayStr: string,
) {
  if (run.length === 0) return;

  if (run.length <= 2) {
    for (const d of run) {
      segments.push(
        enrichDay(d, false, false, null, null, viewerUserId, userAId, userBId, revealDelayDays, now, todayStr, yesterdayStr),
      );
    }
    return;
  }

  const first = run[0];
  const last = run[run.length - 1];
  const middle = run.slice(1, -1);

  segments.push(
    enrichDay(first, false, false, null, null, viewerUserId, userAId, userBId, revealDelayDays, now, todayStr, yesterdayStr),
  );

  if (middle.length > 0) {
    segments.push({
      kind: "gap_collapsed",
      from_date: middle[0],
      to_date: middle[middle.length - 1],
      gap_days: middle.length,
    });
  }

  segments.push(
    enrichDay(last, false, false, null, null, viewerUserId, userAId, userBId, revealDelayDays, now, todayStr, yesterdayStr),
  );
}

export function buildDiaryTimeline(input: {
  pairCreatedAt: string;
  userAId: string;
  userBId: string;
  viewerUserId: string;
  viewerIanaTimezone?: string | null;
  entries: RawDiaryEntry[];
  revealDelayDays: number | null;
  now?: Date;
}): TimelineSegment[] {
  const now = input.now ?? new Date();
  const revealDelayDays = Math.max(0, input.revealDelayDays ?? 0);
  const viewerTimeZone = input.viewerIanaTimezone || "UTC";

  const pairStart = input.pairCreatedAt.slice(0, 10);
  const todayStr = new Intl.DateTimeFormat("en-CA", {
    timeZone: viewerTimeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);

  const yesterdayStr = addCalendarDaysIso(todayStr, -1);

  const byDate = new Map<string, { a?: string; b?: string }>();
  for (const e of input.entries) {
    const d = e.entry_date.slice(0, 10);
    const slot = byDate.get(d) ?? {};
    if (e.author_user_id === input.userAId) slot.a = e.submitted_at;
    if (e.author_user_id === input.userBId) slot.b = e.submitted_at;
    byDate.set(d, slot);
  }

  let start = pairStart;
  for (const d of byDate.keys()) {
    start = minDate(start, d);
  }
  const end = maxDate(todayStr, start);

  const ascending: TimelineSegment[] = [];
  let lockedRun: string[] = [];

  const flushRun = () => {
    flushLockedEmptyRun(
      lockedRun,
      ascending,
      input.viewerUserId,
      input.userAId,
      input.userBId,
      revealDelayDays,
      now,
      todayStr,
      yesterdayStr,
    );
    lockedRun = [];
  };

  for (const date of eachCalendarDayInclusive(start, end)) {
    const slot = byDate.get(date);
    const sideA = Boolean(slot?.a);
    const sideB = Boolean(slot?.b);
    const hasAny = sideA || sideB;

    const isToday = date === todayStr;
    const isYesterday = date === yesterdayStr;
    const beforeYesterday = compareDate(date, yesterdayStr) < 0;

    if (isToday || isYesterday) {
      flushRun();
      ascending.push(
        enrichDay(
          date,
          sideA,
          sideB,
          slot?.a ?? null,
          slot?.b ?? null,
          input.viewerUserId,
          input.userAId,
          input.userBId,
          revealDelayDays,
          now,
          todayStr,
          yesterdayStr,
        ),
      );
      continue;
    }

    if (hasAny) {
      flushRun();
      ascending.push(
        enrichDay(
          date,
          sideA,
          sideB,
          slot?.a ?? null,
          slot?.b ?? null,
          input.viewerUserId,
          input.userAId,
          input.userBId,
          revealDelayDays,
          now,
          todayStr,
          yesterdayStr,
        ),
      );
      continue;
    }

    if (beforeYesterday) {
      lockedRun.push(date);
    }
  }

  flushRun();

  ascending.reverse();
  return ascending;
}
