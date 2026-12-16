// Kapan token FCM sudah tidak bisa dipakai lagi dan boleh dihapus (AB-18).
//
// FCM HTTP v1 memberi:
//   - 404 / UNREGISTERED / NOT_FOUND: aplikasi sudah dihapus atau token kedaluwarsa.
//   - SENDER_ID_MISMATCH: token milik proyek Firebase lain.
//   - INVALID_ARGUMENT: bisa karena token rusak, tetapi juga karena isi pesan
//     salah. Token dihapus hanya bila pesannya menyebut token pendaftaran.
export function isDeadFcmToken(status: number, errText: string): boolean {
  if (status === 404) return true;
  if (
    errText.includes("UNREGISTERED") ||
    errText.includes("NOT_FOUND") ||
    errText.includes("Requested entity was not found") ||
    errText.includes("SENDER_ID_MISMATCH")
  ) {
    return true;
  }
  if (errText.includes("INVALID_ARGUMENT")) {
    return /registration[ _-]?token/i.test(errText);
  }
  return false;
}
