export const mediaBucket = process.env.SUPABASE_DIARY_MEDIA_BUCKET ?? "diary-media";

/**
 * Photos are stored as `{bucket}/pairs/{pairId}/users/{userId}/{date}/{file}`.
 * Entry values come from the client and are later signed with the service role,
 * so anything outside the author's own folder in this pair must be rejected.
 */
export function isOwnMediaPath(value: unknown, pairId: string, authorId: string): value is string {
  if (typeof value !== "string") return false;
  const parts = value.split("/");
  if (parts.length !== 7) return false;
  const [bucket, pairs, pair, users, user, date, file] = parts;
  return (
    bucket === mediaBucket
    && pairs === "pairs"
    && pair.toLowerCase() === pairId.toLowerCase()
    && users === "users"
    && user.toLowerCase() === authorId.toLowerCase()
    && /^\d{4}-\d{2}-\d{2}$/.test(date)
    && /^[A-Za-z0-9_-]+\.(jpg|jpeg|png|webp)$/.test(file)
  );
}
