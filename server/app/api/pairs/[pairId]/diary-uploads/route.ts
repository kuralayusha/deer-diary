import { randomUUID } from "crypto";

import sharp from "sharp";

import { getPairForMember } from "@/lib/api/pair-access";
import { createServiceRoleClient } from "@/lib/supabase/admin";
import { getAuthContext, jsonError, jsonOk } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const bucketName = process.env.SUPABASE_DIARY_MEDIA_BUCKET ?? "diary-media";
const allowedKinds = new Set(["daily", "outfit", "food"]);

export async function POST(
  request: Request,
  context: { params: Promise<{ pairId: string }> },
) {
  const requestStartedAt = Date.now();
  const declaredContentLength = request.headers.get("content-length");
  const auth = await getAuthContext(request);
  if (!auth.ok) return jsonError(auth.status, auth.message);

  const { pairId } = await context.params;
  const pair = await getPairForMember(auth.ctx.supabase, pairId, auth.ctx.user.id);
  if (!pair) return jsonError(404, "Pair not found or access denied");

  let formData: FormData;
  try {
    formData = await request.formData();
  } catch {
    return jsonError(400, "Invalid multipart form data");
  }

  const kind = String(formData.get("kind") ?? "").trim().toLowerCase();
  const entryDate = String(formData.get("entryDate") ?? "").trim();
  const file = formData.get("file");

  if (!allowedKinds.has(kind)) {
    return jsonError(400, "kind must be one of: daily, outfit, food");
  }
  if (!/^\d{4}-\d{2}-\d{2}$/.test(entryDate)) {
    return jsonError(400, "entryDate must be in YYYY-MM-DD format");
  }
  if (!(file instanceof File)) {
    return jsonError(400, "file is required");
  }
  if (!file.type.startsWith("image/")) {
    return jsonError(400, "Only image files are supported");
  }

  try {
    const inputBuffer = Buffer.from(await file.arrayBuffer());
    console.info("[diary-upload] received", {
      pairId,
      userId: auth.ctx.user.id,
      kind,
      entryDate,
      declaredContentLength: declaredContentLength ?? "unknown",
      fileName: file.name,
      inputContentType: file.type || "unknown",
      inputBytes: inputBuffer.byteLength,
    });

    const outputBuffer = await sharp(inputBuffer)
      .rotate()
      .resize({ width: 1600, height: 1600, fit: "inside", withoutEnlargement: true })
      .jpeg({ quality: 68, mozjpeg: true })
      .toBuffer();

    console.info("[diary-upload] compressed", {
      pairId,
      userId: auth.ctx.user.id,
      kind,
      inputBytes: inputBuffer.byteLength,
      outputBytes: outputBuffer.byteLength,
      compressionRatio: Number((outputBuffer.byteLength / inputBuffer.byteLength).toFixed(4)),
    });

    const objectPath = `pairs/${pairId}/users/${auth.ctx.user.id}/${entryDate}/${kind}-${randomUUID()}.jpg`;
    const admin = createServiceRoleClient();
    const { error } = await admin.storage.from(bucketName).upload(objectPath, outputBuffer, {
      contentType: "image/jpeg",
      upsert: false,
    });

    if (error) {
      console.error("[diary-upload] storage upload failed", {
        pairId,
        userId: auth.ctx.user.id,
        kind,
        objectPath,
        message: error.message,
      });
      return jsonError(500, error.message);
    }

    console.info("[diary-upload] completed", {
      pairId,
      userId: auth.ctx.user.id,
      kind,
      objectPath,
      elapsedMs: Date.now() - requestStartedAt,
    });

    return jsonOk({
      bucket: bucketName,
      objectPath,
      contentType: "image/jpeg",
      sizeBytes: outputBuffer.byteLength,
    });
  } catch {
    return jsonError(500, "Failed to process/upload image");
  }
}
