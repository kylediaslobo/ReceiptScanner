import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyTransaction } from "./apple.ts";

// Tells the server that the signed-in account has the yearly plan. The app sends the signed
// transaction StoreKit holds for the Apple ID; nothing is taken on trust: the signature is
// checked against Apple's root certificate before the plan is written down. The database then
// serves an account only while a plan recorded here is running (see public.has_access()).

const BUNDLE_ID = "com.kyled.sliphappens";
const PRODUCT_ID = "com.kyled.sliphappens.yearly";

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return json({ error: "Not signed in" }, 401);

  // Service role: the plans table can't be written by users. It only ever records a plan
  // against the user the token belongs to.
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: userData, error: userError } = await admin.auth.getUser(token);
  const user = userData?.user;
  if (userError || !user) return json({ error: "Not signed in" }, 401);

  let signed: unknown;
  try {
    signed = (await req.json())?.transaction;
  } catch {
    signed = null;
  }
  if (typeof signed !== "string" || signed.length > 20_000) return json({ error: "Send the signed transaction" }, 400);

  let transaction;
  try {
    transaction = await verifyTransaction(signed);
  } catch (problem) {
    console.error("Transaction refused", problem instanceof Error ? problem.message : problem);
    return json({ error: "The App Store purchase couldn't be verified." }, 400);
  }

  const { bundleId, productId, originalTransactionId, expiresDate, revocationDate, environment } = transaction;
  if (bundleId !== BUNDLE_ID || productId !== PRODUCT_ID) {
    return json({ error: "That purchase is for something else." }, 400);
  }
  if (typeof originalTransactionId !== "string" || typeof expiresDate !== "number") {
    return json({ error: "That purchase isn't a subscription." }, 400);
  }

  const expiresAt = new Date(expiresDate);
  const revokedAt = typeof revocationDate === "number" ? new Date(revocationDate) : null;
  const { error: writeError } = await admin.rpc("record_plan", {
    p_user: user.id,
    p_original_transaction: originalTransactionId,
    p_product: productId,
    p_environment: typeof environment === "string" ? environment : "",
    p_expires: expiresAt.toISOString(),
    p_revoked: revokedAt?.toISOString() ?? null,
  });
  if (writeError) {
    console.error("Recording the plan failed", writeError);
    return json({ error: "Your plan couldn't be recorded. Try again." }, 500);
  }

  return json({ active: revokedAt === null && expiresAt.getTime() > Date.now(), expires_at: expiresAt.toISOString() });
});

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
