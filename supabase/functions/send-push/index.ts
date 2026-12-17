// F6.4: Supabase Edge Function `send-push`
// Atomically claims `notification_outbox` rows via `claim_pending_notifications`
// (`FOR UPDATE SKIP LOCKED`) and delivers notifications via FCM HTTP v1 using
// `FIREBASE_SERVICE_ACCOUNT`, removing dead tokens automatically (UNREGISTERED,
// SENDER_ID_MISMATCH, and INVALID_ARGUMENT about the registration token).

import {
  corsHeaders,
  jsonResponse,
  mintGoogleAccessToken,
  parseServiceAccount,
} from '../_shared/firebase_admin.ts';
import { isDeadFcmToken } from '../_shared/fcm_errors.ts';

interface OutboxRow {
  id: string;
  complex_id: string;
  recipient_user_id: string | null;
  recipient_role: string | null;
  channel: 'darurat' | 'patroli' | 'jadwal' | 'iuran' | 'umum';
  title: string;
  body: string;
  payload: Record<string, unknown>;
  attempts: number;
}

interface PushTokenRow {
  id: string;
  token: string;
  platform: 'android' | 'web';
}

function timingSafeEqualStr(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  if (ab.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < ab.length; i++) {
    diff |= ab[i] ^ bb[i];
  }
  return diff === 0;
}

function isAuthorized(req: Request, serviceKey: string): boolean {
  const cronSecret = (Deno.env.get('CRON_SECRET') ?? '').trim();
  const providedCron = (req.headers.get('x-cron-secret') ?? '').trim();
  if (cronSecret.length > 0 && providedCron.length > 0 && timingSafeEqualStr(providedCron, cronSecret)) {
    return true;
  }
  const auth = req.headers.get('Authorization') ?? '';
  return timingSafeEqualStr(auth, `Bearer ${serviceKey}`);
}

const COMMITTEE_ROLES = new Set([
  'ketua',
  'bendahara',
  'koordinator_keamanan',
  'sekretaris',
  'pemeriksa_kas',
]);

async function fetchTargets(
  supabaseUrl: string,
  serviceKey: string,
  row: OutboxRow,
): Promise<PushTokenRow[]> {
  const headers = { apikey: serviceKey, Authorization: `Bearer ${serviceKey}` };
  // Bila daftar penerima gagal dibaca, lempar galat supaya notifikasi dicoba
  // lagi. Dulu dianggap "tidak ada penerima" dan ditandai terkirim, sehingga
  // notifikasi (termasuk darurat) hilang diam-diam. `fetch` di bawah ini
  // sengaja menutupi fetch global hanya di dalam fungsi ini.
  const fetch = async (input: string, init?: RequestInit): Promise<Response> => {
    const res = await globalThis.fetch(input, init);
    if (!res.ok) {
      throw new Error(`Recipient lookup failed: HTTP ${res.status}`);
    }
    return res;
  };
  if (row.recipient_user_id) {
    const res = await fetch(
      `${supabaseUrl}/rest/v1/push_tokens?complex_id=eq.${row.complex_id}&user_id=eq.${row.recipient_user_id}&select=id,token,platform`,
      { headers },
    );
    return res.ok ? ((await res.json()) as PushTokenRow[]) : [];
  }

  const role = (row.recipient_role ?? '').trim().toLowerCase();
  if (role === 'all_warga') {
    // AB-25: siaran hanya ke akun warga yang sudah disetujui dan aktif, bukan
    // ke pendaftar yang belum/tidak disetujui.
    const res = await fetch(
      `${supabaseUrl}/rest/v1/push_tokens?complex_id=eq.${row.complex_id}&select=id,token,platform,users!inner(is_approved,is_active)&users.is_approved=eq.true&users.is_active=eq.true`,
      { headers },
    );
    return res.ok ? ((await res.json()) as PushTokenRow[]) : [];
  }

  if (COMMITTEE_ROLES.has(role)) {
    const termsRes = await fetch(
      `${supabaseUrl}/rest/v1/committee_terms?complex_id=eq.${row.complex_id}&is_active=eq.true&end_date=is.null&committee_roles.code=eq.${encodeURIComponent(role)}&select=user_id,committee_roles!inner(code)`,
      { headers },
    );
    if (!termsRes.ok) return [];
    const termRows = (await termsRes.json()) as Array<{ user_id?: string | null }>;
    const userIds = Array.from(
      new Set(termRows.map((t) => t.user_id).filter((id): id is string => Boolean(id))),
    );
    if (userIds.length === 0) return [];
    const tokensRes = await fetch(
      `${supabaseUrl}/rest/v1/push_tokens?complex_id=eq.${row.complex_id}&user_id=in.(${userIds.join(',')})&select=id,token,platform`,
      { headers },
    );
    return tokensRes.ok ? ((await tokensRes.json()) as PushTokenRow[]) : [];
  }

  if (role === 'pos' || role === 'satpam') {
    const byId = new Map<string, PushTokenRow>();
    const [posRes, guardsRes] = await Promise.all([
      fetch(
        `${supabaseUrl}/rest/v1/pos_devices?complex_id=eq.${row.complex_id}&is_active=eq.true&select=firebase_anon_sub`,
        { headers },
      ),
      fetch(
        `${supabaseUrl}/rest/v1/guards?complex_id=eq.${row.complex_id}&is_active=eq.true&select=user_id`,
        { headers },
      ),
    ]);

    if (posRes.ok) {
      const posRows = (await posRes.json()) as Array<{ firebase_anon_sub?: string | null }>;
      const subs = Array.from(
        new Set(posRows.map((p) => p.firebase_anon_sub).filter((s): s is string => Boolean(s))),
      );
      if (subs.length > 0) {
        const quoted = subs
          .map((s) => `"${s.replaceAll('\\', '').replaceAll('"', '')}"`)
          .join(',');
        const tokRes = await fetch(
          `${supabaseUrl}/rest/v1/push_tokens?complex_id=eq.${row.complex_id}&auth_sub=in.(${encodeURIComponent(quoted)})&select=id,token,platform`,
          { headers },
        );
        if (tokRes.ok) {
          for (const t of (await tokRes.json()) as PushTokenRow[]) {
            byId.set(t.id, t);
          }
        }
      }
    }

    if (guardsRes.ok) {
      const guardRows = (await guardsRes.json()) as Array<{ user_id?: string | null }>;
      const userIds = Array.from(
        new Set(guardRows.map((g) => g.user_id).filter((id): id is string => Boolean(id))),
      );
      if (userIds.length > 0) {
        const tokRes = await fetch(
          `${supabaseUrl}/rest/v1/push_tokens?complex_id=eq.${row.complex_id}&user_id=in.(${userIds.join(',')})&select=id,token,platform`,
          { headers },
        );
        if (tokRes.ok) {
          for (const t of (await tokRes.json()) as PushTokenRow[]) {
            byId.set(t.id, t);
          }
        }
      }
    }

    return Array.from(byId.values());
  }

  return [];
}

function stringifyPayload(payload: Record<string, unknown>): Record<string, string> {
  const out: Record<string, string> = {};
  for (const [k, v] of Object.entries(payload ?? {})) {
    out[k] = typeof v === 'string' ? v : JSON.stringify(v);
  }
  return out;
}

// Android: `notification` block so the OS shows it even when the app is
// closed, on the channel the app created.
// Web: data-only. With a `notification` block the Firebase SDK in the service
// worker shows it by itself (no tap routing, and a duplicate from
// `onBackgroundMessage`), and an open PWA tab gets nothing visible at all.
// Title and body travel in `data` and the app/service worker shows them.
function buildFcmMessage(
  item: Pick<OutboxRow, 'id' | 'channel' | 'title' | 'body' | 'payload'>,
  target: Pick<PushTokenRow, 'token' | 'platform'>,
  isUrgent: boolean,
): Record<string, unknown> {
  const data: Record<string, string> = {
    channel: item.channel,
    outbox_id: item.id,
    ...stringifyPayload(item.payload),
  };
  if (target.platform === 'web') {
    return {
      token: target.token,
      data: { ...data, title: item.title, body: item.body },
      webpush: {
        headers: {
          Urgency: isUrgent ? 'high' : 'normal',
          TTL: isUrgent ? '3600' : '86400',
        },
      },
    };
  }
  return {
    token: target.token,
    notification: {
      title: item.title,
      body: item.body,
    },
    data,
    android: {
      priority: isUrgent ? 'HIGH' : 'NORMAL',
      notification: {
        channel_id: item.channel,
      },
    },
  };
}

async function claimOutboxBatch(
  supabaseUrl: string,
  restHeaders: Record<string, string>,
): Promise<{ items: OutboxRow[]; usesClaimColumn: boolean }> {
  // Prefer atomic `claim_pending_notifications` RPC (migration 0047, FOR UPDATE SKIP LOCKED).
  const rpcRes = await fetch(
    `${supabaseUrl}/rest/v1/rpc/claim_pending_notifications`,
    {
      method: 'POST',
      headers: restHeaders,
      body: JSON.stringify({ p_limit: 50 }),
    },
  );
  if (rpcRes.ok) {
    return {
      items: (await rpcRes.json()) as OutboxRow[],
      usesClaimColumn: true,
    };
  }
  // Safe backwards-compatible fallback if migration 0047 has not yet been applied.
  if (rpcRes.status === 404) {
    const fallbackRes = await fetch(
      `${supabaseUrl}/rest/v1/notification_outbox?status=eq.pending&attempts=lt.3&order=created_at.asc&limit=50`,
      { headers: restHeaders },
    );
    if (!fallbackRes.ok) {
      throw new Error(`Failed to fetch outbox: HTTP ${fallbackRes.status}`);
    }
    return {
      items: (await fallbackRes.json()) as OutboxRow[],
      usesClaimColumn: false,
    };
  }
  throw new Error(`Failed to claim outbox: HTTP ${rpcRes.status}`);
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  if (!supabaseUrl || !serviceKey) {
    return jsonResponse({ ok: false, error: 'Supabase environment missing' }, 500);
  }
  if (!isAuthorized(req, serviceKey)) {
    return jsonResponse({ ok: false, error: 'Unauthorized' }, 401);
  }

  const restHeaders = {
    apikey: serviceKey,
    Authorization: `Bearer ${serviceKey}`,
    'Content-Type': 'application/json',
  };

  let claimedItems: OutboxRow[] = [];
  let usesClaimColumn = false;
  const handledIds = new Set<string>();

  try {
    const sa = parseServiceAccount();
    const claimed = await claimOutboxBatch(supabaseUrl, restHeaders);
    claimedItems = claimed.items;
    usesClaimColumn = claimed.usesClaimColumn;
    if (claimedItems.length === 0) {
      return jsonResponse({ ok: true, processed: 0, sent: 0, deadTokensRemoved: 0 });
    }

    const fcmToken = await mintGoogleAccessToken(sa, [
      'https://www.googleapis.com/auth/firebase.messaging',
    ]);
    const fcmEndpoint = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

    let sentCount = 0;
    let deadTokensRemoved = 0;

    for (const item of claimedItems) {
      // `claim_pending_notifications` sudah menambah attempts saat mengklaim;
      // jalur cadangan (tanpa kolom klaim) belum.
      const nextAttempts = usesClaimColumn ? item.attempts : item.attempts + 1;
      let targets: PushTokenRow[];
      try {
        targets = await fetchTargets(supabaseUrl, serviceKey, item);
      } catch (lookupErr) {
        // Satu notifikasi yang gagal tidak menghentikan notifikasi lain.
        const retryPatch: Record<string, unknown> = {
          status: nextAttempts >= 3 ? 'failed' : 'pending',
          attempts: nextAttempts,
          last_error: (lookupErr instanceof Error ? lookupErr.message : String(lookupErr)).slice(0, 200),
        };
        if (usesClaimColumn) retryPatch.claimed_at = null;
        await globalThis.fetch(`${supabaseUrl}/rest/v1/notification_outbox?id=eq.${item.id}`, {
          method: 'PATCH',
          headers: restHeaders,
          body: JSON.stringify(retryPatch),
        });
        handledIds.add(item.id);
        continue;
      }
      if (targets.length === 0) {
        const emptyPatch: Record<string, unknown> = {
          status: 'sent',
          attempts: nextAttempts,
          sent_at: new Date().toISOString(),
          last_error: 'no_registered_tokens',
        };
        if (usesClaimColumn) emptyPatch.claimed_at = null;
        await fetch(`${supabaseUrl}/rest/v1/notification_outbox?id=eq.${item.id}`, {
          method: 'PATCH',
          headers: restHeaders,
          body: JSON.stringify(emptyPatch),
        });
        handledIds.add(item.id);
        continue;
      }

      let anyDelivered = false;
      let anyTransientFailure = false;
      let itemDeadTokensRemoved = 0;
      let lastError: string | null = null;
      const isUrgent = item.channel === 'darurat' || item.channel === 'patroli';

      for (const target of targets) {
        const fcmRes = await fetch(fcmEndpoint, {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${fcmToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ message: buildFcmMessage(item, target, isUrgent) }),
        });

        if (fcmRes.ok) {
          anyDelivered = true;
        } else {
          const errText = await fcmRes.text();
          const isDeadToken = isDeadFcmToken(fcmRes.status, errText);
          if (isDeadToken) {
            await fetch(`${supabaseUrl}/rest/v1/push_tokens?id=eq.${target.id}`, {
              method: 'DELETE',
              headers: restHeaders,
            });
            deadTokensRemoved++;
            itemDeadTokensRemoved++;
          } else {
            anyTransientFailure = true;
            lastError = `HTTP ${fcmRes.status}: ${errText.slice(0, 200)}`;
          }
        }
      }

      const allDeadTokensCleaned =
        !anyDelivered && !anyTransientFailure && itemDeadTokensRemoved === targets.length;
      const nextStatus = anyDelivered || allDeadTokensCleaned
        ? 'sent'
        : nextAttempts >= 3
        ? 'failed'
        : 'pending';
      if (anyDelivered) sentCount++;

      const finalPatch: Record<string, unknown> = {
        status: nextStatus,
        attempts: nextAttempts,
        sent_at: anyDelivered || allDeadTokensCleaned ? new Date().toISOString() : null,
        last_error: anyDelivered
          ? null
          : allDeadTokensCleaned
          ? 'pruned_unregistered_tokens'
          : lastError,
      };
      if (usesClaimColumn) finalPatch.claimed_at = null;
      await fetch(`${supabaseUrl}/rest/v1/notification_outbox?id=eq.${item.id}`, {
        method: 'PATCH',
        headers: restHeaders,
        body: JSON.stringify(finalPatch),
      });
      handledIds.add(item.id);
    }

    return jsonResponse({
      ok: true,
      processed: claimedItems.length,
      sent: sentCount,
      deadTokensRemoved,
    });
  } catch (err) {
    const message = err instanceof Error ? err.message : 'Unexpected error';
    // Release any claimed rows that were not yet finalized so they retry promptly.
    for (const item of claimedItems) {
      if (handledIds.has(item.id)) continue;
      const nextAttempts = usesClaimColumn ? item.attempts : item.attempts + 1;
      try {
        const releasePatch: Record<string, unknown> = {
          status: nextAttempts >= 3 ? 'failed' : 'pending',
          attempts: nextAttempts,
          last_error: message.slice(0, 200),
        };
        if (usesClaimColumn) releasePatch.claimed_at = null;
        await fetch(`${supabaseUrl}/rest/v1/notification_outbox?id=eq.${item.id}`, {
          method: 'PATCH',
          headers: restHeaders,
          body: JSON.stringify(releasePatch),
        });
      } catch (_) {
        // Reclaimed automatically after 3 minutes by `claim_pending_notifications`.
      }
    }
    return jsonResponse({ ok: false, error: message }, 500);
  }
});
