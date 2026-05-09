const MOOD_AXIS_MIN = 0;
const MOOD_AXIS_MAX = 10;
const MOOD_AXIS_DEFAULT = 5;

/** Clamp optional mood axis to 0–10 integers; invalid/missing → default 5. */
export function clampMoodAxis(value: unknown): number {
  if (value === undefined || value === null) return MOOD_AXIS_DEFAULT;
  const n = typeof value === "number" ? value : Number(value);
  if (!Number.isFinite(n)) return MOOD_AXIS_DEFAULT;
  return Math.min(MOOD_AXIS_MAX, Math.max(MOOD_AXIS_MIN, Math.round(n)));
}

export function validatePhotoDailyUrls(urls: unknown): string | null {
  if (!Array.isArray(urls)) return "photo_daily_urls must be an array";
  if (urls.length < 1) return "photo_daily_urls must contain at least one URL";
  for (const u of urls) {
    if (typeof u !== "string" || !u.trim()) {
      return "photo_daily_urls must be non-empty strings";
    }
  }
  return null;
}

export function validateOptionalUrlArray(
  fieldName: string,
  urls: unknown,
): string | null {
  if (urls === undefined) return null;
  if (!Array.isArray(urls)) return `${fieldName} must be an array`;
  for (const u of urls) {
    if (typeof u !== "string") return `${fieldName} must be string URLs`;
  }
  return null;
}
