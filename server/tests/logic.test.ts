import { describe, expect, it } from "vitest";

import { buildDiaryTimeline } from "@/lib/api/build-diary-timeline";
import { isEntryDate, validatePhotoUrls } from "@/lib/api/diary-entry-validation";
import { isOwnMediaPath } from "@/lib/api/diary-media";
import { generateInviteCode } from "@/lib/api/invite-code";
import { computePairDashboard, type DiaryEntryDashboardRow } from "@/lib/dashboard/computePairDashboard";

const now = new Date("2026-03-10T12:00:00Z");

function entry(author: string, date: string, mood: number, photos = 0): DiaryEntryDashboardRow {
  return {
    entry_date: date,
    author_user_id: author,
    mood_stressed_relaxed: mood,
    mood_sad_happy: mood,
    mood_tired_energetic: mood,
    photo_daily_urls: Array.from({ length: photos }, (_, i) => `p${i}`),
    photo_food_urls: [],
    photo_outfit_urls: [],
    submitted_at: `${date}T10:00:00Z`,
  };
}

const dashboard = (viewer: string, entries: DiaryEntryDashboardRow[]) =>
  computePairDashboard({ entries, userAId: "a", userBId: "b", viewerUserId: viewer, defaultTimezone: "UTC", now });

describe("dashboard", () => {
  const onlyPartner = [entry("b", "2026-03-10", 9, 3)];

  it("does not reveal a locked partner entry through trends or photo counts", () => {
    const view = dashboard("a", onlyPartner);
    expect(view.mood_trends.sad_happy.current_period_avg).toBeNull();
    expect(view.mood_trends.sad_happy.weekly_series.every((w) => w.value === null)).toBe(true);
    expect(view.this_month.photos_count).toBe(0);
    expect(view.this_month.entries_count).toBe(1);
  });

  it("shows the author their own values", () => {
    const view = dashboard("b", onlyPartner);
    expect(view.mood_trends.sad_happy.current_period_avg).toBe(9);
    expect(view.this_month.photos_count).toBe(3);
  });

  it("includes the partner once you have written for that date", () => {
    const view = dashboard("a", [...onlyPartner, entry("a", "2026-03-10", 3, 1)]);
    expect(view.mood_trends.sad_happy.current_period_avg).toBe(6);
    expect(view.this_month.photos_count).toBe(4);
    expect(view.current_streak).toEqual({ days: 1, includes_today: true });
  });
});

describe("timeline", () => {
  const input = {
    pairCreatedAt: "2026-03-01T00:00:00Z",
    userAId: "a",
    userBId: "b",
    viewerUserId: "a",
    entries: [{ entry_date: "2026-03-10", author_user_id: "b", submitted_at: "2026-03-10T10:00:00Z" }],
    now,
  };

  it("locks partner content until you write, and collapses quiet stretches", () => {
    const segments = buildDiaryTimeline(input);
    expect(segments[0]).toMatchObject({ date: "2026-03-10", can_view_partner_content: false });
    expect(segments.some((s) => s.kind === "gap_collapsed")).toBe(true);
  });

  it("survives an invalid time zone", () => {
    expect(() => buildDiaryTimeline({ ...input, viewerIanaTimezone: "Not/AZone" })).not.toThrow();
  });
});

describe("input validation", () => {
  const good = "diary-media/pairs/p1/users/u1/2026-01-01/daily-ab12.jpg";

  it("accepts only your own uploads in this pair", () => {
    expect(isOwnMediaPath(good, "p1", "u1")).toBe(true);
    expect(isOwnMediaPath(good, "p2", "u1")).toBe(false);
    expect(isOwnMediaPath(good, "p1", "u2")).toBe(false);
    expect(isOwnMediaPath("diary-media/pairs/p1/users/u1/../x.jpg", "p1", "u1")).toBe(false);
    expect(validatePhotoUrls("photo_daily_urls", ["https://example.com/x.jpg"], "p1", "u1")).not.toBeNull();
  });

  it("checks entry dates", () => {
    expect(isEntryDate("2026-02-28")).toBe(true);
    expect(isEntryDate("2026-02-30")).toBe(false);
    expect(isEntryDate("yesterday")).toBe(false);
  });

  it("generates random, readable invite codes", () => {
    const codes = new Set(Array.from({ length: 200 }, () => generateInviteCode()));
    expect(codes.size).toBe(200);
    for (const code of codes) expect(code).toMatch(/^[A-HJ-NP-Z2-9]{8}$/);
  });
});
