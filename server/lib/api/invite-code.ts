import { randomInt } from "crypto";

/** No 0/O/1/I, so a code can be read out loud. */
const ALPHANUM = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

/** Random per invite. A pending invite keeps its code until it is used or expires. */
export function generateInviteCode(length = 8): string {
  let out = "";
  for (let i = 0; i < length; i++) {
    out += ALPHANUM[randomInt(ALPHANUM.length)];
  }
  return out;
}
