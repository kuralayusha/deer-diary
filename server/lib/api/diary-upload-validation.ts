const allowedKinds = new Set(["daily", "outfit", "food"] as const);
const allowedContentTypes = new Set([
  "image/jpeg",
  "image/jpg",
  "image/png",
  "image/webp",
]);
const allowedFileExtensions = new Set(["jpg", "jpeg", "png", "webp"]);

export type DiaryUploadKind = "daily" | "outfit" | "food";

export type DiaryUploadSignInput = {
  kind: DiaryUploadKind;
  contentType: string;
  fileExt: string;
  entryDate: string;
};

export function validateDiaryUploadSignInput(body: unknown): {
  ok: true;
  value: DiaryUploadSignInput;
} | { ok: false; error: string } {
  if (!body || typeof body !== "object") {
    return { ok: false, error: "Body must be an object" };
  }

  const raw = body as Record<string, unknown>;
  const kind = String(raw.kind ?? "").trim().toLowerCase() as DiaryUploadKind;
  const contentType = String(raw.contentType ?? raw.content_type ?? "")
    .trim()
    .toLowerCase();
  const fileExt = String(raw.fileExt ?? raw.file_ext ?? "").trim().toLowerCase();
  const entryDate = String(raw.entryDate ?? raw.entry_date ?? "").trim();

  if (!allowedKinds.has(kind)) {
    return { ok: false, error: "kind must be one of: daily, outfit, food" };
  }
  if (!allowedContentTypes.has(contentType)) {
    return { ok: false, error: "Unsupported contentType" };
  }
  if (!allowedFileExtensions.has(fileExt)) {
    return { ok: false, error: "Unsupported fileExt" };
  }
  if (!/^\d{4}-\d{2}-\d{2}$/.test(entryDate)) {
    return { ok: false, error: "entryDate must be in YYYY-MM-DD format" };
  }

  return {
    ok: true,
    value: { kind, contentType, fileExt, entryDate },
  };
}
