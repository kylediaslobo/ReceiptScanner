import { createClient } from "npm:@supabase/supabase-js@2";

// Nightly housekeeping, triggered by pg_cron (see migration 20261028000001).
// Deletes the photos that expired_receipt_images() lists. Since migration 20261229000000 those
// are only photos no receipt points to, once a week old: nothing a person saved is deleted here.

const BUCKET = "receipt-images";
const BATCH = 100;
// A ceiling on one run, so a fault can't make it loop for ever. 50 batches is 5,000 photos a night.
const MAX_BATCHES = 50;

Deno.serve(async (req) => {
  // Service role: needs to see and delete every user's photos, and clear image_path on their receipts.
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  // The caller must show the secret that lives in Vault. The database compares it, so the real
  // value never leaves the database.
  const candidate = req.headers.get("x-cleanup-secret") ?? "";
  const { data: allowed, error: secretError } = await admin.rpc("is_cleanup_secret", { candidate });
  if (secretError) console.error("is_cleanup_secret failed", secretError);
  if (allowed !== true) return json({ error: "Forbidden" }, 403);

  let deleted = 0;
  for (let round = 0; round < MAX_BATCHES; round++) {
    const { data, error } = await admin.rpc("expired_receipt_images", { batch: BATCH });
    if (error) {
      console.error("expired_receipt_images failed", error);
      return json({ error: error.message, deleted }, 500);
    }

    const names = (data as { name: string }[]).map((row) => row.name);
    if (names.length === 0) break;

    const { error: removeError } = await admin.storage.from(BUCKET).remove(names);
    if (removeError) {
      console.error("Storage remove failed", removeError);
      return json({ error: removeError.message, deleted }, 500);
    }

    const { error: updateError } = await admin
      .from("receipts")
      .update({ image_path: null })
      .in("image_path", names);
    if (updateError) console.error("Clearing image_path failed", updateError);

    deleted += names.length;
    if (names.length < BATCH) break;
  }

  console.log(`Deleted ${deleted} receipt photo(s)`);
  return json({ deleted });
});

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
