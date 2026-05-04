import type { SupabaseClient } from "@supabase/supabase-js";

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
  const { data, error } = await supabase
    .from("pairs")
    .select("*")
    .eq("id", pairId)
    .maybeSingle();

  if (error || !data) return null;
  const row = data as PairRow;
  if (row.user_a_id !== userId && row.user_b_id !== userId) return null;
  return row;
}
