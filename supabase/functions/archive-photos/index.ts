// Supabase Edge Function: archive-photos (F5.6 / F7.5)
// Runs nightly via pg_cron:
// 1) Moves patrol & selfie photos older than 30 days from private Supabase Storage
//    into the complex Google Drive (`Jaga Komplek/{complex}/{yyyy-mm}/`) using OAuth
//    refresh token (never service account — service accounts have no My Drive quota).
// 2) Stores `drive_file_id` & `archived_to_drive_at`, then deletes the Storage object.
// 3) Deletes archived Drive files older than 90 days.
// 4) Logs execution summary to `job_runs`.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.4";
import { timingSafeEqualStrings } from "../_shared/firebase_admin.ts";

const MAX_BATCH_PER_RUN = 50;
const DRIVE_API = "https://www.googleapis.com/drive/v3";
const DRIVE_UPLOAD_API = "https://www.googleapis.com/upload/drive/v3";

async function getDriveAccessToken(): Promise<string> {
  const clientId = Deno.env.get("DRIVE_OAUTH_CLIENT_ID") ?? "";
  const clientSecret = Deno.env.get("DRIVE_OAUTH_CLIENT_SECRET") ?? "";
  const refreshToken = Deno.env.get("DRIVE_OAUTH_REFRESH_TOKEN") ?? "";
  if (!clientId || !clientSecret || !refreshToken) {
    throw new Error("DRIVE_OAUTH_NOT_CONFIGURED");
  }
  const body = new URLSearchParams({
    client_id: clientId,
    client_secret: clientSecret,
    refresh_token: refreshToken,
    grant_type: "refresh_token",
  });
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body,
  });
  if (!res.ok) {
    throw new Error(`Drive OAuth refresh failed: ${res.status}`);
  }
  const json = await res.json();
  return json.access_token as string;
}

async function ensureDriveFolder(
  accessToken: string,
  name: string,
  parentId?: string,
): Promise<string> {
  const safeName = name.replace(/\\/g, "\\\\").replace(/'/g, "\\'");
  const parentClause = parentId ? ` and '${parentId}' in parents` : "";
  const query = encodeURIComponent(
    `mimeType='application/vnd.google-apps.folder' and name='${safeName}' and trashed=false${parentClause}`,
  );
  const searchRes = await fetch(`${DRIVE_API}/files?q=${query}&fields=files(id,name)`, {
    headers: { Authorization: `Bearer ${accessToken}` },
  });
  if (searchRes.ok) {
    const data = await searchRes.json();
    if (Array.isArray(data.files) && data.files.length > 0) {
      return data.files[0].id as string;
    }
  }

  const createRes = await fetch(`${DRIVE_API}/files?fields=id`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      name,
      mimeType: "application/vnd.google-apps.folder",
      ...(parentId ? { parents: [parentId] } : {}),
    }),
  });
  if (!createRes.ok) {
    throw new Error(`Failed creating Drive folder ${name}: ${createRes.status}`);
  }
  const created = await createRes.json();
  return created.id as string;
}

async function uploadJpegToDrive(
  accessToken: string,
  folderId: string,
  fileName: string,
  bytes: Uint8Array,
): Promise<string> {
  const boundary = "jaga_komplek_boundary_" + crypto.randomUUID();
  const metadata = JSON.stringify({
    name: fileName,
    parents: [folderId],
    mimeType: "image/jpeg",
  });
  const enc = new TextEncoder();
  const head = enc.encode(
    `--${boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${metadata}\r\n` +
      `--${boundary}\r\nContent-Type: image/jpeg\r\n\r\n`,
  );
  const tail = enc.encode(`\r\n--${boundary}--`);
  const payload = new Uint8Array(head.length + bytes.length + tail.length);
  payload.set(head, 0);
  payload.set(bytes, head.length);
  payload.set(tail, head.length + bytes.length);

  const res = await fetch(`${DRIVE_UPLOAD_API}/files?uploadType=multipart&fields=id`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": `multipart/related; boundary=${boundary}`,
    },
    body: payload,
  });
  if (!res.ok) {
    throw new Error(`Drive upload failed: ${res.status}`);
  }
  const json = await res.json();
  return json.id as string;
}

async function deleteDriveFile(accessToken: string, fileId: string): Promise<void> {
  const res = await fetch(`${DRIVE_API}/files/${encodeURIComponent(fileId)}`, {
    method: "DELETE",
    headers: { Authorization: `Bearer ${accessToken}` },
  });
  if (!res.ok && res.status !== 404) {
    throw new Error(`Drive delete failed (${fileId}): ${res.status}`);
  }
}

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

  const supabase = createClient(Deno.env.get("SUPABASE_URL") ?? "", serviceRoleKey);
  const startedAt = new Date().toISOString();

  try {
    const driveToken = await getDriveAccessToken();
    const rootFolderId = await ensureDriveFolder(driveToken, "Jaga Komplek");
    const folderCache = new Map<string, string>();

    // Storage-Full Protection (#4): check Supabase 1 GB free-tier usage and
    // accelerate archival retention automatically if approaching quota.
    const FREE_TIER_BYTES = 1024 * 1024 * 1024;
    const { data: usageBytesRaw } = await supabase.rpc("get_storage_usage_bytes");
    const usageBytes = typeof usageBytesRaw === "number" ? usageBytesRaw : Number(usageBytesRaw ?? 0);
    const usagePct = Math.round((usageBytes / FREE_TIER_BYTES) * 100);

    let retentionDays = 30;
    let batchLimit = MAX_BATCH_PER_RUN;
    if (usagePct >= 95) {
      retentionDays = 7;
      batchLimit = 100;
    } else if (usagePct >= 85) {
      retentionDays = 14;
      batchLimit = 75;
    }

    const archiveCutoff = new Date(
      Date.now() - retentionDays * 24 * 3600 * 1000,
    ).toISOString();
    const ninetyDaysAgo = new Date(Date.now() - 90 * 24 * 3600 * 1000).toISOString();

    const { data: candidates, error: selErr } = await supabase
      .from("patrol_photos")
      .select("id, complex_id, photo_url, server_received_at")
      .is("archived_at", null)
      .is("archive_failed_at", null)
      .lt("server_received_at", archiveCutoff)
      .order("server_received_at", { ascending: true })
      .limit(batchLimit);
    if (selErr) throw selErr;

    let archivedCount = 0;
    let failedCount = 0;
    for (const row of candidates ?? []) {
      const photoPath = String(row.photo_url ?? "");
      if (!photoPath) {
        await supabase
          .from("patrol_photos")
          .update({
            archive_failed_at: new Date().toISOString(),
            archive_error: "empty_photo_url",
          })
          .eq("id", row.id);
        failedCount++;
        continue;
      }
      const { data: blob, error: dlErr } = await supabase.storage
        .from("patrol-photos")
        .download(photoPath);
      if (dlErr || !blob) {
        failedCount++;
        // Hanya foto yang memang sudah tidak ada yang ditandai gagal selamanya.
        // Gangguan sesaat dicoba lagi pada jadwal berikutnya; kalau ikut
        // ditandai, fotonya tidak pernah diarsipkan dan Storage terus penuh.
        const status = Number((dlErr as { status?: number } | null)?.status ?? 0);
        if (status !== 400 && status !== 404) {
          console.warn(`archive-photos: foto ${row.id} belum bisa diunduh, dicoba lagi nanti`);
          continue;
        }
        await supabase
          .from("patrol_photos")
          .update({
            archive_failed_at: new Date().toISOString(),
            archive_error: dlErr?.message ?? "storage_download_failed",
          })
          .eq("id", row.id);
        continue;
      }

      // Satu foto yang gagal diunggah tidak boleh menghentikan seluruh
      // proses; foto itu dicoba lagi pada jadwal berikutnya.
      try {
        const bytes = new Uint8Array(await blob.arrayBuffer());
        const complexFolderName = String(row.complex_id);
        const ym = String(row.server_received_at ?? startedAt).slice(0, 7);
        const cacheKey = `${complexFolderName}/${ym}`;

        let targetFolderId = folderCache.get(cacheKey);
        if (!targetFolderId) {
          const complexFolderId = await ensureDriveFolder(driveToken, complexFolderName, rootFolderId);
          targetFolderId = await ensureDriveFolder(driveToken, ym, complexFolderId);
          folderCache.set(cacheKey, targetFolderId);
        }

        const fileId = await uploadJpegToDrive(
          driveToken,
          targetFolderId,
          `patrol_${row.id}.jpg`,
          bytes,
        );

        const archivedAt = new Date().toISOString();
        const { error: updErr } = await supabase
          .from("patrol_photos")
          .update({
            drive_file_id: fileId,
            archived_at: archivedAt,
            deleted_from_storage_at: archivedAt,
          })
          .eq("id", row.id);
        if (updErr) {
          // Do NOT delete from Storage if DB metadata failed to record drive_file_id!
          failedCount++;
          continue;
        }

        const { error: rmErr } = await supabase.storage.from("patrol-photos").remove([photoPath]);
        if (rmErr) {
          // Foto sudah aman di Drive, tetapi masih ada di Storage: catat
          // supaya tidak terhitung sudah dihapus.
          await supabase
            .from("patrol_photos")
            .update({ deleted_from_storage_at: null, archive_error: "storage_remove_failed" })
            .eq("id", row.id);
        }
        archivedCount++;
      } catch (rowErr) {
        failedCount++;
        console.warn(
          `archive-photos: foto ${row.id} gagal diarsipkan:`,
          rowErr instanceof Error ? rowErr.message : String(rowErr),
        );
      }
    }

    // Foto yang sudah aman di Drive tetapi dulu gagal dihapus dari Storage.
    const { data: leftovers } = await supabase
      .from("patrol_photos")
      .select("id, photo_url")
      .not("archived_at", "is", null)
      .is("deleted_from_storage_at", null)
      .limit(MAX_BATCH_PER_RUN);
    for (const row of leftovers ?? []) {
      const { error: rmErr } = await supabase.storage
        .from("patrol-photos")
        .remove([String(row.photo_url ?? "")]);
      if (rmErr) continue;
      await supabase
        .from("patrol_photos")
        .update({ deleted_from_storage_at: new Date().toISOString(), archive_error: null })
        .eq("id", row.id);
    }

    // Purge Drive files > 90 days old (metadata in Postgres stays intact).
    const { data: expired } = await supabase
      .from("patrol_photos")
      .select("id, drive_file_id")
      .not("drive_file_id", "is", null)
      .lt("server_received_at", ninetyDaysAgo)
      .limit(MAX_BATCH_PER_RUN);

    let purgedCount = 0;
    for (const row of expired ?? []) {
      const driveId = String(row.drive_file_id ?? "");
      if (!driveId) continue;
      try {
        await deleteDriveFile(driveToken, driveId);
      } catch (purgeErr) {
        console.warn(
          `archive-photos: file Drive ${row.id} gagal dihapus:`,
          purgeErr instanceof Error ? purgeErr.message : String(purgeErr),
        );
        continue;
      }
      await supabase
        .from("patrol_photos")
        .update({ drive_file_id: null })
        .eq("id", row.id);
      purgedCount++;
    }

    await supabase.from("job_runs").insert({
      job_name: "archive-photos",
      status: "success",
      summary: {
        archived_count: archivedCount,
        failed_count: failedCount,
        purged_count: purgedCount,
        storage_usage_pct: usagePct,
        retention_days_used: retentionDays,
      },
      started_at: startedAt,
      finished_at: new Date().toISOString(),
    });

    return new Response(
      JSON.stringify({
        ok: true,
        archivedCount,
        failedCount,
        purgedCount,
        storageUsagePct: usagePct,
        retentionDaysUsed: retentionDays,
      }),
      { status: 200, headers: { "Content-Type": "application/json" } },
    );
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    try {
      await supabase.from("job_runs").insert({
        job_name: "archive-photos",
        status: "failed",
        summary: { skipped_unconfigured: message === "DRIVE_OAUTH_NOT_CONFIGURED" },
        error_message: message,
        started_at: startedAt,
        finished_at: new Date().toISOString(),
      });
    } catch (_) {
      // Ignore logging failure when database is unreachable.
    }
    console.error("archive-photos error:", message);
    const publicError =
      message === "DRIVE_OAUTH_NOT_CONFIGURED"
        ? "DRIVE_OAUTH_NOT_CONFIGURED"
        : "Internal error";
    return new Response(JSON.stringify({ ok: false, error: publicError }), {
      status: message === "DRIVE_OAUTH_NOT_CONFIGURED" ? 200 : 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});
