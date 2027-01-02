import * as x509 from "npm:@peculiar/x509@1.12.3";
import { APPLE_ROOT_CA_G3, INTERMEDIATE_MARK, LEAF_MARK, verifyTransaction } from "./apple.ts";

// Run with: npx deno test --allow-read --allow-env supabase/functions/register-plan/
// Apple's private keys aren't ours to sign with, so the tests build a look-alike chain of three
// certificates under a made-up root, and check real Apple certificates separately.

/** Apple Worldwide Developer Relations Certification Authority G6, issued by Apple Root CA - G3. */
const APPLE_WWDR_G6 =
  "MIIDFjCCApygAwIBAgIUIsGhRwp0c2nvU4YSycafPTjzbNcwCgYIKoZIzj0EAwMwZzEbMBkGA1UEAwwSQXBwbGUgUm9vdCBDQSAtIEczMSYwJAYDVQQLDB1BcHBsZSBDZXJ0aWZpY2F0aW9uIEF1dGhvcml0eTETMBEGA1UECgwKQXBwbGUgSW5jLjELMAkGA1UEBhMCVVMwHhcNMjEwMzE3MjAzNzEwWhcNMzYwMzE5MDAwMDAwWjB1MUQwQgYDVQQDDDtBcHBsZSBXb3JsZHdpZGUgRGV2ZWxvcGVyIFJlbGF0aW9ucyBDZXJ0aWZpY2F0aW9uIEF1dGhvcml0eTELMAkGA1UECwwCRzYxEzARBgNVBAoMCkFwcGxlIEluYy4xCzAJBgNVBAYTAlVTMHYwEAYHKoZIzj0CAQYFK4EEACIDYgAEbsQKC94PrlWmZXnXgtxzdVJL8T0SGYngDRGpngn3N6PT8JMEb7FDi4bBmPhCnZ3/sq6PF/cGcKXWsL5vOteRhyJ45x3ASP7cOB+aao90fcpxSv/EZFbniAbNgZGhIhpIo4H6MIH3MBIGA1UdEwEB/wQIMAYBAf8CAQAwHwYDVR0jBBgwFoAUu7DeoVgziJqkipnevr3rr9rLJKswRgYIKwYBBQUHAQEEOjA4MDYGCCsGAQUFBzABhipodHRwOi8vb2NzcC5hcHBsZS5jb20vb2NzcDAzLWFwcGxlcm9vdGNhZzMwNwYDVR0fBDAwLjAsoCqgKIYmaHR0cDovL2NybC5hcHBsZS5jb20vYXBwbGVyb290Y2FnMy5jcmwwHQYDVR0OBBYEFD8vlCNR01DJmig97bB85c+lkGKZMA4GA1UdDwEB/wQEAwIBBjAQBgoqhkiG92NkBgIBBAIFADAKBggqhkjOPQQDAwNoADBlAjBAXhSq5IyKogMCPtw490BaB677CaEGJXufQB/EqZGd6CSjiCtOnuMTbXVXmxxcxfkCMQDTSPxarZXvNrkxU3TkUMI33yzvFVVRT4wxWJC994OsdcZ4+RGNsYDyR5gmdr0nDGg=";

function assert(condition: unknown, message: string) {
  if (!condition) throw new Error(message);
}

async function rejects(work: () => Promise<unknown>, message: string) {
  let threw = false;
  try {
    await work();
  } catch {
    threw = true;
  }
  assert(threw, message);
}

function base64(bytes: ArrayBuffer | Uint8Array): string {
  const view = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  let binary = "";
  for (const byte of view) binary += String.fromCharCode(byte);
  return btoa(binary);
}

function base64Url(bytes: ArrayBuffer | Uint8Array): string {
  return base64(bytes).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

const P384 = { name: "ECDSA", namedCurve: "P-384", hash: "SHA-384" };
const P256 = { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" };
const mark = (oid: string) => new x509.Extension(oid, false, new Uint8Array([5, 0]));

interface Chain {
  root: string;
  x5c: string[];
  leafKey: CryptoKey;
}

/** A root, an intermediate and a signing certificate shaped like Apple's. */
async function makeChain(options: { leafMark?: boolean; intermediateMark?: boolean; from?: Date; to?: Date } = {}): Promise<Chain> {
  const from = options.from ?? new Date(Date.now() - 86_400_000);
  const to = options.to ?? new Date(Date.now() + 86_400_000);
  const rootKeys = await crypto.subtle.generateKey(P384, true, ["sign", "verify"]);
  const intermediateKeys = await crypto.subtle.generateKey(P384, true, ["sign", "verify"]);
  const leafKeys = await crypto.subtle.generateKey(P256, true, ["sign", "verify"]);

  const root = await x509.X509CertificateGenerator.createSelfSigned({
    serialNumber: "01",
    name: "CN=Test Root",
    notBefore: from,
    notAfter: to,
    signingAlgorithm: P384,
    keys: rootKeys,
  });
  const intermediate = await x509.X509CertificateGenerator.create({
    serialNumber: "02",
    subject: "CN=Test Intermediate",
    issuer: root.subject,
    notBefore: from,
    notAfter: to,
    signingAlgorithm: P384,
    publicKey: intermediateKeys.publicKey,
    signingKey: rootKeys.privateKey,
    extensions: options.intermediateMark === false ? [] : [mark(INTERMEDIATE_MARK)],
  });
  const leaf = await x509.X509CertificateGenerator.create({
    serialNumber: "03",
    subject: "CN=Test Signer",
    issuer: intermediate.subject,
    notBefore: from,
    notAfter: to,
    signingAlgorithm: P384,
    publicKey: leafKeys.publicKey,
    signingKey: intermediateKeys.privateKey,
    extensions: options.leafMark === false ? [] : [mark(LEAF_MARK)],
  });
  const x5c = [leaf, intermediate, root].map((c) => base64(c.rawData));
  return { root: x5c[2], x5c, leafKey: leafKeys.privateKey };
}

async function sign(chain: Chain, payload: Record<string, unknown>, x5c = chain.x5c): Promise<string> {
  const head = base64Url(new TextEncoder().encode(JSON.stringify({ alg: "ES256", x5c })));
  const body = base64Url(new TextEncoder().encode(JSON.stringify(payload)));
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, chain.leafKey, new TextEncoder().encode(head + "." + body));
  return head + "." + body + "." + base64Url(signature);
}

const purchase = {
  bundleId: "com.kyled.sliphappens",
  productId: "com.kyled.sliphappens.yearly",
  originalTransactionId: "2000000000000001",
  environment: "Sandbox",
  expiresDate: Date.now() + 3_600_000,
  signedDate: Date.now(),
};

Deno.test("accepts a transaction signed under a trusted root", async () => {
  const chain = await makeChain();
  const transaction = await verifyTransaction(await sign(chain, purchase), [chain.root]);
  assert(transaction.originalTransactionId === "2000000000000001", "the transaction comes back as it was signed");
  assert(transaction.expiresDate === purchase.expiresDate, "with its expiry");
});

Deno.test("refuses a transaction changed after signing", async () => {
  const chain = await makeChain();
  const [head, , signature] = (await sign(chain, purchase)).split(".");
  const longer = base64Url(new TextEncoder().encode(JSON.stringify({ ...purchase, expiresDate: purchase.expiresDate + 1e12 })));
  await rejects(() => verifyTransaction([head, longer, signature].join("."), [chain.root]), "a changed expiry must not pass");
});

Deno.test("refuses a chain that doesn't end at the trusted root", async () => {
  const chain = await makeChain();
  const stranger = await makeChain();
  // Signed correctly, but under somebody else's root: what a forger can make at home.
  await rejects(async () => verifyTransaction(await sign(stranger, purchase), [chain.root]), "another root must not pass");
  await rejects(async () => verifyTransaction(await sign(stranger, purchase)), "and certainly not as Apple's");
  // The forger's certificates with the trusted root pasted on the end.
  const spliced = [stranger.x5c[0], stranger.x5c[1], chain.root];
  await rejects(async () => verifyTransaction(await sign(stranger, purchase, spliced), [chain.root]), "a spliced chain must not pass");
});

Deno.test("refuses certificates without Apple's marks", async () => {
  const noLeafMark = await makeChain({ leafMark: false });
  await rejects(async () => verifyTransaction(await sign(noLeafMark, purchase), [noLeafMark.root]), "the signer needs its mark");
  const noIntermediateMark = await makeChain({ intermediateMark: false });
  await rejects(async () => verifyTransaction(await sign(noIntermediateMark, purchase), [noIntermediateMark.root]), "the intermediate needs its mark");
});

Deno.test("refuses certificates that had expired when the transaction was signed", async () => {
  const old = await makeChain({ from: new Date(Date.now() - 3 * 86_400_000), to: new Date(Date.now() - 2 * 86_400_000) });
  await rejects(async () => verifyTransaction(await sign(old, purchase), [old.root]), "expired certificates must not pass");
});

Deno.test("refuses things that aren't signed transactions", async () => {
  const chain = await makeChain();
  await rejects(() => verifyTransaction("", [chain.root]), "empty");
  await rejects(() => verifyTransaction("a.b.c", [chain.root]), "nonsense");
  const unsigned = base64Url(new TextEncoder().encode(JSON.stringify({ alg: "none" }))) + "." +
    base64Url(new TextEncoder().encode(JSON.stringify(purchase))) + ".";
  await rejects(() => verifyTransaction(unsigned, [chain.root]), "unsigned");
});

Deno.test("Apple's real intermediate chains to the pinned Apple root", async () => {
  const root = new x509.X509Certificate(APPLE_ROOT_CA_G3);
  const intermediate = new x509.X509Certificate(APPLE_WWDR_G6);
  assert(root.subject.includes("Apple Root CA - G3"), "the pinned root is Apple Root CA - G3");
  assert(await root.verify({ publicKey: root }), "the root signs itself");
  assert(await intermediate.verify({ publicKey: root }), "Apple's G6 intermediate is signed by the pinned root");
  assert(intermediate.getExtension(INTERMEDIATE_MARK) !== null, "and carries the intermediate mark");
});
