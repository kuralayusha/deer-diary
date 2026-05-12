/**
 * Pair dashboard date math uses civil calendar `YYYY-MM-DD` strings.
 * "Today" and rolling windows use the pair's IANA timezone via `Intl`.
 * Adding/subtracting days uses UTC Gregorian components (timezone-agnostic dates),
 * matching how `entry_date` is stored.
 */

export function safeIanaTimeZone(raw: string | null | undefined): string {
  const trimmed = typeof raw === "string" ? raw.trim() : "";
  if (!trimmed) return "UTC";
  try {
    Intl.DateTimeFormat("en-US", { timeZone: trimmed }).format(new Date(0));
    return trimmed;
  } catch {
    return "UTC";
  }
}

export function formatZonedYmd(date: Date, timeZone: string): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(date);
}

/** Proleptic Gregorian; safe for `entry_date` comparisons. */
export function addDaysYmd(ymd: string, deltaDays: number): string {
  const [y, m, d] = ymd.split("-").map((s) => Number(s));
  if (!Number.isFinite(y) || !Number.isFinite(m) || !Number.isFinite(d)) {
    return ymd;
  }
  const utc = Date.UTC(y, m - 1, d + deltaDays);
  const dt = new Date(utc);
  const yy = dt.getUTCFullYear();
  const mm = String(dt.getUTCMonth() + 1).padStart(2, "0");
  const dd = String(dt.getUTCDate()).padStart(2, "0");
  const ys = String(yy).padStart(4, "0");
  return `${ys}-${mm}-${dd}`;
}

export function compareYmd(a: string, b: string): number {
  if (a === b) return 0;
  return a < b ? -1 : 1;
}

export function isYmdInInclusiveRange(ymd: string, start: string, end: string): boolean {
  return compareYmd(ymd, start) >= 0 && compareYmd(ymd, end) <= 0;
}

/** Monday-based ISO-style week start for the civil `ymd` (UTC anchor). */
export function mondayWeekStartForYmd(ymd: string): string {
  const [y, m, d] = ymd.split("-").map((s) => Number(s));
  const dt = new Date(Date.UTC(y, m - 1, d, 12, 0, 0));
  const dow = dt.getUTCDay(); // 0 Sun .. 6 Sat
  const mondayOffset = (dow + 6) % 7;
  return addDaysYmd(ymd, -mondayOffset);
}
