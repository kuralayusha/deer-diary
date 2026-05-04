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
