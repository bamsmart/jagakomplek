// Supabase Edge Function: cleanup-uploads (AB-04)
// Membersihkan file unggahan lama (bukti bayar, nota, keluhan, avatar) yang
// tidak dirujuk baris data mana pun. Daftar file berasal dari RPC
// `list_orphan_uploads` (service role saja, minimal berumur 48 jam).
//
// AB-16: fungsi ini juga memeriksa beberapa byte awal file unggahan baru
// (RPC `list_unscanned_uploads`). File yang bukan gambar dicatat sebagai
// `not_image` lewat `record_upload_scans`, dan dihapus bila penghapusan aktif.
//
// Aman secara bawaan: tanpa env CLEANUP_UPLOADS_DELETE=true fungsi ini hanya
// menghitung dan mencatat ke `job_runs` (dry run), tidak menghapus apa pun.

import {
  createClient,
  type SupabaseClient,
} from "https://esm.sh/@supabase/supabase-js@2.49.4";
import { timingSafeEqualStrings } from "../_shared/firebase_admin.ts";
import { describeBytes, detectImageKind, MAGIC_BYTES_NEEDED } from "../_shared/image_magic.ts";

const MAX_PER_RUN = 200;
const REMOVE_CHUNK = 50;
const MAX_SCAN_PER_RUN = 100;

type ScanResult = {
  bucket_id: string;
  name: string;
  result: "image" | "not_image" | "removed" | "error";
  detected: string;
};

async function readHead(
  supabase: SupabaseClient,
  bucket: string,
  name: string,
): Promise<Uint8Array> {
  const { data, error } = await supabase.storage.from(bucket).createSignedUrl(name, 60);
  if (error || !data?.signedUrl) throw new Error(error?.message ?? "signed url kosong");
  const res = await fetch(data.signedUrl, {
    headers: { Range: `bytes=0-${MAGIC_BYTES_NEEDED - 1}` },
  });
  if (!res.ok || !res.body) throw new Error(`unduh gagal: ${res.status}`);
  const reader = res.body.getReader();
  const out = new Uint8Array(MAGIC_BYTES_NEEDED);
  let filled = 0;
  try {
    while (filled < MAGIC_BYTES_NEEDED) {
      const { value, done } = await reader.read();
      if (done || !value) break;
      const take = Math.min(value.length, MAGIC_BYTES_NEEDED - filled);
      out.set(value.subarray(0, take), filled);
      filled += take;
    }
  } finally {
    await reader.cancel().catch(() => {});
  }
  return out.subarray(0, filled);
}

async function scanNewUploads(
  supabase: SupabaseClient,
  deleteEnabled: boolean,
): Promise<{ scanned: number; not_image: number; removed: number; errors: number }> {
  const { data, error } = await supabase.rpc("list_unscanned_uploads", {
    p_limit: MAX_SCAN_PER_RUN,
  });
  if (error) throw new Error(`list_unscanned_uploads failed: ${error.message}`);
  const rows = (Array.isArray(data) ? data : []) as OrphanRow[];
  const results: ScanResult[] = [];
  for (const row of rows) {
    if (!row?.bucket_id || !row?.name) continue;
    try {
      const head = await readHead(supabase, row.bucket_id, row.name);
      const detected = describeBytes(head);
      if (detectImageKind(head) !== null) {
        results.push({ bucket_id: row.bucket_id, name: row.name, result: "image", detected });
        continue;
      }
      let result: ScanResult["result"] = "not_image";
      if (deleteEnabled) {
        const { error: removeError } = await supabase.storage.from(row.bucket_id).remove([row.name]);
        if (removeError) {
          console.error(`cleanup-uploads scan remove failed (${row.bucket_id}): ${removeError.message}`);
        } else {
          result = "removed";
        }
      }
      results.push({ bucket_id: row.bucket_id, name: row.name, result, detected });
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      console.error(`cleanup-uploads scan failed (${row.bucket_id}): ${message}`);
      results.push({ bucket_id: row.bucket_id, name: row.name, result: "error", detected: "error" });
    }
  }
  if (results.length > 0) {
    const { error: recordError } = await supabase.rpc("record_upload_scans", { p_items: results });
    if (recordError) throw new Error(`record_upload_scans failed: ${recordError.message}`);
  }
  return {
    scanned: results.length,
    not_image: results.filter((r) => r.result === "not_image" || r.result === "removed").length,
    removed: results.filter((r) => r.result === "removed").length,
    errors: results.filter((r) => r.result === "error").length,
  };
}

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

    const scan = await scanNewUploads(supabase, deleteEnabled);

    const summary = {
      dry_run: !deleteEnabled,
      scan,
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
    try {
      await supabase.from("job_runs").insert({
        job_name: "cleanup-uploads",
        status: "failed",
        started_at: startedAt,
        finished_at: new Date().toISOString(),
        error_message: message,
      });
    } catch (_) {
      // Ignore logging failure when database is unreachable.
    }
    console.error("cleanup-uploads error:", message);
    return new Response(JSON.stringify({ ok: false, error: "CLEANUP_FAILED" }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});
