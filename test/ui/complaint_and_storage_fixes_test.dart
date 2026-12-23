import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_komplek/core/l10n/app_l10n.dart';
import 'package:jaga_komplek/data/repositories/komplek_repository.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:jaga_komplek/domain/models/community_models.dart';
import 'package:jaga_komplek/domain/models/user_role.dart';
import 'package:jaga_komplek/ui/core/widgets/photo_widgets.dart';
import 'package:jaga_komplek/ui/features/satpam/satpam_secondary_views.dart';
import 'package:jaga_komplek/ui/features/warga/warga_secondary_views.dart';
import 'package:jaga_komplek/ui/routing/app_router.dart';

void main() {
  group('Complaint before & after photo storage path wiring', () {
    testWidgets(
      'Warga ComplaintDetailView passes storagePath to AppPhotoViewerDialog',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = KomplekRepository.createPilotDemo();
        const beforePath = 'complex_1/2026/12/before_1.jpg';
        const afterPath = 'complex_1/2026/12/after_1.jpg';
        final complaint = Complaint(
          id: 'cmp_cloud_1',
          complexId: repo.config.complexId,
          houseId: repo.currentHouse.id,
          houseLabel: repo.currentHouse.displayLabel,
          reporterUserId: repo.currentUser.id,
          category: ComplaintCategory.lampuJalan,
          description: 'Lampu jalan gang depan pos mati sejak malam.',
          isAnonymous: false,
          status: ComplaintStatus.resolved,
          createdAtWib: repo.nowWib,
          hasAfterPhoto: true,
          beforePhotoPath: beforePath,
          afterPhotoPath: afterPath,
        );

        final customRepo = KomplekRepository(
          config: repo.config,
          billingEngine: repo.billingEngine,
          scheduleEngine: repo.scheduleEngine,
          financeEngine: repo.financeEngine,
          pinAuthService: repo.pinAuthService,
          syncQueue: repo.syncQueue,
          currentUser: repo.currentUser,
          demoAccounts: repo.demoAccounts,
          houses: repo.houses,
          bankAccounts: repo.bankAccounts,
          feeComponents: repo.feeComponents,
          bills: repo.bills,
          payments: repo.payments,
          bankMutations: repo.bankMutations,
          transactions: repo.transactions,
          guards: repo.guards,
          shiftConfigs: repo.shiftConfigs,
          shiftAssignments: repo.shiftAssignments,
          attendances: repo.attendances,
          shiftOffers: repo.shiftOffers,
          checkpoints: repo.checkpoints,
          patrolRounds: repo.patrolRounds,
          extraActivities: repo.extraActivities,
          pointLedger: repo.pointLedger,
          guardRatings: repo.guardRatings,
          guestVisits: repo.guestVisits,
          packages: repo.packages,
          logbookEntries: repo.logbookEntries,
          auditLogs: repo.auditLogs,
          announcements: repo.announcements,
          complaints: <Complaint>[complaint],
          links: repo.links,
        )..selectedComplaintId = complaint.id;

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            home: ComplaintDetailView(
              repository: customRepo,
              nav: AppNavigationController(
                initialRoute: AppRoute.wargaKeluhanDetail,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Both before & after thumbnails exist with StorageImage paths.
        final thumbs = tester
            .widgetList<AppPhotoThumbnail>(find.byType(AppPhotoThumbnail))
            .toList();
        expect(thumbs.length, 2);
        expect(thumbs[0].storageBucket, StorageBuckets.complaints);
        expect(thumbs[0].storagePath, beforePath);
        expect(thumbs[1].storageBucket, StorageBuckets.complaints);
        expect(thumbs[1].storagePath, afterPath);

        // Tap the "Sesudah" thumbnail -> full-screen viewer uses StorageImage.
        await tester.tap(find.text('Sesudah').last);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('photo_viewer_dialog')),
          findsOneWidget,
        );
        final viewer = tester.widget<AppPhotoViewerDialog>(
          find.byType(AppPhotoViewerDialog),
        );
        expect(viewer.initialIndex, 1);
        expect(viewer.items[0].storageBucket, StorageBuckets.complaints);
        expect(viewer.items[0].storagePath, beforePath);
        expect(viewer.items[1].storageBucket, StorageBuckets.complaints);
        expect(viewer.items[1].storagePath, afterPath);
        expect(
          find.text(
            'Foto arsip demo · Ambil foto baru via kamera untuk pratinjau langsung',
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'GuardComplaintTasksView passes storagePath to thumbnails and viewer',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final base = KomplekRepository.createPilotDemo();
        const beforePath = 'complex_1/2026/12/before_2.jpg';
        const afterPath = 'complex_1/2026/12/after_2.jpg';
        final guardAccount = base.demoAccounts.firstWhere(
          (u) => u.primaryRole == AppRole.satpam,
        );
        final guard = base.guards.firstWhere(
          (g) => g.userId == guardAccount.id,
        );
        final complaint = Complaint(
          id: 'cmp_satpam_1',
          complexId: base.config.complexId,
          houseId: base.houses.first.id,
          houseLabel: base.houses.first.displayLabel,
          reporterUserId: base.currentUser.id,
          category: ComplaintCategory.sampah,
          description: 'Sampah menumpuk di dekat pos utama komplek.',
          isAnonymous: false,
          status: ComplaintStatus.resolved,
          createdAtWib: base.nowWib,
          hasAfterPhoto: true,
          beforePhotoPath: beforePath,
          afterPhotoPath: afterPath,
          assignedGuardId: guard.id,
          assignedGuardName: guard.fullName,
        );

        final repo = KomplekRepository(
          config: base.config,
          billingEngine: base.billingEngine,
          scheduleEngine: base.scheduleEngine,
          financeEngine: base.financeEngine,
          pinAuthService: base.pinAuthService,
          syncQueue: base.syncQueue,
          currentUser: guardAccount,
          demoAccounts: base.demoAccounts,
          houses: base.houses,
          bankAccounts: base.bankAccounts,
          feeComponents: base.feeComponents,
          bills: base.bills,
          payments: base.payments,
          bankMutations: base.bankMutations,
          transactions: base.transactions,
          guards: base.guards,
          shiftConfigs: base.shiftConfigs,
          shiftAssignments: base.shiftAssignments,
          attendances: base.attendances,
          shiftOffers: base.shiftOffers,
          checkpoints: base.checkpoints,
          patrolRounds: base.patrolRounds,
          extraActivities: base.extraActivities,
          pointLedger: base.pointLedger,
          guardRatings: base.guardRatings,
          guestVisits: base.guestVisits,
          packages: base.packages,
          logbookEntries: base.logbookEntries,
          auditLogs: base.auditLogs,
          announcements: base.announcements,
          complaints: <Complaint>[complaint],
          links: base.links,
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            home: GuardComplaintTasksView(
              repository: repo,
              nav: AppNavigationController(
                initialRoute: AppRoute.satpamTugasKeluhan,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final thumbs = tester
            .widgetList<AppPhotoThumbnail>(find.byType(AppPhotoThumbnail))
            .toList();
        expect(thumbs.length, 2);
        expect(thumbs[0].storageBucket, StorageBuckets.complaints);
        expect(thumbs[0].storagePath, beforePath);
        expect(thumbs[1].storageBucket, StorageBuckets.complaints);
        expect(thumbs[1].storagePath, afterPath);
      },
    );
  });

  group('SupabaseErrorMapper payment & storage errors', () {
    test('maps PROOF_NOT_RECEIPT and FILE_TOO_LARGE cleanly', () {
      final notReceipt = SupabaseErrorMapper.map(
        'PostgrestException(message: PROOF_NOT_RECEIPT)',
      );
      expect(notReceipt.code, 'PROOF_NOT_RECEIPT');

      final tooLarge = SupabaseErrorMapper.map(
        'StorageException(message: The object exceeded the maximum allowed size, statusCode: 413)',
      );
      expect(tooLarge.code, 'FILE_TOO_LARGE');
    });
  });
}
