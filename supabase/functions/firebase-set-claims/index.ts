// F2.2 + F3.1: Supabase Edge Function `firebase-set-claims`
// Verifies a Firebase Auth ID token and attaches `{"role": "authenticated"}` (and
// `{"kind": "pos"}` when bound in `pos_devices`) via Google Identity Toolkit REST API.
// Keeps Firebase on the Rp0 Spark plan (no paid Cloud Functions required).
//
// AB-03: anonymous accounts that are not a paired HP Pos get `kind: "anon"`
// so the database can tell them apart, and claim requests are limited per
// account and per IP through `claims_rate_check` (service role only).

import {
  corsHeaders,
  jsonResponse,
  mintGoogleAccessToken,
  parseServiceAccount,
  type VerifiedFirebaseToken,
  verifyFirebaseIdToken,
} from '../_shared/firebase_admin.ts';

// AB-13: remember the HP Pos lookup for a short while so repeated calls do
// not query the database each time. A "yes" is kept 5 minutes; a "no" only
// 1 minute, so a freshly paired HP Pos gets its claim quickly.
const POS_CACHE_YES_MS = 5 * 60 * 1000;
const POS_CACHE_NO_MS = 60 * 1000;
const POS_CACHE_MAX = 5000;
const posCache = new Map<string, { value: boolean; until: number }>();

async function isPairedPosDevice(uid: string): Promise<boolean> {
  const now = Date.now();
  const cached = posCache.get(uid);
  if (cached && cached.until > now) return cached.value;
  const value = await lookupPairedPosDevice(uid);
  if (posCache.size >= POS_CACHE_MAX) posCache.clear();
  posCache.set(uid, {
    value,
    until: now + (value ? POS_CACHE_YES_MS : POS_CACHE_NO_MS),
  });
  return value;
}

async function lookupPairedPosDevice(uid: string): Promise<boolean> {
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  // Bila database tidak bisa dibaca, jangan anggap "bukan HP Pos": jawaban
  // itu akan ditulis ke akun Firebase dan HP Pos kehilangan aksesnya.
  if (!supabaseUrl || !serviceKey) throw new Error('Supabase environment missing');

  const url = `${supabaseUrl}/rest/v1/pos_devices?firebase_anon_sub=eq.${encodeURIComponent(uid)}&is_active=eq.true&select=id&limit=1`;
  const res = await fetch(url, {
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
    },
  });
  if (!res.ok) throw new Error(`pos_devices lookup failed (${res.status})`);
  const rows = (await res.json()) as Array<{ id: string }>;
  return rows.length > 0;
}

function clientIp(req: Request): string | null {
  const cf = req.headers.get('cf-connecting-ip')?.trim();
  if (cf) return cf.slice(0, 64);
  const real = req.headers.get('x-real-ip')?.trim();
  if (real) return real.slice(0, 64);
  const parts = (req.headers.get('x-forwarded-for') ?? '')
    .split(',')
    .map((p) => p.trim())
    .filter((p) => p.length > 0);
  return parts.length > 0 ? parts[parts.length - 1].slice(0, 64) : null;
}

/// Returns false when this account or IP asked for claims too often. Fails
/// open (returns true) when the check itself cannot run, so a database hiccup
/// does not lock everyone out.
async function withinClaimsRateLimit(
  uid: string,
  ip: string | null,
  isAnonymous: boolean,
): Promise<boolean> {
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceKey) return true;
  try {
    const res = await fetch(`${supabaseUrl}/rest/v1/rpc/claims_rate_check`, {
      method: 'POST',
      headers: {
        apikey: serviceKey,
        Authorization: `Bearer ${serviceKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ p_uid: uid, p_ip: ip, p_is_anonymous: isAnonymous }),
    });
    if (!res.ok) {
      console.warn(`claims_rate_check failed (${res.status})`);
      return true;
    }
    return (await res.json()) !== false;
  } catch (err) {
    console.warn('claims_rate_check error:', err instanceof Error ? err.message : String(err));
    return true;
  }
}

function signInProvider(token: VerifiedFirebaseToken): string {
  const firebase = token.firebase;
  if (firebase && typeof firebase === 'object') {
    const provider = (firebase as Record<string, unknown>).sign_in_provider;
    if (typeof provider === 'string') return provider;
  }
  return '';
}

/// Anyone can create an email/password account through the public Firebase
/// API once that provider is on, and turning sign-up off there would block new
/// Google and HP Pos accounts too. So email accounts only get database access
/// when the operator listed them in the `EMAIL_LOGIN_ALLOWED` secret (comma
/// separated). An empty or missing secret allows none.
function isAllowedEmailLogin(token: VerifiedFirebaseToken): boolean {
  const email = (token.email ?? '').trim().toLowerCase();
  if (!email) return false;
  return (Deno.env.get('EMAIL_LOGIN_ALLOWED') ?? '')
    .split(',')
    .some((allowed) => allowed.trim().toLowerCase() === email);
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'POST') {
    return jsonResponse({ ok: false, error: 'Method not allowed' }, 405);
  }

  try {
    const authHeader = req.headers.get('Authorization') ?? '';
    const idToken = authHeader.startsWith('Bearer ')
      ? authHeader.slice(7).trim()
      : '';
    if (!idToken) {
      return jsonResponse({ ok: false, error: 'Missing Firebase Bearer token' }, 401);
    }

    const sa = parseServiceAccount();
    let verified: VerifiedFirebaseToken;
    try {
      verified = await verifyFirebaseIdToken(idToken, sa.project_id);
    } catch (verifyErr) {
      console.warn(
        'firebase-set-claims token rejected:',
        verifyErr instanceof Error ? verifyErr.message : String(verifyErr),
      );
      return jsonResponse({ ok: false, error: 'Unauthorized' }, 401);
    }
    const provider = signInProvider(verified);
    const isAnonymous = provider === 'anonymous';
    if (!(await withinClaimsRateLimit(verified.sub, clientIp(req), isAnonymous))) {
      return jsonResponse({ ok: false, error: 'Too many requests' }, 429);
    }
    // Checked against every provider except the two the app signs people up
    // with, so another provider switched on later is also closed by default.
    if (!isAnonymous && provider !== 'google.com' && !isAllowedEmailLogin(verified)) {
      return jsonResponse({ ok: false, error: 'EMAIL_NOT_ALLOWED' }, 403);
    }
    const isPos = await isPairedPosDevice(verified.sub);
    const desiredKind = isPos ? 'pos' : isAnonymous ? 'anon' : 'user';

    // Short-circuit if custom claims are already up to date
    if (verified.role === 'authenticated' && (verified.kind ?? 'user') === desiredKind) {
      return jsonResponse({
        ok: true,
        uid: verified.sub,
        role: 'authenticated',
        kind: desiredKind,
        updated: false,
      });
    }

    const accessToken = await mintGoogleAccessToken(sa, [
      'https://www.googleapis.com/auth/identitytoolkit',
    ]);

    const customClaims: Record<string, unknown> = {
      role: 'authenticated',
      kind: desiredKind,
    };

    const updateUrl = `https://identitytoolkit.googleapis.com/v1/projects/${sa.project_id}/accounts:update`;
    const updateRes = await fetch(updateUrl, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        localId: verified.sub,
        customAttributes: JSON.stringify(customClaims),
      }),
    });

    if (!updateRes.ok) {
      const errBody = await updateRes.text();
      console.error(`Identity Toolkit update failed (${updateRes.status}): ${errBody}`);
      return jsonResponse(
        { ok: false, error: 'Identity Toolkit update failed' },
        502,
      );
    }

    return jsonResponse({
      ok: true,
      uid: verified.sub,
      role: 'authenticated',
      kind: desiredKind,
      updated: true,
    });
  } catch (err) {
    // Token sudah lolos pemeriksaan di atas; galat di sini dari server
    // (database, kunci layanan, Google), jadi minta coba lagi, bukan 401.
    console.error('firebase-set-claims error:', err instanceof Error ? err.message : String(err));
    return jsonResponse({ ok: false, error: 'Temporarily unavailable' }, 503);
  }
});
