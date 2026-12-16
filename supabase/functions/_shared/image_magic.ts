// Pengenal jenis gambar dari beberapa byte awal file (AB-16).
// Dipakai cleanup-uploads untuk menandai file unggahan yang ternyata bukan
// gambar (misalnya HTML atau skrip yang diberi nama .jpg).

export type ImageKind = "jpeg" | "png" | "webp";
// Sama dengan allowed_mime_types bucket (0082): hanya JPEG, PNG, WebP.

/** Jumlah byte awal yang cukup untuk mengenali jenis di atas. */
export const MAGIC_BYTES_NEEDED = 16;

function startsWith(bytes: Uint8Array, sig: number[], offset = 0): boolean {
  if (bytes.length < offset + sig.length) return false;
  for (let i = 0; i < sig.length; i++) {
    if (bytes[offset + i] !== sig[i]) return false;
  }
  return true;
}

function ascii(bytes: Uint8Array, start: number, end: number): string {
  if (bytes.length < end) return "";
  return String.fromCharCode(...bytes.slice(start, end));
}

/** Mengembalikan jenis gambar, atau null bila byte awal bukan gambar yang dikenal. */
export function detectImageKind(bytes: Uint8Array): ImageKind | null {
  if (startsWith(bytes, [0xff, 0xd8, 0xff])) return "jpeg";
  if (startsWith(bytes, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) return "png";
  if (ascii(bytes, 0, 4) === "RIFF" && ascii(bytes, 8, 12) === "WEBP") return "webp";
  return null;
}

/** Label pendek untuk catatan: jenis gambar, atau tebakan kasar isi lain. */
export function describeBytes(bytes: Uint8Array): string {
  const kind = detectImageKind(bytes);
  if (kind) return kind;
  if (bytes.length === 0) return "empty";
  if (startsWith(bytes, [0x25, 0x50, 0x44, 0x46])) return "pdf";
  const head = ascii(bytes, 0, Math.min(bytes.length, 16)).trimStart().toLowerCase();
  if (head.startsWith("<")) return "markup";
  if (startsWith(bytes, [0x50, 0x4b, 0x03, 0x04])) return "zip";
  return "unknown";
}
