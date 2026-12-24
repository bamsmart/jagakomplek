import 'package:flutter/material.dart';
import 'package:jaga_komplek/data/services/share_service.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';

/// Membuka aplikasi telepon dengan [phone] terisi. Bila HP tidak bisa membuka
/// aplikasi telepon, nomornya disalin supaya warga bisa menempelnya sendiri.
Future<void> dialPhoneNumber(
  BuildContext context,
  String phone,
  String label,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final opened = await ShareService.openDialer(phone);
  if (opened) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        'Aplikasi telepon tidak terbuka. Nomor $label ($phone) sudah disalin, tempel di aplikasi telepon.',
      ),
    ),
  );
}

/// Membuka CCTV, grup WhatsApp, atau sosmed dari Info Komplek. Bila tidak bisa
/// dibuka, alamatnya disalin.
Future<void> openComplexLink(BuildContext context, ComplexLink link) async {
  final messenger = ScaffoldMessenger.of(context);
  final opened = await ShareService.openUrl(link.targetValue);
  if (opened) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        '${link.title} tidak bisa dibuka dari sini. Alamatnya sudah disalin, tempel di browser.',
      ),
    ),
  );
}
