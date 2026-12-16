// Supabase Edge Function: cleanup-uploads (AB-04)
// Membersihkan file unggahan lama (bukti bayar, nota, keluhan, avatar) yang
// tidak dirujuk baris data mana pun. Daftar file berasal dari RPC
// `list_orphan_uploads` (service role saja, minimal berumur 48 jam).
//
// Aman secara bawaan: tanpa env CLEANUP_UPLOADS_DELETE=true fungsi ini hanya
// menghitung dan mencatat ke `job_runs` (dry run), tidak menghapus apa pun.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.4";
import { timingSafeEqualStrings } from "../_shared/firebase_admin.ts";

const MAX_PER_RUN = 200;
const REMOVE_CHUNK = 50;

type OrphanRow = {
  bucket_id: string;
  name: string;
  created_at: string;
  size_bytes: number | null;
};

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), { status: 405 });
  }

  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!serviceRoleKey) {
    return new Response(
      JSON.stringify({ error: "SUPABASE_SERVICE_ROLE_KEY not configured" }),
      { status: 500 },
    );
  }
  const cronSecret = Deno.env.get("CRON_SECRET") ?? "";
  const authHeader = req.headers.get("Authorization") ?? "";
  const xCronSecret = req.headers.get("x-cron-secret") ?? "";
  const isAuthorized =
    (Boolean(cronSecret) &&
      (timingSafeEqualStrings(xCronSecret, cronSecret) ||
        timingSafeEqualStrings(authHeader, `Bearer ${cronSecret}`))) ||
    timingSafeEqualStrings(authHeader, `Bearer ${serviceRoleKey}`);
  if (!isAuthorized) {
    return new Response(JSON.stringify({ error: "UNAUTHORIZED" }), { status: 401 });
  }

  const deleteEnabled = (Deno.env.get("CLEANUP_UPLOADS_DELETE") ?? "").toLowerCase() === "true";
  const supabase = createClient(Deno.env.get("SUPABASE_URL") ?? "", serviceRoleKey);
  const startedAt = new Date().toISOString();

  try {
    const { data, error } = await supabase.rpc("list_orphan_uploads", {
      p_min_age: "7 days",
      p_limit: MAX_PER_RUN,
    });
    if (error) throw new Error(`list_orphan_uploads failed: ${error.message}`);
    const rows = (Array.isArray(data) ? data : []) as OrphanRow[];

    const byBucket = new Map<string, string[]>();
    let totalBytes = 0;
    for (const row of rows) {
      if (!row?.bucket_id || !row?.name) continue;
      const list = byBucket.get(row.bucket_id) ?? [];
      list.push(row.name);
      byBucket.set(row.bucket_id, list);
      totalBytes += Number(row.size_bytes ?? 0);
    }

    let removedCount = 0;
    let failedCount = 0;
    if (deleteEnabled) {
      for (const [bucket, names] of byBucket) {
        for (let i = 0; i < names.length; i += REMOVE_CHUNK) {
          const chunk = names.slice(i, i + REMOVE_CHUNK);
          const { data: removed, error: removeError } = await supabase.storage
            .from(bucket)
            .remove(chunk);
          if (removeError) {
            failedCount += chunk.length;
            console.error(`cleanup-uploads remove failed (${bucket}): ${removeError.message}`);
            continue;
          }
          removedCount += Array.isArray(removed) ? removed.length : 0;
        }
      }
    }

    const summary = {
      dry_run: !deleteEnabled,
      candidate_count: rows.length,
      candidate_bytes: totalBytes,
      removed_count: removedCount,
      failed_count: failedCount,
      per_bucket: Object.fromEntries([...byBucket].map(([b, n]) => [b, n.length])),
    };

    await supabase.from("job_runs").insert({
      job_name: "cleanup-uploads",
      status: "success",
      summary,
      started_at: startedAt,
      finished_at: new Date().toISOString(),
    });

    return new Response(JSON.stringify({ ok: true, ...summary }), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    await supabase.from("job_runs").insert({
      job_name: "cleanup-uploads",
      status: "failed",
      started_at: startedAt,
      finished_at: new Date().toISOString(),
      error_message: message,
    });
    return new Response(JSON.stringify({ ok: false, error: "CLEANUP_FAILED" }), { status: 500 });
  }
});
