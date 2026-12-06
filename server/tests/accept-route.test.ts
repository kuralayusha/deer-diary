import type { PGlite } from "@electric-sql/pglite";
import { beforeAll, describe, expect, it, vi } from "vitest";

import { A, B, C, createDb } from "./db";

const state = vi.hoisted(() => ({ db: null as unknown, userId: "" }));

vi.mock("@/lib/supabase/server", async (original) => ({
  ...(await original<typeof import("@/lib/supabase/server")>()),
  getAuthContext: async () => ({ ok: true, ctx: { user: { id: state.userId } } }),
}));

// The route's rpc call runs the real SQL function.
vi.mock("@/lib/supabase/admin", () => ({
  createServiceRoleClient: () => ({
    rpc: async (_name: string, args: { p_code: string; p_accepter: string; p_replace: boolean }) => {
      const { rows } = await (state.db as PGlite).query<{ r: unknown }>(
        "select accept_pair_invite($1, $2, $3) as r",
        [args.p_code, args.p_accepter, args.p_replace],
      );
      return { data: rows[0].r, error: null };
    },
  }),
}));

const { POST } = await import("@/app/api/pair-invites/accept/route");

async function call(userId: string, body: unknown) {
  state.userId = userId;
  const response = await POST(
    new Request("http://test/api", { method: "POST", body: JSON.stringify(body) }),
  );
  return { status: response.status, json: await response.json() };
}

describe("POST /api/pair-invites/accept", () => {
  beforeAll(async () => {
    const db = await createDb();
    await db.exec(`insert into pair_invites(invite_code, inviter_user_id, status)
                   values ('AAAA', '${A}', 'pending'), ('CCCC', '${C}', 'pending')`);
    state.db = db;
  });

  it("keeps the status codes and bodies the app relies on", async () => {
    expect((await call(B, {})).status).toBe(400);
    expect((await call(B, { invite_code: "NOPE" })).status).toBe(404);

    const ok = await call(B, { invite_code: " AAAA " });
    expect(ok.status).toBe(200);
    expect(ok.json.pair.inviter_user_id).toBe(A);
    expect(ok.json.pair_invite.accepted_by_user_id).toBe(B);

    const confirm = await call(B, { invite_code: "CCCC" });
    expect(confirm.status).toBe(428);
    expect(confirm.json).toEqual({
      error: "confirmation_required",
      details: { code: "confirmation_required", invitee_has_active_pair: true },
    });
  });
});
