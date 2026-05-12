import { createHash } from "crypto";

const ALPHANUM = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

export function inviteCodeForUserId(userId: string, length = 8): string {
  const bytes = createHash("sha256").update(`pair-invite:${userId}`).digest();
  let out = "";
  for (let i = 0; i < length; i++) {
    out += ALPHANUM[bytes[i]! % ALPHANUM.length];
  }
  return out;
}
