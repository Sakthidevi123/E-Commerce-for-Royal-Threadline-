import { createClient } from "@supabase/supabase-js";

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL as string;
const supabaseAnonKey = import.meta.env.VITE_SUPABASE_ANON_KEY as string;

if (!supabaseUrl || !supabaseAnonKey) {
  // eslint-disable-next-line no-console
  console.warn(
    "[Royal Threadline] Missing VITE_SUPABASE_URL or VITE_SUPABASE_ANON_KEY. " +
      "Copy .env.example to .env and fill in your Supabase project credentials."
  );
}

// Note: we intentionally do NOT pass a strict `Database` generic here.
// This project ships its own hand-written types (see src/types/database.ts)
// that are used at the call site instead, which keeps query builder usage
// flexible across the joined/aliased shapes used throughout the app
// (e.g. `*, team:teams(*), images:product_images(*)`).
export const supabase = createClient(supabaseUrl ?? "", supabaseAnonKey ?? "", {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
  },
});
