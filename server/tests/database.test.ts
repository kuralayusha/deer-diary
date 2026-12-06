import type { PGlite } from "@electric-sql/pglite";
import { beforeEach, describe, expect, it } from "vitest";

import { A, B, C, D, asUser, createDb, readSql } from "./db";

let db: PGlite;
beforeEach(async () => {
  db = await createDb();
});

const invite = (code: string, inviter: string, extra = "null") =>
  db.exec(`insert into pair_invites(invite_code, inviter_user_id, status, expires_at)
           values ('${code}', '${inviter}', 'pending', ${extra})`);

type Result = { error?: string; pair?: { id: string } };
async function accept(code: string, user: string, replace = false): Promise<Result> {
  const { rows } = await db.query<{ r: Result }>(
    "select accept_pair_invite($1, $2, $3) as r",
    [code, user, replace],
  );
  return rows[0].r;
}

const count = async (table: string) =>
  (await db.query<{ n: number }>(`select count(*)::int as n from ${table}`)).rows[0].n;

describe("accept_pair_invite", () => {
  it("creates the pair, its settings and closes both invites", async () => {
    await invite("AAAA", A);
    await invite("BBBB", B);
    expect((await accept("AAAA", B)).pair?.id).toBeDefined();
    expect(await count("pairs")).toBe(1);
    expect(await count("diary_settings")).toBe(1);
    const { rows } = await db.query("select invite_code, status from pair_invites order by invite_code");
    expect(rows).toEqual([
      { invite_code: "AAAA", status: "accepted" },
      { invite_code: "BBBB", status: "revoked" },
    ]);
  });

  it("rejects bad invites without writing anything", async () => {
    await invite("AAAA", A);
    await invite("OLD1", C, "now() - interval '1 day'");
    expect((await accept("NOPE", B)).error).toBe("not_found");
    expect((await accept("AAAA", A)).error).toBe("own_invite");
    expect((await accept("OLD1", B)).error).toBe("expired");
    expect(await count("pairs")).toBe(0);
  });

  it("cannot be used twice", async () => {
    await invite("AAAA", A);
    await accept("AAAA", B);
    expect((await accept("AAAA", C)).error).toBe("not_pending");
  });

  it("refuses an inviter who is already paired", async () => {
    await invite("AAAA", A);
    await invite("CCCC", C);
    await accept("AAAA", B);
    await db.exec(`update pair_invites set status = 'pending' where invite_code = 'AAAA'`);
    expect((await accept("AAAA", D)).error).toBe("inviter_paired");
  });

  it("replaces the old pair only after confirmation", async () => {
    await invite("AAAA", A);
    await invite("CCCC", C);
    const first = await accept("AAAA", B);
    expect((await accept("CCCC", B)).error).toBe("confirmation_required");
    expect(await count("pairs")).toBe(1);
    const second = await accept("CCCC", B, true);
    expect(second.pair?.id).not.toBe(first.pair?.id);
    expect(await count("pairs")).toBe(1);
  });

  it("keeps the old pair if creating the new one fails", async () => {
    await invite("AAAA", A);
    await invite("CCCC", C);
    const first = await accept("AAAA", B);
    await db.exec("alter table diary_settings add constraint boom check (false) not valid");
    await expect(accept("CCCC", B, true)).rejects.toThrow(/boom/);
    const { rows } = await db.query("select id from pairs");
    expect(rows).toEqual([{ id: first.pair?.id }]);
  });

  it("is not callable by signed-in clients", async () => {
    await invite("AAAA", A);
    await expect(asUser(db, C, `select accept_pair_invite('AAAA', '${B}', false)`))
      .rejects.toThrow(/permission denied/);
  });
});

describe("row level security", () => {
  const pairId = "10000000-0000-0000-0000-000000000001";
  const entries = "select * from diary_entries";

  beforeEach(async () => {
    await db.exec(`
      insert into pairs(id, user_a_id, user_b_id, status) values ('${pairId}', '${A}', '${B}', 'active');
      insert into diary_entries(pair_id, entry_date, author_user_id) values ('${pairId}', '2026-01-01', '${B}');
      insert into storage.objects(bucket_id, name)
        values ('diary-media', 'pairs/${pairId}/users/${B}/2026-01-01/daily-x.jpg');
    `);
  });

  it("hides the partner's entry until you have written yours", async () => {
    expect(await asUser(db, A, entries)).toHaveLength(0);
    await asUser(db, A, `insert into diary_entries(pair_id, entry_date, author_user_id)
                         values ('${pairId}', '2026-01-01', '${A}') returning *`);
    expect(await asUser(db, A, entries)).toHaveLength(2);
  });

  it("shows nothing to outsiders", async () => {
    expect(await asUser(db, C, entries)).toHaveLength(0);
  });

  it("limits storage reads to your own folder", async () => {
    expect(await asUser(db, A, "select * from storage.objects")).toHaveLength(0);
    expect(await asUser(db, B, "select * from storage.objects")).toHaveLength(1);
  });

  it("does not let clients write invites directly", async () => {
    await expect(asUser(db, A, `insert into pair_invites(invite_code, inviter_user_id, status)
                                values ('ZZZZ', '${A}', 'pending')`))
      .rejects.toThrow(/row-level security/);
  });
});

describe("migrations", () => {
  it("can be applied on top of the current schema, twice", async () => {
    for (let i = 0; i < 2; i++) {
      for (const file of ["001_remove_spotify", "002_security_fixes", "003_accept_pair_invite"]) {
        await db.exec(readSql(`migrations/${file}.sql`));
      }
    }
  });
});
