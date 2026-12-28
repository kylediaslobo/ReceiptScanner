import { createClient } from "npm:@supabase/supabase-js@2";

// Deletes the signed-in user's account from inside the app: their photos, then the user itself.
// Their receipts go with the user (receipts.user_id is "on delete cascade").
// The App Store requires this of any app that lets people create accounts.

const BUCKET = "receipt-images";
const PAGE = 100;

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return json({ error: "Not signed in" }, 401);

  // Service role: needed to delete a user. It only ever acts on the user the token belongs to.
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  const { data: userData, error: userError } = await admin.auth.getUser(token);
  const user = userData?.user;
  if (userError || !user) return json({ error: "Not signed in" }, 401);

  // Photos live under {userId}/ in the bucket. Removing a page shifts the rest up, so keep reading the first page.
  for (;;) {
    const { data: files, error: listError } = await admin.storage.from(BUCKET).list(user.id, { limit: PAGE });
    if (listError) {
      console.error("Listing photos failed", listError);
      return json({ error: "Your photos couldn't be deleted. Try again." }, 500);
    }
    if (!files || files.length === 0) break;

    const { error: removeError } = await admin.storage.from(BUCKET).remove(files.map((f) => `${user.id}/${f.name}`));
    if (removeError) {
      console.error("Removing photos failed", removeError);
      return json({ error: "Your photos couldn't be deleted. Try again." }, 500);
    }
  }

  const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
  if (deleteError) {
    console.error("Deleting user failed", deleteError);
    return json({ error: "Your account couldn't be deleted. Try again." }, 500);
  }

  return json({ deleted: true });
});

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
