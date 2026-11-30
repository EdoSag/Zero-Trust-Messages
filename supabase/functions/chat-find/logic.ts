// The parts of chat-find that need no network, kept apart so they can be
// tested on their own (logic_test.mjs runs them under Node).

/** A number in E.164 (`+` and 8 to 15 digits), spaces and dashes dropped. */
export function e164(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const n = raw.replace(/[\s()\-.]/g, '');
  return /^\+[1-9][0-9]{7,14}$/.test(n) ? n : null;
}

/** Whether codes may be sent to [number] ([prefixes]: "+972,+44"). */
export function allowed(number: string, prefixes: string): boolean {
  return prefixes
    .split(',')
    .map((p) => p.trim())
    .filter((p) => /^\+[0-9]{1,4}$/.test(p))
    .some((p) => number.startsWith(p));
}

/** A one-time code as Twilio sends it. */
export function code(raw: unknown): string | null {
  return typeof raw === 'string' && /^[0-9]{4,10}$/.test(raw) ? raw : null;
}

/** base64 or base64url, with or without padding. */
export function fromBase64(s: string): Uint8Array | null {
  if (!/^[A-Za-z0-9+/_-]+={0,2}$/.test(s)) return null;
  const b64 = s.replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '');
  if (b64.length % 4 === 1) return null;
  try {
    const bin = atob(b64 + '==='.slice((b64.length + 3) % 4));
    return Uint8Array.from(bin, (c) => c.charCodeAt(0));
  } catch {
    return null;
  }
}

export function toBase64(bytes: Uint8Array): string {
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function toHex(bytes: Uint8Array): string {
  return Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

/** Postgres bytea as PostgREST passes it: `\x` and hex. */
export function bytea(bytes: Uint8Array): string {
  return '\\x' + toHex(bytes);
}

export async function sha256(text: string): Promise<Uint8Array> {
  return new Uint8Array(
    await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)),
  );
}

/** HMAC-SHA256 with the pepper: what the table keeps for a number. */
export async function peppered(pepper: string, hash: Uint8Array): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(pepper),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  return new Uint8Array(await crypto.subtle.sign('HMAC', key, hash));
}

/**
 * The lookup's input: base64 SHA-256 hashes of numbers, 1 to [max], each
 * 32 bytes, no repeats. Null when any is not one.
 */
export function hashes(raw: unknown, max: number): { text: string; bytes: Uint8Array }[] | null {
  if (!Array.isArray(raw) || raw.length < 1 || raw.length > max) return null;
  const seen = new Set<string>();
  const out: { text: string; bytes: Uint8Array }[] = [];
  for (const item of raw) {
    if (typeof item !== 'string') return null;
    const bytes = fromBase64(item);
    if (bytes === null || bytes.length !== 32) return null;
    const key = toHex(bytes);
    if (seen.has(key)) continue;
    seen.add(key);
    out.push({ text: item, bytes });
  }
  return out;
}
