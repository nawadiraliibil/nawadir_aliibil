// توصيل Deno لدوال الدفع: عميل service_role والتحقق من جلسة المستخدم.
// معزول عن handler.ts ليبقى المنطق قابلًا للاختبار بلا Deno.
import { createClient } from "npm:@supabase/supabase-js@2";

import type { Rpc } from "./http.ts";

export function adminRpc(): Rpc {
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  return async (fn, args) => {
    const { data, error } = await admin.rpc(fn, args);
    return { data, error: error ? { message: error.message, details: error.details } : null };
  };
}

export async function authenticate(authorization: string): Promise<string | null> {
  const client = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await client.auth.getUser();
  return error || !data?.user ? null : data.user.id;
}
