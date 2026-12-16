// F2.2 + F3.1: Supabase Edge Function `firebase-set-claims`
// Verifies a Firebase Auth ID token and attaches `{"role": "authenticated"}` (and
// `{"kind": "pos"}` when bound in `pos_devices`) via Google Identity Toolkit REST API.
// Keeps Firebase on the Rp0 Spark plan (no paid Cloud Functions required).

import {
  corsHeaders,
  jsonResponse,
  mintGoogleAccessToken,
  parseServiceAccount,
  verifyFirebaseIdToken,
} from '../_shared/firebase_admin.ts';

async function isPairedPosDevice(uid: string): Promise<boolean> {
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceKey) return false;

  const url = `${supabaseUrl}/rest/v1/pos_devices?firebase_anon_sub=eq.${encodeURIComponent(uid)}&is_active=eq.true&select=id&limit=1`;
  const res = await fetch(url, {
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
    },
  });
  if (!res.ok) return false;
  const rows = (await res.json()) as Array<{ id: string }>;
  return rows.length > 0;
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
    const verified = await verifyFirebaseIdToken(idToken, sa.project_id);
    const isPos = await isPairedPosDevice(verified.sub);
    const desiredKind = isPos ? 'pos' : 'user';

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
    console.error('firebase-set-claims error:', err instanceof Error ? err.message : String(err));
    return jsonResponse({ ok: false, error: 'Unauthorized' }, 401);
  }
});
