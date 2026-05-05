import type { SupabaseClient } from "@supabase/supabase-js";
import { createServiceRoleClient } from "@/lib/supabase/admin";

export type PairRow = {
  id: string;
  user_a_id: string;
  user_b_id: string;
  inviter_user_id: string | null;
  status: string;
  created_at: string;
  updated_at: string;
};

/** Ensures `userId` is a member of the pair; returns the pair row or null. */
export async function getPairForMember(
  supabase: SupabaseClient,
  pairId: string,
  userId: string,
): Promise<PairRow | null> {
  const queryPair = async (client: SupabaseClient): Promise<PairRow | null> => {
    const { data, error } = await client
      .from("pairs")
      .select("*")
      .eq("id", pairId)
      .maybeSingle();
    if (error || !data) return null;
    return data as PairRow;
  };

  let row = await queryPair(supabase);
  if (!row) {
    // Some environments enable RLS on `pairs` without member SELECT policy yet.
    // Fallback to service role for membership verification to avoid false 404s.
    row = await queryPair(createServiceRoleClient());
  }
  if (!row) return null;

  if (row.user_a_id !== userId && row.user_b_id !== userId) return null;
  return row;
}
