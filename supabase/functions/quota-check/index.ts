// F10.11: Daily capacity & free-tier quota telemetry Edge Function (`quota-check`).
// Calls `get_system_capacity_metrics()`, logs to `job_runs`, and flags >= 80% usage.

import { corsHeaders, jsonResponse, timingSafeEqualStrings } from '../_shared/firebase_admin.ts';

interface CapacityMetrics {
  db_size_bytes: number;
  db_free_limit_bytes: number;
  complex_count: number;
  active_users_count: number;
  pending_notifications: number;
  patrol_photos_unarchived: number;
  // AB-19: lima tabel terbesar, supaya tabel yang tumbuh cepat terlihat dini.
  largest_tables?: Array<{ table: string; bytes: number }>;
  measured_at: string;
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'POST') {
    return jsonResponse({ ok: false, error: 'Method not allowed' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  const cronSecret = Deno.env.get('CRON_SECRET') ?? '';
  const auth = req.headers.get('Authorization') ?? '';
  const providedCron = req.headers.get('x-cron-secret') ?? '';

  const validServiceAuth = Boolean(serviceKey) && timingSafeEqualStrings(auth, `Bearer ${serviceKey}`);
  const validCronAuth = Boolean(cronSecret) && (
    timingSafeEqualStrings(providedCron, cronSecret) ||
    timingSafeEqualStrings(auth, `Bearer ${cronSecret}`)
  );

  if (!supabaseUrl || !serviceKey || (!validServiceAuth && !validCronAuth)) {
    return jsonResponse({ ok: false, error: 'Unauthorized' }, 401);
  }

  const headers = {
    apikey: serviceKey,
    Authorization: `Bearer ${serviceKey}`,
    'Content-Type': 'application/json',
  };

  try {
    const rpcRes = await fetch(`${supabaseUrl}/rest/v1/rpc/get_system_capacity_metrics_service`, {
      method: 'POST',
      headers,
      body: '{}',
    });
    if (!rpcRes.ok) {
      throw new Error(`get_system_capacity_metrics_service failed: HTTP ${rpcRes.status}`);
    }
    const metrics = (await rpcRes.json()) as CapacityMetrics;
    const limitBytes = Number(metrics.db_free_limit_bytes);
    const sizeBytes = Number(metrics.db_size_bytes);
    if (!Number.isFinite(limitBytes) || limitBytes <= 0 || !Number.isFinite(sizeBytes)) {
      throw new Error('Capacity metrics incomplete');
    }
    const dbPercent = Math.round((sizeBytes / limitBytes) * 1000) / 10;
    const warning = dbPercent >= 80;
    const largestTables = metrics.largest_tables ?? [];

    await fetch(`${supabaseUrl}/rest/v1/job_runs`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        job_name: 'quota-check',
        status: 'success',
        finished_at: new Date().toISOString(),
        summary: {
          ...metrics,
          db_usage_percent: dbPercent,
          warning_80_percent: warning,
        },
      }),
    });

    return jsonResponse({
      ok: true,
      db_usage_percent: dbPercent,
      warning_80_percent: warning,
      largest_tables: largestTables,
      metrics,
    });
  } catch (err) {
    const message = err instanceof Error ? err.message : 'Unexpected error';
    try {
      await fetch(`${supabaseUrl}/rest/v1/job_runs`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          job_name: 'quota-check',
          status: 'failed',
          finished_at: new Date().toISOString(),
          error_message: message,
        }),
      });
    } catch (_) {
      // Database tidak terjangkau: cukup dicatat di log fungsi.
    }
    console.error('quota-check error:', message);
    return jsonResponse({ ok: false, error: 'Internal error' }, 500);
  }
});
