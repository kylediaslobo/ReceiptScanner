import * as x509 from "npm:@peculiar/x509@1.12.3";

// Checks a StoreKit "signed transaction" (a JWS) the way Apple documents it: the three
// certificates in its header must chain to Apple's root, carry Apple's marks for App Store
// receipts, and the first of them must have signed the transaction.

/** Apple Root CA - G3, from https://www.apple.com/certificateauthority/ (valid until 2039).
 *  SHA-256 63:34:3A:BF:B8:9A:6A:03:EB:B5:7E:9B:3F:5F:A7:BE:7C:4F:5C:75:6F:30:17:B3:A8:C4:88:C3:65:3E:91:79 */
export const APPLE_ROOT_CA_G3 =
  "MIICQzCCAcmgAwIBAgIILcX8iNLFS5UwCgYIKoZIzj0EAwMwZzEbMBkGA1UEAwwSQXBwbGUgUm9vdCBDQSAtIEczMSYwJAYDVQQLDB1BcHBsZSBDZXJ0aWZpY2F0aW9uIEF1dGhvcml0eTETMBEGA1UECgwKQXBwbGUgSW5jLjELMAkGA1UEBhMCVVMwHhcNMTQwNDMwMTgxOTA2WhcNMzkwNDMwMTgxOTA2WjBnMRswGQYDVQQDDBJBcHBsZSBSb290IENBIC0gRzMxJjAkBgNVBAsMHUFwcGxlIENlcnRpZmljYXRpb24gQXV0aG9yaXR5MRMwEQYDVQQKDApBcHBsZSBJbmMuMQswCQYDVQQGEwJVUzB2MBAGByqGSM49AgEGBSuBBAAiA2IABJjpLz1AcqTtkyJygRMc3RCV8cWjTnHcFBbZDuWmBSp3ZHtfTjjTuxxEtX/1H7YyYl3J6YRbTzBPEVoA/VhYDKX1DyxNB0cTddqXl5dvMVztK517IDvYuVTZXpmkOlEKMaNCMEAwHQYDVR0OBBYEFLuw3qFYM4iapIqZ3r6966/ayySrMA8GA1UdEwEB/wQFMAMBAf8wDgYDVR0PAQH/BAQDAgEGMAoGCCqGSM49BAMDA2gAMGUCMQCD6cHEFl4aXTQY2e3v9GwOAEZLuN+yRhHFD/3meoyhpmvOwgPUnPWTxnS4at+qIxUCMG1mihDK1A3UT82NQz60imOlM27jbdoXt2QfyFMm+YhidDkLF1vLUagM6BgD56KyKA==";

/** Present on the certificate that signs App Store receipts. */
export const LEAF_MARK = "1.2.840.113635.100.6.11.1";
/** Present on Apple's Worldwide Developer Relations intermediate certificates. */
export const INTERMEDIATE_MARK = "1.2.840.113635.100.6.2.1";

/** The fields of a transaction this app reads. Apple sends more. */
export interface Transaction {
  bundleId?: string;
  productId?: string;
  originalTransactionId?: string;
  transactionId?: string;
  environment?: string;
  expiresDate?: number;
  revocationDate?: number;
  signedDate?: number;
}

/** The transaction inside `jws`, once everything about its signature has checked out. Throws otherwise. */
export async function verifyTransaction(jws: string, trustedRoots: string[] = [APPLE_ROOT_CA_G3]): Promise<Transaction> {
  const parts = jws.split(".");
  if (parts.length !== 3) throw new Error("Not a signed transaction");

  const header = JSON.parse(text(fromBase64Url(parts[0])));
  const chain: unknown = header.x5c;
  if (header.alg !== "ES256" || !Array.isArray(chain) || chain.length !== 3 || !chain.every((c) => typeof c === "string")) {
    throw new Error("Unexpected signature header");
  }
  const [leaf, intermediate, root] = (chain as string[]).map((c) => new x509.X509Certificate(c));

  // The last certificate has to be Apple's root itself, byte for byte.
  const rootBytes = new Uint8Array(root.rawData);
  if (!trustedRoots.some((trusted) => same(fromBase64(trusted), rootBytes))) {
    throw new Error("Not signed under Apple's root certificate");
  }
  if (!leaf.getExtension(LEAF_MARK) || !intermediate.getExtension(INTERMEDIATE_MARK)) {
    throw new Error("Not signed by the App Store's certificates");
  }

  const payload = JSON.parse(text(fromBase64Url(parts[1]))) as Transaction;
  // StoreKit signs a transaction afresh each time the app reads it, so the certificates must
  // have been valid at that moment.
  const at = new Date(typeof payload.signedDate === "number" ? payload.signedDate : Date.now());

  const links = [
    await root.verify({ publicKey: root, date: at }),
    await intermediate.verify({ publicKey: root, date: at }),
    await leaf.verify({ publicKey: intermediate, date: at }),
  ];
  if (links.some((ok) => !ok)) throw new Error("The certificate chain doesn't hold");

  const key = await leaf.publicKey.export({ name: "ECDSA", namedCurve: "P-256" }, ["verify"]);
  const signed = new TextEncoder().encode(parts[0] + "." + parts[1]);
  const signature = fromBase64Url(parts[2]) as unknown as BufferSource;
  const genuine = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, signature, signed);
  if (!genuine) throw new Error("The signature doesn't match");

  return payload;
}

export function fromBase64(value: string): Uint8Array {
  const binary = atob(value.replace(/\s+/g, ""));
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

export function fromBase64Url(value: string): Uint8Array {
  const padded = value.replace(/-/g, "+").replace(/_/g, "/");
  return fromBase64(padded + "=".repeat((4 - (padded.length % 4)) % 4));
}

function text(bytes: Uint8Array): string {
  return new TextDecoder().decode(bytes);
}

function same(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let difference = 0;
  for (let i = 0; i < a.length; i++) difference |= a[i] ^ b[i];
  return difference === 0;
}
