import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/data/services/firebase_supabase_bootstrap.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/ui/core/widgets/guard_portrait.dart';
import 'package:jaga_komplek/ui/routing/app_session.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Refuses the selfie, like the server does for a photo the resident may not
/// open, and serves the profile photo.
class _Storage extends Fake implements SupabaseStorageService {
  final List<String> asked = <String>[];

  @override
  Future<AppResult<Uint8List>> downloadBytes({
    required String bucket,
    required String path,
  }) async {
    asked.add('$bucket/$path');
    if (bucket == StorageBuckets.avatars) return AppSuccess<Uint8List>(_png);
    return const AppFailure<Uint8List>(
      AppException(code: 'NOT_FOUND', message: 'Foto tidak ditemukan.'),
    );
  }
}

class _Cloud extends Fake implements FirebaseSupabaseSessionService {
  _Cloud(this.storageService);

  @override
  final SupabaseStorageService storageService;
}

class _Session extends Fake implements AppSession {
  _Session(this.cloudAuth);

  @override
  final FirebaseSupabaseSessionService? cloudAuth;
}

void main() {
  testWidgets('the profile photo stands in for a selfie that cannot open', (
    tester,
  ) async {
    final storage = _Storage();
    await tester.pumpWidget(
      MaterialApp(
        home: AppSessionScope(
          session: _Session(_Cloud(storage)),
          child: const GuardPortrait(
            initials: 'DS',
            photoUrl: 'cx/selfie.jpg',
            bucketName: StorageBuckets.selfies,
            fallbackUrl: 'cx/profil.jpg',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(storage.asked, <String>[
      'selfies/cx/selfie.jpg',
      'avatars/cx/profil.jpg',
    ]);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('DS'), findsNothing);
  });
}
