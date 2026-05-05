import { randomUUID } from "crypto";

import { validateDiaryUploadSignInput } from "@/lib/api/diary-upload-validation";
import { getPairForMember } from "@/lib/api/pair-access";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const bucketName = process.env.SUPABASE_DIARY_MEDIA_BUCKET ?? "diary-media";

export async function POST(
  request: Request,
  context: { params: Promise<{ pairId: string }> },
) {
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId } = await context.params;
  const pair = await getPairForMember(auth.ctx.supabase, pairId, auth.ctx.user.id);
  if (!pair) return jsonError(404, "Pair not found or access denied");

  let rawBody: unknown;
  try {
    rawBody = await request.json();
  } catch {
    return jsonError(400, "Invalid JSON body");
  }

  const parsed = validateDiaryUploadSignInput(rawBody);
  if (!parsed.ok) return jsonError(400, parsed.error);

  const { kind, contentType, fileExt, entryDate } = parsed.value;
  const objectPath =
    `pairs/${pairId}/users/${auth.ctx.user.id}/${entryDate}/${kind}-${randomUUID()}.${fileExt}`;

  const admin = createServiceRoleClient();
  const { data, error } = await admin.storage
    .from(bucketName)
    .createSignedUploadUrl(objectPath, {
      upsert: false,
    });

  if (error || !data?.signedUrl) {
    return jsonError(500, error?.message ?? "Failed to create signed upload URL");
  }

  return jsonOk({
    bucket: bucketName,
    objectPath,
    signedUploadUrl: data.signedUrl,
    token: data.token ?? null,
    contentType,
  });
}
