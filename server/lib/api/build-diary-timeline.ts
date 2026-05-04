/** Pure timeline builder for pair diary cards (day + gap segments). */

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

export type TimelineGapSegment = {
  kind: "gap";
  from_date: string;
  to_date: string;
  gap_days: number;
};

export type TimelineSegment = TimelineDaySegment | TimelineGapSegment;

function* eachUtcDate(from: string, to: string): Generator<string> {
  const start = new Date(`${from}T12:00:00.000Z`);
  const end = new Date(`${to}T12:00:00.000Z`);
  for (let d = new Date(start); d <= end; d.setUTCDate(d.getUTCDate() + 1)) {
    yield d.toISOString().slice(0, 10);
  }
}

function compareDate(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

function maxDate(a: string, b: string): string {
  return compareDate(a, b) >= 0 ? a : b;
}

function minDate(a: string, b: string): string {
  return compareDate(a, b) <= 0 ? a : b;
}

function prevUtcCalendarDay(date: string): string {
  const d = new Date(`${date}T12:00:00.000Z`);
  d.setUTCDate(d.getUTCDate() - 1);
  return d.toISOString().slice(0, 10);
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
): TimelineDaySegment {
  const both = sideA && sideB;
  const viewerIsA = viewerUserId === userAId;
  const hasOwn = viewerIsA ? sideA : sideB;

  const unlockAt = both ? computeUnlockAt(submittedA, submittedB, revealDelayDays) : null;
  const delayActive = revealDelayDays > 0;
  const mutualUnlocked =
    both && (!delayActive || (unlockAt != null && now.getTime() >= new Date(unlockAt).getTime()));

  const canViewPartnerContent = both && (!delayActive || mutualUnlocked);
  const canOpen = hasOwn || canViewPartnerContent;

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

export function buildDiaryTimeline(input: {
  pairCreatedAt: string;
  userAId: string;
  userBId: string;
  viewerUserId: string;
  entries: RawDiaryEntry[];
  revealDelayDays: number | null;
  now?: Date;
}): TimelineSegment[] {
  const now = input.now ?? new Date();
  const revealDelayDays = Math.max(0, input.revealDelayDays ?? 0);

  const pairStart = input.pairCreatedAt.slice(0, 10);
  const today = now.toISOString().slice(0, 10);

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
  const end = maxDate(today, start);

  const segments: TimelineSegment[] = [];
  let gapFrom: string | null = null;

  const flushGap = (to: string) => {
    if (!gapFrom) return;
    const gapDays =
      Math.round(
        (new Date(`${to}T12:00:00.000Z`).getTime() - new Date(`${gapFrom}T12:00:00.000Z`).getTime()) /
          86_400_000,
      ) + 1;
    segments.push({
      kind: "gap",
      from_date: gapFrom,
      to_date: to,
      gap_days: gapDays,
    });
    gapFrom = null;
  };

  for (const date of eachUtcDate(start, end)) {
    const slot = byDate.get(date);
    const sideA = Boolean(slot?.a);
    const sideB = Boolean(slot?.b);
    const hasAny = sideA || sideB;

    if (hasAny) {
      if (gapFrom) {
        flushGap(prevUtcCalendarDay(date));
      }
      segments.push(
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
        ),
      );
    } else if (!gapFrom) {
      gapFrom = date;
    }
  }

  if (gapFrom) {
    flushGap(end);
  }

  return segments;
}
