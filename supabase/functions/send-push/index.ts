// F6.4: Supabase Edge Function `send-push`
// Drains `notification_outbox` rows (`status = 'pending'`) and delivers notifications via
// FCM HTTP v1 using `FIREBASE_SERVICE_ACCOUNT`, removing UNREGISTERED tokens automatically.

import {
  corsHeaders,
  jsonResponse,
  mintGoogleAccessToken,
  parseServiceAccount,
} from '../_shared/firebase_admin.ts';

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

function isAuthorized(req: Request, serviceKey: string): boolean {
  const cronSecret = Deno.env.get('CRON_SECRET');
  const providedCron = req.headers.get('x-cron-secret');
  if (cronSecret && providedCron === cronSecret) return true;
  const auth = req.headers.get('Authorization') ?? '';
  return auth === `Bearer ${serviceKey}`;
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
  if (row.recipient_user_id) {
    const res = await fetch(
      `${supabaseUrl}/rest/v1/push_tokens?complex_id=eq.${row.complex_id}&user_id=eq.${row.recipient_user_id}&select=id,token,platform`,
      { headers },
    );
    return res.ok ? ((await res.json()) as PushTokenRow[]) : [];
  }

  const role = (row.recipient_role ?? '').trim().toLowerCase();
  if (role === 'all_warga') {
    const res = await fetch(
      `${supabaseUrl}/rest/v1/push_tokens?complex_id=eq.${row.complex_id}&select=id,token,platform`,
      { headers },
    );
    return res.ok ? ((await res.json()) as PushTokenRow[]) : [];
  }

  if (COMMITTEE_ROLES.has(role)) {
    const termsRes = await fetch(
      `${supabaseUrl}/rest/v1/committee_terms?complex_id=eq.${row.complex_id}&is_active=eq.true&committee_roles.code=eq.${encodeURIComponent(role)}&select=user_id,committee_roles!inner(code)`,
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
        const quoted = subs.map((s) => `"${s.replaceAll('"', '')}"`).join(',');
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

  try {
    const sa = parseServiceAccount();
    const restHeaders = {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
      'Content-Type': 'application/json',
    };

    const pendingRes = await fetch(
      `${supabaseUrl}/rest/v1/notification_outbox?status=eq.pending&attempts=lt.3&order=created_at.asc&limit=50`,
      { headers: restHeaders },
    );
    if (!pendingRes.ok) {
      throw new Error(`Failed to fetch outbox: HTTP ${pendingRes.status}`);
    }
    const items = (await pendingRes.json()) as OutboxRow[];
    if (items.length === 0) {
      return jsonResponse({ ok: true, processed: 0, sent: 0, deadTokensRemoved: 0 });
    }

    const fcmToken = await mintGoogleAccessToken(sa, [
      'https://www.googleapis.com/auth/firebase.messaging',
    ]);
    const fcmEndpoint = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

    let sentCount = 0;
    let deadTokensRemoved = 0;

    for (const item of items) {
      const targets = await fetchTargets(supabaseUrl, serviceKey, item);
      if (targets.length === 0) {
        await fetch(`${supabaseUrl}/rest/v1/notification_outbox?id=eq.${item.id}`, {
          method: 'PATCH',
          headers: restHeaders,
          body: JSON.stringify({
            status: 'sent',
            attempts: item.attempts + 1,
            sent_at: new Date().toISOString(),
            last_error: 'no_registered_tokens',
          }),
        });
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
          body: JSON.stringify({
            message: {
              token: target.token,
              notification: {
                title: item.title,
                body: item.body,
              },
              data: {
                channel: item.channel,
                outbox_id: item.id,
                ...stringifyPayload(item.payload),
              },
              android: {
                priority: isUrgent ? 'HIGH' : 'NORMAL',
                notification: {
                  channel_id: item.channel,
                },
              },
              webpush: {
                headers: {
                  Urgency: isUrgent ? 'high' : 'normal',
                },
              },
            },
          }),
        });

        if (fcmRes.ok) {
          anyDelivered = true;
        } else {
          const errText = await fcmRes.text();
          const isDeadToken =
            fcmRes.status === 404 ||
            errText.includes('UNREGISTERED') ||
            errText.includes('NOT_FOUND') ||
            errText.includes('Requested entity was not found');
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

      const nextAttempts = item.attempts + 1;
      const allDeadTokensCleaned =
        !anyDelivered && !anyTransientFailure && itemDeadTokensRemoved === targets.length;
      const nextStatus = anyDelivered || allDeadTokensCleaned
        ? 'sent'
        : nextAttempts >= 3
        ? 'failed'
        : 'pending';
      if (anyDelivered) sentCount++;

      await fetch(`${supabaseUrl}/rest/v1/notification_outbox?id=eq.${item.id}`, {
        method: 'PATCH',
        headers: restHeaders,
        body: JSON.stringify({
          status: nextStatus,
          attempts: nextAttempts,
          sent_at: anyDelivered || allDeadTokensCleaned ? new Date().toISOString() : null,
          last_error: anyDelivered
            ? null
            : allDeadTokensCleaned
            ? 'pruned_unregistered_tokens'
            : lastError,
        }),
      });
    }

    return jsonResponse({
      ok: true,
      processed: items.length,
      sent: sentCount,
      deadTokensRemoved,
    });
  } catch (err) {
    const message = err instanceof Error ? err.message : 'Unexpected error';
    return jsonResponse({ ok: false, error: message }, 500);
  }
});
