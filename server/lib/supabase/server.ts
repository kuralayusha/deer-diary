import { createClient } from "@supabase/supabase-js";
import type { User } from "@supabase/supabase-js";

function requireEnv(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`Missing environment variable: ${name}`);
  return v;
}

/** Supabase client scoped to the caller's JWT (RLS-friendly when policies exist). */
export function createUserSupabase(accessToken: string) {
  return createClient(
    requireEnv("NEXT_PUBLIC_SUPABASE_URL"),
    requireEnv("NEXT_PUBLIC_SUPABASE_ANON_KEY"),
    {
      global: {
        headers: { Authorization: `Bearer ${accessToken}` },
      },
      auth: {
        persistSession: false,
        autoRefreshToken: false,
      },
    },
  );
}

export type AuthContext = {
  user: User;
  supabase: ReturnType<typeof createUserSupabase>;
  accessToken: string;
};

export async function getAuthContext(request: Request): Promise<
  | { ok: true; ctx: AuthContext }
  | { ok: false; status: number; message: string }
> {
  const header = request.headers.get("authorization");
  const token =
    header?.startsWith("Bearer ") ? header.slice(7).trim() : null;
  if (!token) {
    return { ok: false, status: 401, message: "Missing Authorization bearer token" };
  }

  const supabase = createUserSupabase(token);
  const {
    data: { user },
    error,
  } = await supabase.auth.getUser();

  if (error || !user) {
    return {
      ok: false,
      status: 401,
      message: error?.message ?? "Invalid or expired token",
    };
  }

  return { ok: true, ctx: { user, supabase, accessToken: token } };
}

export function jsonError(status: number, message: string, details?: unknown) {
  return Response.json(
    { error: message, ...(details !== undefined ? { details } : {}) },
    { status },
  );
}

export function jsonOk<T>(body: T, init?: ResponseInit) {
  return Response.json(body, { status: init?.status ?? 200, ...init });
}
