import { readdirSync, readFileSync } from "node:fs";
import { PGlite } from "@electric-sql/pglite";

const SQL_DIR = new URL("../sql/", import.meta.url);
export const readSql = (name: string) => readFileSync(new URL(name, SQL_DIR), "utf8");

export const A = "00000000-0000-0000-0000-00000000000a";
export const B = "00000000-0000-0000-0000-00000000000b";
export const C = "00000000-0000-0000-0000-00000000000c";
export const D = "00000000-0000-0000-0000-00000000000d";

let template: Promise<PGlite> | undefined;

/** A fresh copy of the database; the schema is only applied once per test file. */
export async function createDb(): Promise<PGlite> {
  template ??= buildDb();
  return (await (await template).clone()) as PGlite;
}

/** In-memory Postgres with the real schema and a minimal stand-in for Supabase's auth and storage. */
async function buildDb(): Promise<PGlite> {
  const db = new PGlite();
  await db.exec(`
    create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth; create schema storage;
    create table auth.users(id uuid primary key, email text, email_confirmed_at timestamptz,
      raw_user_meta_data jsonb, raw_app_meta_data jsonb);
    create table auth.identities(id uuid default gen_random_uuid(), user_id uuid, provider text,
      identity_data jsonb, created_at timestamptz default now());
    create function auth.uid() returns uuid language sql stable
      as $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
    create table storage.buckets(id text primary key, name text, public boolean,
      file_size_limit bigint, allowed_mime_types text[]);
    create table storage.objects(id serial, bucket_id text, name text);
    alter table storage.objects enable row level security;
    grant usage on schema public, auth, storage to anon, authenticated, service_role;
    -- Supabase's default privileges, so that revokes in the schema are really exercised.
    alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
    alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
  `);
  const files = readdirSync(SQL_DIR)
    .filter((f) => /^\d\d_.*\.sql$/.test(f) && !f.startsWith("99"))
    .sort();
  for (const file of files) await db.exec(readSql(file));
  await db.exec("grant all on storage.objects to authenticated");
  for (const id of [A, B, C, D]) {
    await db.exec(`insert into auth.users(id, email) values ('${id}', 'user@example.com')`);
  }
  return db;
}

/** Run one query the way a signed-in client would, with row level security applied. */
export async function asUser(db: PGlite, userId: string, sql: string) {
  await db.exec(`set test.uid = '${userId}'; set role authenticated`);
  try {
    return (await db.query(sql)).rows;
  } finally {
    await db.exec("reset role; reset test.uid");
  }
}
