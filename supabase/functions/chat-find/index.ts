// chat-find: "Let people find me by my phone number" for ZT Messages'
// private chat, and looking people up by number. Called by the app
// (ChatFinder) with the signed-in account's token. POST JSON:
//
//   {"action":"start","number":"+972..."}      sends a one-time code
//   {"action":"check","number":"+972...","code":"123456"}
//                                              on the right code, the
//                                              account can be found by it
//   {"action":"lookup","hashes":["<b64 SHA-256 of an E.164 number>", ...]}
//                                              -> {"matches":[{"hash","user"}]}
//
// Answers {"ok":true} or {"error":"<reason>"}: signedOut, notSetUp,
// badNumber, notAllowed, tooMany, wrongCode, noPrivateChat, bad, failed.
//
// No number is stored or logged. The table keeps HMAC-SHA256(pepper,
// SHA-256(number)) only (supabase/migrations/20261130090000_chat_numbers.sql).
//
// Secrets (Supabase > Edge Functions > Secrets): TWILIO_ACCOUNT_SID,
// TWILIO_API_KEY_SID, TWILIO_API_KEY_SECRET, TWILIO_VERIFY_SERVICE_SID, and
// CHAT_NUMBER_PEPPER (a long random string, never changed: changing it
// makes every listed number unfindable until it is verified again).
// Optional: CHAT_NUMBER_PREFIXES, where codes may go (default "+972").
import { createClient } from 'npm:@supabase/supabase-js@2';
import {
  allowed,
  bytea,
  code,
  e164,
  hashes,
  peppered,
  sha256,
  toHex,
} from './logic.ts';

const CODES_PER_DAY = 3;
const LOOKUPS_PER_DAY = 200;

function answer(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  });
}

const fail = (error: string, status: number) => answer({ error }, status);

async function twilio(path: string, form: Record<string, string>): Promise<Response> {
  const keySid = Deno.env.get('TWILIO_API_KEY_SID')!;
  const keySecret = Deno.env.get('TWILIO_API_KEY_SECRET')!;
  const service = Deno.env.get('TWILIO_VERIFY_SERVICE_SID')!;
  return await fetch(`https://verify.twilio.com/v2/Services/${service}/${path}`, {
    method: 'POST',
    headers: {
      authorization: 'Basic ' + btoa(`${keySid}:${keySecret}`),
      'content-type': 'application/x-www-form-urlencoded',
    },
    body: new URLSearchParams(form),
  });
}

function twilioReady(): boolean {
  return ['TWILIO_ACCOUNT_SID', 'TWILIO_API_KEY_SID', 'TWILIO_API_KEY_SECRET', 'TWILIO_VERIFY_SERVICE_SID']
    .every((k) => (Deno.env.get(k) ?? '') !== '');
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return fail('bad', 405);
  const url = Deno.env.get('SUPABASE_URL')!;
  const anon = Deno.env.get('SUPABASE_ANON_KEY')!;
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const auth = req.headers.get('Authorization') ?? '';
  const asUser = createClient(url, anon, { global: { headers: { Authorization: auth } } });
  const { data: who } = await asUser.auth.getUser();
  const user = who?.user?.id;
  if (!user) return fail('signedOut', 401);
  const db = createClient(url, serviceKey, { auth: { persistSession: false } });
  const pepper = Deno.env.get('CHAT_NUMBER_PEPPER') ?? '';
  if (pepper.length < 16) return fail('notSetUp', 503);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return fail('bad', 400);
  }

  const spend = async (kind: 'codes' | 'lookups', count: number, limit: number) => {
    const { data, error } = await db.rpc('zt_chat_number_spend', {
      p_user: user,
      p_kind: kind,
      p_count: count,
      p_limit: limit,
    });
    if (error) throw error;
    return data === true;
  };

  try {
    switch (body.action) {
      case 'start': {
        if (!twilioReady()) return fail('notSetUp', 503);
        const number = e164(body.number);
        if (number === null) return fail('badNumber', 400);
        if (!allowed(number, Deno.env.get('CHAT_NUMBER_PREFIXES') ?? '+972')) {
          return fail('notAllowed', 400);
        }
        if (!(await spend('codes', 1, CODES_PER_DAY))) return fail('tooMany', 429);
        const sent = await twilio('Verifications', { To: number, Channel: 'sms' });
        if (!sent.ok) return fail(sent.status === 400 ? 'badNumber' : 'failed', 502);
        return answer({ ok: true });
      }
      case 'check': {
        if (!twilioReady()) return fail('notSetUp', 503);
        const number = e164(body.number);
        const given = code(body.code);
        if (number === null) return fail('badNumber', 400);
        if (given === null) return fail('wrongCode', 400);
        const checked = await twilio('VerificationCheck', { To: number, Code: given });
        // 404: no code waiting for that number (expired, or used up).
        if (checked.status === 404) return fail('wrongCode', 400);
        if (!checked.ok) return fail('failed', 502);
        const result = await checked.json();
        if (result?.status !== 'approved') return fail('wrongCode', 400);
        const hash = await peppered(pepper, await sha256(number));
        const { data, error } = await db.rpc('zt_chat_number_claim', {
          p_user: user,
          p_hash: bytea(hash),
        });
        if (error) throw error;
        if (data !== true) return fail('noPrivateChat', 409);
        return answer({ ok: true });
      }
      case 'lookup': {
        const asked = hashes(body.hashes, LOOKUPS_PER_DAY);
        if (asked === null) return fail('bad', 400);
        if (!(await spend('lookups', asked.length, LOOKUPS_PER_DAY))) return fail('tooMany', 429);
        const byPeppered = new Map<string, string>();
        for (const h of asked) {
          byPeppered.set(toHex(await peppered(pepper, h.bytes)), h.text);
        }
        const { data, error } = await db.rpc('zt_chat_number_match', {
          p_user: user,
          p_hashes: Array.from(byPeppered.keys(), (hex) => '\\x' + hex),
        });
        if (error) throw error;
        const matches = [];
        for (const row of (data ?? []) as { number_hash: string; user_id: string }[]) {
          const hex = String(row.number_hash).replace(/^\\x/, '');
          const hash = byPeppered.get(hex);
          if (hash !== undefined) matches.push({ hash, user: row.user_id });
        }
        return answer({ matches });
      }
      default:
        return fail('bad', 400);
    }
  } catch (_) {
    // Nothing about the request is logged: it may hold a number.
    return fail('failed', 500);
  }
});
