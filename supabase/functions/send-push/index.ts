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
  if (row.recipient_role === 'all_warga') {
    const res = await fetch(
      `${supabaseUrl}/rest/v1/push_tokens?complex_id=eq.${row.complex_id}&select=id,token,platform`,
      { headers },
    );
    return res.ok ? ((await res.json()) as PushTokenRow[]) : [];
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
          lastError = `HTTP ${fcmRes.status}: ${errText.slice(0, 200)}`;
          if (errText.includes('UNREGISTERED') || errText.includes('NOT_FOUND')) {
            await fetch(`${supabaseUrl}/rest/v1/push_tokens?id=eq.${target.id}`, {
              method: 'DELETE',
              headers: restHeaders,
            });
            deadTokensRemoved++;
          }
        }
      }

      const nextAttempts = item.attempts + 1;
      const nextStatus = anyDelivered ? 'sent' : nextAttempts >= 3 ? 'failed' : 'pending';
      if (anyDelivered) sentCount++;

      await fetch(`${supabaseUrl}/rest/v1/notification_outbox?id=eq.${item.id}`, {
        method: 'PATCH',
        headers: restHeaders,
        body: JSON.stringify({
          status: nextStatus,
          attempts: nextAttempts,
          sent_at: anyDelivered ? new Date().toISOString() : null,
          last_error: anyDelivered ? null : lastError,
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
