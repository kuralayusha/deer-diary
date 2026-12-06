import { isOwnMediaPath } from "@/lib/api/diary-media";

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

export function isEntryDate(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().startsWith(value);
}

export function validatePhotoUrls(
  fieldName: string,
  urls: unknown,
  pairId: string,
  authorId: string,
): string | null {
  if (urls === undefined) return null;
  if (!Array.isArray(urls)) return `${fieldName} must be an array`;
  if (!urls.every((u) => isOwnMediaPath(u, pairId, authorId))) {
    return `${fieldName} may only reference your own uploads`;
  }
  return null;
}
