part of 'komplek_repository.dart';

/// Builds an empty complex: founder (Ketua) and their own house, default dues,
/// default shift hours, and a cash register. Nothing else is required to start.
KomplekRepository _buildNewComplex({
  required String complexName,
  required String founderName,
  required String founderEmail,
  required String founderPhone,
  required int securityFeeIdr,
  required int cleaningFeeIdr,
  required String? founderBlock,
  required String? founderNumber,
  bool founderHouseRented = false,
  required DeviceMediaOcrService mediaOcrService,
  required DeviceLocationService locationService,
  required DateTime Function()? clock,
  required OfflineQueueStorage? offlineQueueStorage,
  bool isDemoMode = true,
  String? complexIdOverride,
  String? joinCodeOverride,
  String? founderUserIdOverride,
}) {
  final effectiveClock = clock ?? ServerClock.nowWib;
  final now = effectiveClock();
  final complexId =
      complexIdOverride ?? 'complex_${now.microsecondsSinceEpoch}';
  final cleanName = AppInputValidators.sanitizeText(
    complexName,
    maxLength: AppTextLimits.shortText,
    singleLine: true,
  );
  final cleanFounder = AppInputValidators.sanitizeText(
    founderName,
    maxLength: AppTextLimits.personName,
    singleLine: true,
  );
  final founderId = founderUserIdOverride ?? 'user_founder';

  final houses = <House>[];
  final founderHouseIds = <String>[];
  final address = KomplekOnboarding.normalizeAddress(
    founderBlock ?? '',
    founderNumber ?? '',
  );
  if (address != null) {
    final house = House(
      id: KomplekOnboarding.houseIdFor(address.block, address.number),
      complexId: complexId,
      block: address.block,
      number: address.number,
      gang: 'Blok ${address.block}',
      uniqueCode: 1,
      status: founderHouseRented ? HouseStatus.rented : HouseStatus.occupied,
      residentNames: <String>[cleanFounder],
    );
    houses.add(house);
    founderHouseIds.add(house.id);
  }

  final founder = UserAccount(
    id: founderId,
    complexId: complexId,
    fullName: cleanFounder,
    phone: founderPhone.trim().isEmpty
        ? ''
        : AppInputValidators.normalizeIndonesianPhone(founderPhone),
    email: founderEmail.trim().isEmpty ? null : founderEmail.trim(),
    primaryRole: AppRole.warga,
    houseIds: founderHouseIds,
    committeePositions: const <CommitteePosition>[CommitteePosition.ketua],
  );

  // Dues start in the current month: residents pay now for the running month
  // (keputusan Bams, 10 Des 2026; server side: create_complex_v2, 0017).
  final firstMonth = BillingMonth(now.year, now.month);
  final feeComponents = <FeeComponent>[
    if (securityFeeIdr > 0)
      FeeComponent(
        id: 'comp_keamanan',
        complexId: complexId,
        name: 'Keamanan',
        isRoutine: true,
        isSecurityComponent: true,
        billableStatuses: const <HouseStatus>{
          HouseStatus.occupied,
          HouseStatus.rented,
        },
        rates: <FeeRate>[
          FeeRate(
            id: 'rate_keamanan_start',
            componentId: 'comp_keamanan',
            amountIdr: securityFeeIdr,
            effectiveMonth: firstMonth,
          ),
        ],
      ),
    if (cleaningFeeIdr > 0)
      FeeComponent(
        id: 'comp_kebersihan',
        complexId: complexId,
        name: 'Kebersihan',
        isRoutine: true,
        billableStatuses: const <HouseStatus>{
          HouseStatus.occupied,
          HouseStatus.rented,
        },
        rates: <FeeRate>[
          FeeRate(
            id: 'rate_kebersihan_start',
            componentId: 'comp_kebersihan',
            amountIdr: cleaningFeeIdr,
            effectiveMonth: firstMonth,
          ),
        ],
      ),
  ];

  const billingEngine = BillingEngine();
  var bills = <BillItem>[];
  // IPL berlaku 12 bulan sejak bulan pertama (sama dengan server, 0031).
  for (var i = 0; i < 12; i++) {
    bills = billingEngine.generateBillsForMonth(
      houses: houses,
      components: feeComponents,
      month: firstMonth.addMonths(i),
      existingBills: bills,
    );
  }

  return KomplekRepository(
    config: ComplexConfig(complexId: complexId, complexName: cleanName),
    billingEngine: billingEngine,
    scheduleEngine: const ScheduleAndPatrolEngine(),
    financeEngine: const FinanceAndPayrollEngine(),
    pinAuthService: PinAuthService(),
    syncQueue: OfflineSyncQueue(storage: offlineQueueStorage),
    mediaOcrService: mediaOcrService,
    locationService: locationService,
    currentUser: founder,
    demoAccounts: <UserAccount>[founder],
    houses: houses,
    bankAccounts: <BankAccount>[
      BankAccount(
        id: 'acc_kas_tunai',
        complexId: complexId,
        holderUserId: founderId,
        bankName: 'Kas tunai',
        accountNumberMasked: '-',
        holderName: cleanFounder,
        holderRoleLabel: CommitteePosition.ketua.label,
        balanceIdr: 0,
        isCashRegister: true,
      ),
    ],
    feeComponents: feeComponents,
    bills: bills,
    payments: <PaymentSubmission>[],
    bankMutations: <BankMutationEntry>[],
    guards: <GuardProfile>[],
    shiftConfigs: const <ShiftConfig>[
      ShiftConfig(
        code: ShiftCode.pagi,
        label: 'Pagi',
        startHour: 6,
        endHour: 14,
      ),
      ShiftConfig(
        code: ShiftCode.siang,
        label: 'Siang',
        startHour: 14,
        endHour: 22,
      ),
      ShiftConfig(
        code: ShiftCode.malam,
        label: 'Malam',
        startHour: 22,
        endHour: 6,
      ),
    ],
    shiftAssignments: <ShiftAssignment>[],
    attendances: <ShiftAttendance>[],
    shiftOffers: <ShiftOffer>[],
    checkpoints: <Checkpoint>[],
    patrolRounds: <PatrolRound>[],
    extraActivities: <ExtraActivitySubmission>[],
    pointLedger: <PointLedgerEntry>[],
    guardRatings: <GuardMonthlyRatingSummary>[],
    transactions: <TransactionEntry>[],
    complaints: <Complaint>[],
    announcements: <Announcement>[],
    links: <ComplexLink>[],
    guestVisits: <GuestVisit>[],
    packages: <PackageItem>[],
    logbookEntries: <LogbookEntry>[],
    auditLogs: <AuditLogEntry>[
      AuditLogEntry(
        id: 'aud_create_complex',
        occurredAtWib: now,
        actorName: cleanFounder,
        module: 'setup',
        action: 'Buat komplek baru $cleanName',
        oldValue: '-',
        newValue:
            'Iuran ${RupiahFormatter.format(securityFeeIdr + cleaningFeeIdr)}/bulan mulai ${firstMonth.isoMonth}',
      ),
    ],
    clock: effectiveClock,
    isDemoMode: isDemoMode,
    joinCode: joinCodeOverride ?? KomplekOnboarding.generateCode(6),
    // A phone becomes the post phone only when a committee member says so.
    isGuardPostDevice: false,
  );
}

/// Self-serve start: create a complex, invite committee members, set up the
/// post phone and guards, and let residents register their own house.
/// F-09: two guards never share a PIN, because on the post phone a guard
/// picks their name and then types the PIN.
const String _pinInUseMessage =
    'PIN ini sudah dipakai satpam lain di komplek ini. Pilih 6 angka lain.';

extension KomplekOnboarding on KomplekRepository {
  static final Random _random = Random.secure();
  static int _idCounter = 0;

  /// No look-alike characters (0/O, 1/I/L) so codes can be read out loud.
  static const String _codeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  static String generateCode(int length) => List<String>.generate(
    length,
    (_) => _codeAlphabet[_random.nextInt(_codeAlphabet.length)],
  ).join();

  /// PINs that are too easy to guess are never handed out or accepted.
  static const Set<String> weakPins = <String>{
    '000000',
    '111111',
    '222222',
    '333333',
    '444444',
    '555555',
    '666666',
    '777777',
    '888888',
    '999999',
    '123456',
    '654321',
    '012345',
    '543210',
    '121212',
    '112233',
    '123123',
  };

  /// F-09: same rules as `app.is_weak_pin` (0069): angka kembar, urut naik
  /// atau turun, pola berulang (121212, 123123), daftar [weakPins], dan 6
  /// angka terakhir nomor HP satpam itu sendiri.
  static bool isWeakPin(String rawPin, {String? phone}) {
    final pin = rawPin.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(pin)) return true;
    if (weakPins.contains(pin) ||
        const <String>{'332211', '102030', '010203'}.contains(pin)) {
      return true;
    }
    final d = pin.codeUnits.map((c) => c - 48).toList();
    var up = true;
    var down = true;
    for (var i = 1; i < 6; i++) {
      if (d[i] != d[i - 1] + 1) up = false;
      if (d[i] != d[i - 1] - 1) down = false;
    }
    if (up || down) return true;
    if (pin == pin.substring(0, 2) * 3 || pin == pin.substring(0, 3) * 2) {
      return true;
    }
    final phoneDigits = (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (phoneDigits.length >= 6 &&
        pin == phoneDigits.substring(phoneDigits.length - 6)) {
      return true;
    }
    return false;
  }

  static String? validateCustomGuardPin(String rawPin, {String? phone}) {
    final pin = rawPin.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(pin)) {
      return 'PIN satpam harus terdiri dari tepat 6 angka.';
    }
    if (isWeakPin(pin, phone: phone)) {
      return 'PIN terlalu mudah ditebak (misalnya 123456, 121212, angka kembar, atau 6 angka terakhir nomor HP satpam). Pilih 6 angka lain.';
    }
    return null;
  }

  static String generatePin() {
    while (true) {
      final pin = _random.nextInt(1000000).toString().padLeft(6, '0');
      if (!isWeakPin(pin)) return pin;
    }
  }

  /// Stand-in patrol point before real points are saved: no GPS radius check
  /// against a point (GPS is still recorded with every photo).
  static Checkpoint wholeComplexCheckpoint(ComplexConfig config) => Checkpoint(
    id: Checkpoint.wholeComplexId(config.complexId),
    complexId: config.complexId,
    name: 'Keliling komplek',
    latitude: 0,
    longitude: 0,
    radiusMeters: 20000000,
  );

  static String houseIdFor(String block, String number) =>
      'house_$block${number.padLeft(2, '0')}';

  /// Upper-cases the block and strips leading zeros from the number, so
  /// "a", "012" and "A", "12" mean the same house. Returns null when invalid.
  static ({String block, String number})? normalizeAddress(
    String block,
    String number,
  ) {
    final b = block.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final n = number.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^[A-Z0-9][A-Z0-9 .-]{0,9}$').hasMatch(b)) return null;
    final m = RegExp(r'^0*([0-9]{1,4}[A-Z]?)$').firstMatch(n);
    if (m == null) return null;
    final digits = m.group(1)!;
    return (block: b, number: digits.padLeft(2, '0'));
  }

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  /// Code in the residents' link (`/gabung/KODE`) and on the QR poster.
  String get joinCode => _joinCode;
  String get joinLink => OnboardingLinks.join(_joinCode);

  /// True when this phone is the shared guard post phone.
  bool get isGuardPostDevice => _isGuardPostDevice;

  /// Guard bound to this phone (personal-phone guard), if any.
  String? get boundGuardId => _boundGuardId;
  GuardProfile? get boundGuard =>
      _boundGuardId == null ? null : _guardById(_boundGuardId!);

  List<ComplexInvite> get invites =>
      UnmodifiableListView<ComplexInvite>(_invites);

  /// 0118: links that someone opened and that wait for a core officer:
  /// committee requests (Setujui/Tolak) and guard phones to confirm. Counted
  /// in "Perlu tindakan" so the approval cannot be missed.
  int get onboardingApprovalsWaiting {
    final now = nowWib;
    return _invites
        .where(
          (i) =>
              i.waitsForCommitteeApproval || i.waitsForGuardConfirmationAt(now),
        )
        .length;
  }

  /// Replaces the invite list with the server's (`list_invites`, Tahap 2.3).
  void replaceInvitesFromServer(List<ComplexInvite> invites) {
    _invites
      ..clear()
      ..addAll(invites);
    _notify();
  }

  /// Committee members other than the current user (from the snapshot).
  List<UserAccount> get otherCommitteeMembers => _demoAccounts
      .where((u) => u.id != _currentUser.id && u.hasCommitteeRole)
      .toList();

  /// Positions already held by someone, the current user included.
  Set<CommitteePosition> get filledCommitteePositions => <CommitteePosition>{
    ..._currentUser.committeePositions,
    for (final u in otherCommitteeMembers) ...u.committeePositions,
  };

  List<ComplexInvite> get activeInvites =>
      _invites.where((i) => i.isUsableAt(nowWib)).toList();

  /// "Kesiapan komplek" (Tahap 4): the server's status when this repository
  /// was hydrated from Supabase, otherwise computed from the data on this
  /// phone (demo mode).
  ComplexReadiness get readiness => _serverReadiness ?? _localReadiness();

  ComplexReadiness _localReadiness() {
    final realCheckpoints = _checkpoints.where((c) => !c.isWholeComplex);
    final now = nowWib;
    final done = <ReadinessItem>{
      if (otherCommitteeMembers.isNotEmpty) ReadinessItem.pengurusBergabung,
      if (_guards.any((g) => g.isActive)) ReadinessItem.satpamTerdaftar,
      if (_isGuardPostDevice ||
          _boundGuardId != null ||
          _invites.any((i) => i.kind == InviteKind.satpam && i.isUsed))
        ReadinessItem.hpSatpamAktif,
      if (realCheckpoints.isNotEmpty) ReadinessItem.titikPatroli,
      if (_shiftAssignments.any(
        (a) => a.isPublished && a.guardId != null && a.endWib.isAfter(now),
      ))
        ReadinessItem.jadwalShift,
      if (_attendances.isNotEmpty) ReadinessItem.masukShiftPertama,
      if (_bankAccounts.any((a) => a.isActive && !a.isCashRegister))
        ReadinessItem.rekening,
      if (_openingBalanceAccountIds.isNotEmpty) ReadinessItem.saldoAwal,
      if (_residentLinkShared || _registrationRequests.isNotEmpty)
        ReadinessItem.linkWarga,
      if (_registrationRequests.any(
            (r) => r.status == RegistrationStatus.approved,
          ) ||
          _demoAccounts.any(
            (u) => u.houseIds.isNotEmpty && !u.hasCommitteeRole,
          ))
        ReadinessItem.wargaPertama,
      if (_links.isNotEmpty) ReadinessItem.infoKomplek,
      // ML-05: sama dengan server (data lama ada, dikonfirmasi nihil, atau
      // sudah dikunci).
      if (_bills.any((b) => b.isLegacy) ||
          _legacySettings.noneConfirmed ||
          _legacySettings.isLocked)
        ReadinessItem.tunggakanLama,
    };
    return ComplexReadiness(
      done: done,
      dismissed: Set<ReadinessItem>.of(_dismissedReadiness),
    );
  }

  /// Replaces the server status (after a write, without a full reload).
  void applyServerReadiness(ComplexReadiness readiness) {
    _serverReadiness = readiness;
    _notify();
  }

  /// "Lewati" on an optional item. Demo mode only; production stores it with
  /// `set_setup_item_dismissed` and reloads the status.
  AppResult<void> dismissReadinessItemLocally(ReadinessItem item) {
    if (!item.isOptional) {
      return KomplekRepository._fail(
        'INVALID_SETUP_ITEM',
        'Item ini wajib dan tidak bisa dilewati.',
      );
    }
    if (_dismissedReadiness.add(item)) {
      _appendAudit(
        module: 'setup',
        action: 'Lewati: ${item.title}',
        oldValue: 'Belum',
        newValue: 'Dilewati',
      );
      _notify();
    }
    return const AppSuccess<void>(null);
  }

  /// The resident link was shared (counts for "Link warga dibagikan").
  void markResidentLinkSharedLocally() {
    if (_residentLinkShared) return;
    _residentLinkShared = true;
    _notify();
  }

  /// Demo counterpart of `set_opening_balance`.
  AppResult<void> setOpeningBalanceLocally({
    required String bankAccountId,
    required int amountIdr,
  }) {
    if (!_currentUser.canManageCommitteeFeatures) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya pengurus eksekutif yang bisa mengisi saldo awal.',
      );
    }
    if (amountIdr < 0) {
      return KomplekRepository._fail(
        'INVALID_AMOUNT',
        'Isi saldo 0 atau lebih.',
      );
    }
    final idx = _bankAccounts.indexWhere((a) => a.id == bankAccountId);
    if (idx == -1) {
      return KomplekRepository._fail('NOT_FOUND', 'Rekening tidak ditemukan.');
    }
    _openingBalanceAccountIds.add(bankAccountId);
    _appendAudit(
      module: 'finance',
      action: 'Isi saldo awal ${_bankAccounts[idx].bankName}',
      oldValue: '-',
      newValue: 'Rp$amountIdr',
    );
    _notify();
    return const AppSuccess<void>(null);
  }

  /// Demo counterpart of `upsert_complex_link` (info komplek). Same rules as
  /// the server: a title, and https:// for everything except phone numbers.
  /// With [linkId] it changes that entry instead of adding one.
  AppResult<ComplexLink> addComplexLinkLocally({
    String? linkId,
    required String category,
    required String title,
    required String targetValue,
  }) {
    final cleanTitle = AppInputValidators.sanitizeText(
      title,
      maxLength: AppTextLimits.shortText,
    );
    final target = AppInputValidators.sanitizeText(
      targetValue,
      maxLength: AppTextLimits.note,
    );
    const categories = <String>{
      'cctv',
      'whatsapp',
      'sosmed',
      'emergency_number',
    };
    if (!categories.contains(category)) {
      return KomplekRepository._fail(
        'INVALID_LINK',
        'Pilih jenis info: CCTV, grup WhatsApp, sosmed, atau nomor penting.',
      );
    }
    if (cleanTitle.isEmpty) {
      return KomplekRepository._fail(
        'INVALID_LINK',
        'Isi judul, misalnya Grup WA Warga.',
      );
    }
    if (category == 'emergency_number') {
      if (!RegExp(r'^\+?[0-9 -]{3,20}$').hasMatch(target)) {
        return KomplekRepository._fail(
          'INVALID_LINK',
          'Isi nomor telepon yang benar.',
        );
      }
    } else if (!target.startsWith('https://') || target.length < 12) {
      return KomplekRepository._fail(
        'INVALID_LINK',
        'Link harus diawali https://',
      );
    }
    final index = linkId == null
        ? -1
        : _links.indexWhere((l) => l.id == linkId);
    if (linkId != null && index == -1) {
      return KomplekRepository._fail('NOT_FOUND', 'Info ini sudah dihapus.');
    }
    final link = ComplexLink(
      id: linkId ?? 'link_${nowWib.microsecondsSinceEpoch}',
      category: category,
      title: cleanTitle,
      targetValue: target,
      subtitle: index == -1 ? null : _links[index].subtitle,
    );
    if (index == -1) {
      _links.add(link);
    } else {
      _links[index] = link;
    }
    _notify();
    return AppSuccess<ComplexLink>(link);
  }

  /// Demo counterpart of `delete_complex_link`.
  AppResult<void> removeComplexLinkLocally(String linkId) {
    if (!_currentUser.canManageCommitteeFeatures) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya pengurus yang bisa menghapus info komplek.',
      );
    }
    _links.removeWhere((l) => l.id == linkId);
    _notify();
    return const AppSuccess<void>(null);
  }

  /// Demo counterpart of `deactivate_bank_account`: the last transfer account
  /// always stays, so residents never lose the place to pay to.
  AppResult<void> deactivateBankAccountLocally(String accountId) {
    if (!_currentUser.canManageCommitteeFeatures) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya pengurus yang bisa menonaktifkan rekening.',
      );
    }
    final index = _bankAccounts.indexWhere((a) => a.id == accountId);
    if (index == -1) {
      return KomplekRepository._fail('NOT_FOUND', 'Rekening tidak ditemukan.');
    }
    if (!_bankAccounts.any(
      (a) => a.id != accountId && a.isActive && !a.isCashRegister,
    )) {
      return KomplekRepository._fail(
        'LAST_ACCOUNT',
        'Ini satu-satunya rekening tujuan transfer. Tambah rekening lain dulu.',
      );
    }
    _bankAccounts[index] = _bankAccounts[index].copyWith(isActive: false);
    _appendAudit(
      module: 'finance',
      action: 'Nonaktifkan rekening',
      oldValue: _bankAccounts[index].bankName,
      newValue: '-',
    );
    _notify();
    return const AppSuccess<void>(null);
  }

  /// Demo counterpart of `deactivate_checkpoint`.
  AppResult<void> removeCheckpointLocally(String checkpointId) {
    if (!_currentUser.canManageGuards) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya ketua atau koordinator keamanan yang bisa menghapus titik patroli.',
      );
    }
    final index = _checkpoints.indexWhere((c) => c.id == checkpointId);
    if (index == -1) {
      return KomplekRepository._fail(
        'NOT_FOUND',
        'Titik patroli tidak ditemukan.',
      );
    }
    final removed = _checkpoints.removeAt(index);
    _appendAudit(
      module: 'patrol',
      action: 'Nonaktifkan titik patroli ${removed.name}',
      oldValue: removed.name,
      newValue: '-',
    );
    _notify();
    return const AppSuccess<void>(null);
  }

  /// Tahap 6.3: the resident code after `rotate_join_code` (production) or a
  /// fresh one (demo). Only the ketua may rotate it.
  AppResult<String> rotateJoinCodeLocally({String? newCode}) {
    if (!_currentUser.canManageCommitteeFeatures) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya pengurus eksekutif yang bisa mengganti kode komplek.',
      );
    }
    final old = _joinCode;
    var code = newCode ?? generateCode(6);
    while (newCode == null && code == old) {
      code = generateCode(6);
    }
    _joinCode = code;
    _residentLinkShared = false;
    _appendAudit(
      module: 'setup',
      action: 'Ganti kode komplek',
      oldValue: old,
      newValue: code,
    );
    _notify();
    return AppSuccess<String>(code);
  }

  ComplexInvite? findInvite(String codeOrLink) {
    final code = OnboardingLinks.extractCode(codeOrLink);
    if (code == null) return null;
    if (code == _joinCode) {
      return ComplexInvite(
        code: _joinCode,
        kind: InviteKind.warga,
        createdAtWib: nowWib,
        expiresAtWib: nowWib.add(const Duration(days: 3650)),
        createdByName: _config.complexName,
      );
    }
    for (final i in _invites) {
      if (i.code == code) return i;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Step 2: invite committee members
  // ---------------------------------------------------------------------------

  AppResult<ComplexInvite> createCommitteeInvite(CommitteePosition position) {
    if (!_currentUser.canManageCommitteeFeatures) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya pengurus eksekutif yang bisa mengundang pengurus.',
      );
    }
    final invite = ComplexInvite(
      code: _uniqueInviteCode(),
      kind: InviteKind.pengurus,
      position: position,
      createdAtWib: nowWib,
      expiresAtWib: nowWib.add(ComplexInvite.committeeValidity),
      createdByName: _currentUser.fullName,
    );
    _invites.insert(0, invite);
    _appendAudit(
      module: 'committee',
      action: 'Buat link undangan ${position.label}',
      oldValue: '-',
      newValue: 'Berlaku 7 hari',
    );
    _notify();
    return AppSuccess(invite);
  }

  AppResult<void> revokeInvite(String code) {
    final writer = _requireActiveCommitteeWriter();
    if (writer.isFailure) return writer;
    final idx = _invites.indexWhere((i) => i.code == code);
    if (idx == -1) {
      return KomplekRepository._fail('NOT_FOUND', 'Link tidak ditemukan.');
    }
    _invites[idx] = _invites[idx].copyWith(isRevoked: true);
    _appendAudit(
      module: 'committee',
      action: 'Batalkan link undangan',
      oldValue: 'Aktif',
      newValue: 'Dibatalkan',
    );
    _notify();
    return const AppSuccess<void>(null);
  }

  AppResult<ComplexInvite> _usableInvite(String codeOrLink, InviteKind kind) {
    final invite = findInvite(codeOrLink);
    if (invite == null || invite.kind != kind || invite.isRevoked) {
      return KomplekRepository._fail(
        'INVITE_NOT_FOUND',
        'Link atau kode tidak dikenal. Cek lagi atau minta link baru.',
      );
    }
    if (invite.isUsed) {
      return KomplekRepository._fail(
        'INVITE_USED',
        'Link ini sudah dipakai. Minta link baru ke pengurus.',
      );
    }
    if (!nowWib.isBefore(invite.expiresAtWib)) {
      return KomplekRepository._fail(
        'INVITE_EXPIRED',
        'Link sudah kedaluwarsa. Minta link baru ke pengurus.',
      );
    }
    return AppSuccess(invite);
  }

  /// The invited person signs in with Google and becomes a committee member
  /// (and a resident account, since pengurus also pay dues).
  AppResult<UserAccount> acceptCommitteeInvite({
    required String code,
    required String fullName,
    String phone = '',
    String email = '',
  }) {
    final found = _usableInvite(code, InviteKind.pengurus);
    if (found.isFailure) return AppFailure(found.errorOrNull!);
    final invite = found.valueOrNull!;
    final nameError = AppInputValidators.validateFullName(fullName);
    if (nameError != null) {
      return KomplekRepository._fail('INVALID_NAME', nameError);
    }
    final phoneError = AppInputValidators.validateIndonesianPhone(
      phone,
      fieldName: 'Nomor WhatsApp',
      required: false,
    );
    if (phoneError != null) {
      return KomplekRepository._fail('INVALID_PHONE', phoneError);
    }
    final cleanName = AppInputValidators.sanitizeText(
      fullName,
      maxLength: AppTextLimits.personName,
    );
    final account = UserAccount(
      id: _newId('user'),
      complexId: _config.complexId,
      fullName: cleanName,
      phone: phone.trim().isEmpty
          ? ''
          : AppInputValidators.normalizeIndonesianPhone(phone),
      email: email.trim().isEmpty ? null : email.trim(),
      primaryRole: AppRole.warga,
      committeePositions: <CommitteePosition>[invite.position!],
    );
    _demoAccounts.add(account);
    final idx = _invites.indexWhere((i) => i.code == invite.code);
    _invites[idx] = invite.copyWith(usedByName: cleanName);
    _appendAudit(
      module: 'committee',
      action: '$cleanName bergabung sebagai ${invite.position!.label}',
      oldValue: '-',
      newValue: 'Diundang ${invite.createdByName}',
      actorOverride: cleanName,
    );
    _currentUser = account;
    _activeGuardId = null;
    _activeMode = AppMode.pengurus;
    _notify();
    return AppSuccess(account);
  }

  // ---------------------------------------------------------------------------
  // Step 3: post phone and guards
  // ---------------------------------------------------------------------------

  AppResult<void> setGuardPostDevice(bool isPost) {
    if (!_currentUser.canManageGuards) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya ketua atau koordinator keamanan yang bisa mengatur HP pos.',
      );
    }
    if (_isGuardPostDevice == isPost) return const AppSuccess<void>(null);
    _isGuardPostDevice = isPost;
    if (isPost) _boundGuardId = null;
    _appendAudit(
      module: 'devices',
      action: isPost ? 'Jadikan HP ini HP pos' : 'Lepas status HP pos',
      oldValue: isPost ? 'HP biasa' : 'HP pos',
      newValue: isPost ? 'HP pos' : 'HP biasa',
    );
    _notify();
    return const AppSuccess<void>(null);
  }

  /// Adds a guard with just a name. Post-phone guards get a 6-digit PIN at once;
  /// personal-phone guards get a link to set their own PIN on their phone.
  /// Adds a transfer account. One is enough: the complex can run on a single
  /// account (the treasurer's or a dedicated complex account). More can be
  /// added later, for example when two committee members verify payments.
  AppResult<BankAccount> addBankAccount({
    required String bankName,
    required String accountNumber,
    required String holderName,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) {
      return AppFailure<BankAccount>(guardCheck.errorOrNull!);
    }
    final bank = AppInputValidators.sanitizeText(
      bankName,
      maxLength: AppTextLimits.shortText,
      singleLine: true,
    );
    final number = accountNumber.replaceAll(RegExp(r'[^0-9]'), '');
    final holder = AppInputValidators.sanitizeText(
      holderName,
      maxLength: AppTextLimits.personName,
      singleLine: true,
    );
    if (bank.isEmpty || holder.isEmpty) {
      return KomplekRepository._fail(
        'INVALID_ACCOUNT',
        'Isi nama bank dan nama pemilik rekening.',
      );
    }
    if (number.length < 6 || number.length > 20) {
      return KomplekRepository._fail(
        'INVALID_ACCOUNT',
        'Nomor rekening harus 6 sampai 20 angka.',
      );
    }
    if (_bankAccounts.any(
      (a) =>
          a.isActive &&
          !a.isCashRegister &&
          a.bankName.toLowerCase() == bank.toLowerCase() &&
          a.accountNumberMasked.replaceAll(RegExp(r'[^0-9]'), '') == number,
    )) {
      return KomplekRepository._fail(
        'DUPLICATE_ACCOUNT',
        'Rekening ini sudah terdaftar.',
      );
    }
    final account = BankAccount(
      id: _newId('acc'),
      complexId: _config.complexId,
      holderUserId: _currentUser.id,
      bankName: bank,
      // Residents need the full number to transfer.
      accountNumberMasked: number,
      holderName: holder,
      holderRoleLabel: _currentUser.committeePositions.isNotEmpty
          ? _currentUser.committeePositions.first.label
          : 'Pengurus',
      balanceIdr: 0,
    );
    final cashIdx = _bankAccounts.indexWhere((a) => a.isCashRegister);
    _bankAccounts.insert(cashIdx < 0 ? _bankAccounts.length : cashIdx, account);
    _appendAudit(
      module: 'finance',
      action: 'Tambah rekening tujuan transfer',
      oldValue: '-',
      newValue: '$bank a.n. $holder',
    );
    _notify();
    return AppSuccess<BankAccount>(account);
  }

  /// Fixes a saved transfer account (bank name, number, or holder). Demo /
  /// offline counterpart of `upsert_bank_account` with an id (0020).
  AppResult<BankAccount> updateBankAccount({
    required String bankAccountId,
    required String bankName,
    required String accountNumber,
    required String holderName,
  }) {
    final guardCheck = _requireActiveCommitteeWriter();
    if (guardCheck.isFailure) {
      return AppFailure<BankAccount>(guardCheck.errorOrNull!);
    }
    final idx = _bankAccounts.indexWhere(
      (a) => a.id == bankAccountId && !a.isCashRegister,
    );
    if (idx == -1) {
      return KomplekRepository._fail('NOT_FOUND', 'Rekening tidak ditemukan.');
    }
    final bank = AppInputValidators.sanitizeText(
      bankName,
      maxLength: AppTextLimits.shortText,
      singleLine: true,
    );
    final number = accountNumber.replaceAll(RegExp(r'[^0-9]'), '');
    final holder = AppInputValidators.sanitizeText(
      holderName,
      maxLength: AppTextLimits.personName,
      singleLine: true,
    );
    if (bank.isEmpty || holder.isEmpty) {
      return KomplekRepository._fail(
        'INVALID_ACCOUNT',
        'Isi nama bank dan nama pemilik rekening.',
      );
    }
    if (number.length < 6 || number.length > 20) {
      return KomplekRepository._fail(
        'INVALID_ACCOUNT',
        'Nomor rekening harus 6 sampai 20 angka.',
      );
    }
    if (_bankAccounts.any(
      (a) =>
          a.id != bankAccountId &&
          a.isActive &&
          !a.isCashRegister &&
          a.accountNumberMasked.replaceAll(RegExp(r'[^0-9]'), '') == number,
    )) {
      return KomplekRepository._fail(
        'DUPLICATE_ACCOUNT',
        'Nomor rekening ini sudah terdaftar.',
      );
    }
    final old = _bankAccounts[idx];
    final updated = old.copyWith(
      bankName: bank,
      accountNumberMasked: number,
      holderName: holder,
    );
    _bankAccounts[idx] = updated;
    _appendAudit(
      module: 'finance',
      action: 'Ubah rekening tujuan transfer',
      oldValue: '${old.bankName} ****${_tail4(old.accountNumberMasked)}',
      newValue: '$bank ****${_tail4(number)}',
    );
    _notify();
    return AppSuccess<BankAccount>(updated);
  }

  static String _tail4(String n) {
    final d = n.replaceAll(RegExp(r'[^0-9]'), '');
    return d.length > 4 ? d.substring(d.length - 4) : d;
  }

  AppResult<GuardEnrollment> addGuardQuick({
    required String fullName,
    String phone = '',
    GuardPhoneMode phoneMode = GuardPhoneMode.postShared,
    GuardType guardType = GuardType.permanent,
    String? initialPin,
  }) {
    if (!_currentUser.canManageGuards) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya pengurus eksekutif yang bisa menambah satpam.',
      );
    }
    final trimmedCustomPin = initialPin?.trim();
    if (trimmedCustomPin != null && trimmedCustomPin.isNotEmpty) {
      final pinErr = KomplekOnboarding.validateCustomGuardPin(
        trimmedCustomPin,
        phone: phone,
      );
      if (pinErr != null) {
        return KomplekRepository._fail(
          RegExp(r'^[0-9]{6}$').hasMatch(trimmedCustomPin)
              ? 'WEAK_PIN'
              : 'INVALID_PIN_FORMAT',
          pinErr,
        );
      }
      if (pinAuthService.isPinUsedByOtherGuard(
        trimmedCustomPin,
        activeGuardIds: _guards.where((g) => g.isActive).map((g) => g.id),
      )) {
        return KomplekRepository._fail('PIN_IN_USE', _pinInUseMessage);
      }
    }
    final nameError = AppInputValidators.validateFullName(
      fullName,
      fieldName: 'Nama satpam',
    );
    if (nameError != null) {
      return KomplekRepository._fail('INVALID_GUARD', nameError);
    }
    final phoneError = AppInputValidators.validateIndonesianPhone(
      phone,
      fieldName: 'Nomor HP satpam',
      required: false,
    );
    if (phoneError != null) {
      return KomplekRepository._fail('INVALID_PHONE', phoneError);
    }
    final cleanName = AppInputValidators.sanitizeText(
      fullName,
      maxLength: AppTextLimits.personName,
      singleLine: true,
    );
    if (_guards.any(
      (g) => g.isActive && g.fullName.toLowerCase() == cleanName.toLowerCase(),
    )) {
      return KomplekRepository._fail(
        'DUPLICATE_GUARD',
        'Sudah ada satpam bernama $cleanName. Tambahkan nama belakang supaya beda.',
      );
    }
    final cleanPhone = phone.trim().isEmpty
        ? ''
        : AppInputValidators.normalizeIndonesianPhone(phone);
    if (cleanPhone.isNotEmpty &&
        _guards.any(
          (g) =>
              g.isActive &&
              g.phone.isNotEmpty &&
              AppInputValidators.normalizeIndonesianPhone(g.phone) ==
                  cleanPhone,
        )) {
      return KomplekRepository._fail(
        'DUPLICATE_PHONE',
        'Nomor HP ini sudah dipakai satpam lain.',
      );
    }
    final parts = cleanName.split(' ').where((p) => p.isNotEmpty).toList();
    final initials = parts.length >= 2
        ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
        : cleanName.substring(0, cleanName.length >= 2 ? 2 : 1).toUpperCase();
    final id = _newId('guard');
    final guard = GuardProfile(
      id: id,
      complexId: _config.complexId,
      userId: 'user_$id',
      fullName: cleanName,
      initials: initials,
      phone: cleanPhone,
      guardType: guardType,
      phoneMode: phoneMode,
      baseSalaryIdr: 0,
      reserveShiftRateIdr: 0,
      joinDateWib: nowWib,
    );
    _guards.add(guard);
    _demoAccounts.add(
      UserAccount(
        id: guard.userId,
        complexId: _config.complexId,
        fullName: cleanName,
        phone: cleanPhone,
        primaryRole: AppRole.satpam,
      ),
    );

    if (_autoScheduleActive ||
        !_shiftAssignments.any((a) => a.endWib.isAfter(nowWib))) {
      _regenerateStarterSchedule();
    }

    if (phoneMode == GuardPhoneMode.personal) {
      // A random PIN nobody knows; the guard replaces it from the link.
      pinAuthService.registerGuardPin(guardId: id, initialPin: generatePin());
      final invite = ComplexInvite(
        code: _uniqueInviteCode(),
        kind: InviteKind.satpam,
        guardId: id,
        createdAtWib: nowWib,
        expiresAtWib: nowWib.add(ComplexInvite.validity),
        createdByName: _currentUser.fullName,
      );
      _invites.insert(0, invite);
      _appendAudit(
        module: 'guards',
        action: 'Tambah satpam $cleanName (HP pribadi)',
        oldValue: '-',
        newValue: 'Link buat PIN dikirim',
      );
      _notify();
      return AppSuccess(GuardEnrollment(guard: guard, invite: invite));
    }

    final hasCustomPin =
        trimmedCustomPin != null && trimmedCustomPin.isNotEmpty;
    final pin = hasCustomPin ? trimmedCustomPin : generatePin();
    pinAuthService.registerGuardPin(guardId: id, initialPin: pin);
    _appendAudit(
      module: 'guards',
      action: 'Tambah satpam $cleanName (HP pos)',
      oldValue: '-',
      // The PIN itself is never written to the audit log.
      newValue: hasCustomPin
          ? 'PIN awal diatur pengurus'
          : 'PIN awal dibuat otomatis',
    );
    _notify();
    return AppSuccess(GuardEnrollment(guard: guard, initialPin: pin));
  }

  /// Rolling schedule made for the coordinator as guards are added, so a guard
  /// can check in on the first day. It covers the rest of this month and next
  /// month. Shifts that already started are never touched; while the
  /// coordinator has not published a schedule of their own, adding a guard
  /// redistributes the upcoming shifts.
  int _regenerateStarterSchedule() {
    final active = _guards.where((g) => g.isActive).toList();
    if (active.isEmpty) return 0;
    final now = nowWib;
    final today = DateTime.utc(now.year, now.month, now.day);
    _shiftAssignments.removeWhere((a) => a.startWib.isAfter(now));
    final kept = _shiftAssignments.map((a) => a.id).toSet();
    // Everyone joins the rotation while the complex is starting up.
    final rotation = active
        .map(
          (g) => g.guardType == GuardType.permanent
              ? g
              : GuardProfile(
                  id: g.id,
                  complexId: g.complexId,
                  userId: g.userId,
                  fullName: g.fullName,
                  initials: g.initials,
                  phone: g.phone,
                  guardType: GuardType.permanent,
                  phoneMode: g.phoneMode,
                  baseSalaryIdr: g.baseSalaryIdr,
                  reserveShiftRateIdr: g.reserveShiftRateIdr,
                  joinDateWib: g.joinDateWib,
                ),
        )
        .toList();
    var turn = 0;
    var added = 0;
    final thisMonth = BillingMonth(now.year, now.month);
    for (final month in <BillingMonth>[thisMonth, thisMonth.addMonths(1)]) {
      final report = scheduleEngine.generateMonthlySchedule(
        complexId: _config.complexId,
        month: month,
        permanentGuards: rotation,
        shiftConfigs: _shiftConfigs,
      );
      for (final a in report.assignments) {
        if (a.shiftDateWib.isBefore(today) || kept.contains(a.id)) continue;
        if (!a.endWib.isAfter(now)) continue;
        final filled = a.guardId == null || a.isWeeklyOffSlot
            ? a.copyWith(
                guardId: rotation[turn++ % rotation.length].id,
                isWeeklyOffSlot: false,
                isPublished: true,
              )
            : a.copyWith(isPublished: true);
        _shiftAssignments.add(filled);
        added++;
      }
    }
    _autoScheduleActive = true;
    return added;
  }

  /// Why a schedule cannot be made yet, or null when it can (Tahap 3.4).
  /// Server rule (0023): at least one active guard. Patrol points are no
  /// longer needed first; they stay on the readiness card.
  String? get scheduleBlocker {
    if (!_guards.any((g) => g.isActive)) {
      return 'Tambah minimal 1 satpam dulu, lalu buat jadwal.';
    }
    return null;
  }

  /// True once a guard schedule exists. Until then the residents' home hides
  /// the guard-on-duty card and the guard rating tile, which would only show
  /// empty or made-up information.
  bool get hasGuardSchedule => _shiftAssignments.any(
    (a) => a.isPublished && a.guardId != null && !a.isWeeklyOffSlot,
  );

  /// Last date with an active guard on the published schedule, or null while
  /// no schedule exists. Guards cannot check in after it.
  DateTime? get scheduledUntilWib {
    final activeIds = <String>{
      for (final g in _guards)
        if (g.isActive) g.id,
    };
    DateTime? last;
    for (final a in _shiftAssignments) {
      if (!a.isPublished || a.isWeeklyOffSlot) continue;
      if (!activeIds.contains(a.guardId)) continue;
      if (last == null || a.shiftDateWib.isAfter(last)) last = a.shiftDateWib;
    }
    return last;
  }

  /// Demo / offline counterpart of `set_shift_configs` (0023). Upcoming
  /// slots are rebuilt with the new hours; shifts that already started stay.
  AppResult<int> setShiftConfigsLocally(List<ShiftConfig> plan) {
    if (!_currentUser.canManageGuards) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya ketua atau koordinator keamanan yang bisa mengatur shift.',
      );
    }
    final invalid = ShiftConfig.validatePlan(plan);
    if (invalid != null) {
      return KomplekRepository._fail('INVALID_SHIFTS', invalid);
    }
    final hadSchedule = _shiftAssignments.any(
      (a) => a.startWib.isAfter(nowWib),
    );
    _shiftConfigs
      ..clear()
      ..addAll(plan);
    final now = nowWib;
    _shiftAssignments.removeWhere((a) => a.startWib.isAfter(now));
    if (hadSchedule && _guards.any((g) => g.isActive)) {
      _regenerateStarterSchedule();
    }
    _appendAudit(
      module: 'schedules',
      action: 'Atur shift satpam',
      oldValue: '-',
      newValue: plan.map((p) => '${p.label} ${p.timeRangeLabel}').join(', '),
    );
    _notify();
    return AppSuccess(plan.length);
  }

  /// Rotating schedule for [month] using every active guard (one guard
  /// covers every slot). Only shifts that have not ended yet are included;
  /// shifts already started are left to the server, which never changes them.
  /// Generates a fair schedule for [month] starting at [effectiveStartDate]
  /// (defaults to today WIB, never back-dated) and honoring [orderedGuardIds]
  /// for the shift rotation order ("mulai dari siapa, lanjut siapa").
  List<ShiftAssignment> draftScheduleFor(
    BillingMonth month, {
    DateTime? effectiveStartDate,
    List<String>? orderedGuardIds,
  }) {
    final res = draftFairScheduleForMonths(
      <BillingMonth>[month],
      effectiveStartDate: effectiveStartDate,
      orderedGuardIds: orderedGuardIds,
    );
    return res.valueOrNull?.assignments ?? const <ShiftAssignment>[];
  }

  /// Generates one continuous fair schedule across [months] starting from
  /// [effectiveStartDate] (must not be before today WIB).
  AppResult<ScheduleGenerationReport> draftFairScheduleForMonths(
    List<BillingMonth> months, {
    DateTime? effectiveStartDate,
    List<String>? orderedGuardIds,
  }) {
    final active = _guards.where((g) => g.isActive).toList();
    if (active.isEmpty || months.isEmpty) {
      return const AppFailure<ScheduleGenerationReport>(
        AppException(
          code: 'NO_GUARDS',
          message: 'Tambah satpam dulu sebelum membuat jadwal.',
        ),
      );
    }

    final ordered = <GuardProfile>[];
    if (orderedGuardIds != null && orderedGuardIds.isNotEmpty) {
      for (final id in orderedGuardIds) {
        final found = active.where((g) => g.id == id).firstOrNull;
        if (found != null && !ordered.any((g) => g.id == found.id)) {
          ordered.add(found);
        }
      }
    }
    for (final g in active) {
      if (!ordered.any((o) => o.id == g.id)) {
        ordered.add(g);
      }
    }

    final now = nowWib;
    final today = DateTime.utc(now.year, now.month, now.day);
    final sortedMonths = List<BillingMonth>.from(months)..sort();
    final firstMonthStart = DateTime.utc(
      sortedMonths.first.year,
      sortedMonths.first.month,
    );
    final requestedStart = effectiveStartDate == null
        ? (firstMonthStart.isAfter(today) ? firstMonthStart : today)
        : DateTime.utc(
            effectiveStartDate.year,
            effectiveStartDate.month,
            effectiveStartDate.day,
          );
    final lastMonthEnd = DateTime.utc(
      sortedMonths.last.year,
      sortedMonths.last.month + 1,
      0,
    );

    return scheduleEngine.generateFairSchedule(
      complexId: _config.complexId,
      effectiveStartDate: requestedStart,
      endDateInclusive: lastMonthEnd,
      todayWib: today,
      orderedGuards: ordered,
      shiftConfigs: _shiftConfigs,
      minEndAfterWib: now,
      previousAssignments: _shiftAssignments
          .where((a) => a.isPublished)
          .toList(),
    );
  }

  /// Demo / offline counterpart of `publish_shift_schedule`: replaces the
  /// upcoming slots of the given months with [draft].
  AppResult<int> publishScheduleLocally(List<ShiftAssignment> draft) {
    if (!_currentUser.canManageGuards) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya ketua atau koordinator keamanan yang bisa menerbitkan jadwal.',
      );
    }
    final blocker = scheduleBlocker;
    if (blocker != null) {
      return KomplekRepository._fail('SCHEDULE_NOT_READY', blocker);
    }
    if (draft.isEmpty) {
      return KomplekRepository._fail('EMPTY_SCHEDULE', 'Jadwal masih kosong.');
    }
    final now = nowWib;
    final keys = <String>{
      for (final a in draft)
        '${a.shiftDateWib.year}-${a.shiftDateWib.month}-${a.shiftDateWib.day}-${a.shiftConfig.code.name}',
    };
    _shiftAssignments.removeWhere(
      (a) =>
          a.startWib.isAfter(now) &&
          keys.contains(
            '${a.shiftDateWib.year}-${a.shiftDateWib.month}-${a.shiftDateWib.day}-${a.shiftConfig.code.name}',
          ),
    );
    var added = 0;
    for (final a in draft) {
      if (!a.startWib.isAfter(now) &&
          _shiftAssignments.any(
            (x) =>
                x.shiftDateWib == a.shiftDateWib &&
                x.shiftConfig.code == a.shiftConfig.code,
          )) {
        continue;
      }
      _shiftAssignments.add(a);
      added++;
    }
    _autoScheduleActive = false;
    _appendAudit(
      module: 'schedules',
      action: 'Terbitkan jadwal shift',
      oldValue: '-',
      newValue: '$added shift',
    );
    _notify();
    return AppSuccess(added);
  }

  /// GPS worse than this is refused for a patrol point, here and by
  /// `upsert_checkpoint` on the server.
  static const double maxCheckpointGpsAccuracyMeters = 50;

  /// Longest patrol point name `upsert_checkpoint` accepts.
  static const int maxCheckpointNameLength = 60;

  /// Checks a new patrol point's name before the GPS is read, so a typo is
  /// reported at once instead of after waiting for a fix. Null when fine.
  String? checkpointNameProblem(String name) {
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.length < 2) return 'Isi nama titik dulu, misalnya Gang Mawar.';
    if (clean.length > maxCheckpointNameLength) {
      return 'Nama titik terlalu panjang (maksimal $maxCheckpointNameLength huruf).';
    }
    final taken = _checkpoints.any(
      (c) => !c.isWholeComplex && c.name.toLowerCase() == clean.toLowerCase(),
    );
    if (taken) return 'Titik $clean sudah ada. Pakai nama lain.';
    return null;
  }

  /// Checks a GPS fix before it becomes a patrol point. Guards' photos are
  /// measured against this spot, so a fake, approximate or blurry fix is
  /// refused with a message that says what to change. Null when fine.
  static String? checkpointFixProblem(LocationFix fix) {
    if (fix.isMocked) {
      return 'Terdeteksi aplikasi lokasi palsu. Matikan aplikasi itu lalu simpan lagi.';
    }
    if (fix.latitude == 0 && fix.longitude == 0) {
      return 'Lokasi belum terbaca. Nyalakan GPS lalu coba lagi.';
    }
    if (fix.accuracyMeters <= maxCheckpointGpsAccuracyMeters) return null;
    if (fix.isApproximate) {
      return 'Izin lokasi masih "Perkiraan". Buka Pengaturan > Aplikasi > '
          'Jaga Komplek > Izin > Lokasi, nyalakan "Gunakan lokasi akurat", '
          'lalu simpan lagi.';
    }
    return 'Sinyal GPS kurang tepat (±${fix.accuracyMeters.round()} m, '
        'maksimal ${maxCheckpointGpsAccuracyMeters.round()} m). Pindah ke '
        'tempat terbuka, tunggu sebentar, lalu simpan lagi.';
  }

  /// "Simpan lokasi gang ini": the coordinator stands at a spot and saves it
  /// as a patrol point.
  AppResult<Checkpoint> saveCheckpointHere({
    required String name,
    required double latitude,
    required double longitude,
  }) {
    if (!_currentUser.canManageGuards) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya ketua atau koordinator keamanan yang bisa menyimpan titik patroli.',
      );
    }
    final cleanName = AppInputValidators.sanitizeText(
      name,
      maxLength: AppTextLimits.shortText,
    );
    if (cleanName.length < 2) {
      return KomplekRepository._fail(
        'INVALID_NAME',
        'Isi nama titik, misalnya Gang Mawar.',
      );
    }
    if (_checkpoints.any(
      (c) => c.name.toLowerCase() == cleanName.toLowerCase(),
    )) {
      return KomplekRepository._fail(
        'DUPLICATE_CHECKPOINT',
        'Titik $cleanName sudah ada.',
      );
    }
    final cp = Checkpoint(
      id: _newId('cp'),
      complexId: _config.complexId,
      name: cleanName,
      latitude: latitude,
      longitude: longitude,
      sortOrder: _checkpoints.length,
    );
    _checkpoints.add(cp);
    _appendAudit(
      module: 'patrol',
      action: 'Simpan titik patroli $cleanName',
      oldValue: '-',
      newValue:
          '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}',
    );
    _notify();
    return AppSuccess(cp);
  }

  /// Sets a custom 6-digit PIN or generates a random safe PIN for a guard
  /// (also clears PIN lockouts).
  AppResult<String> regenerateGuardPin(String guardId, {String? customPin}) {
    if (!_currentUser.canManageGuards) {
      return KomplekRepository._fail(
        'FORBIDDEN',
        'Hanya pengurus eksekutif yang bisa mengatur PIN satpam.',
      );
    }
    final guard = _guardById(guardId);
    if (guard == null) {
      return KomplekRepository._fail('NOT_FOUND', 'Satpam tidak ditemukan.');
    }
    final trimmedPin = customPin?.trim();
    final hasCustom = trimmedPin != null && trimmedPin.isNotEmpty;
    if (hasCustom) {
      final pinErr = KomplekOnboarding.validateCustomGuardPin(
        trimmedPin,
        phone: guard.phone,
      );
      if (pinErr != null) {
        return KomplekRepository._fail(
          RegExp(r'^[0-9]{6}$').hasMatch(trimmedPin)
              ? 'WEAK_PIN'
              : 'INVALID_PIN_FORMAT',
          pinErr,
        );
      }
      if (pinAuthService.isPinUsedByOtherGuard(
        trimmedPin,
        excludeGuardId: guardId,
        activeGuardIds: _guards.where((g) => g.isActive).map((g) => g.id),
      )) {
        return KomplekRepository._fail('PIN_IN_USE', _pinInUseMessage);
      }
    }
    final pin = hasCustom ? trimmedPin : generatePin();
    pinAuthService.resetPinByCoordinator(guardId: guardId, newPin: pin);
    _appendAudit(
      module: 'guards',
      action: hasCustom
          ? 'Atur PIN satpam ${guard.fullName}'
          : 'Buat PIN baru untuk ${guard.fullName}',
      oldValue: 'PIN lama',
      newValue: hasCustom ? 'PIN diatur pengurus' : 'PIN baru dibuat otomatis',
    );
    _notify();
    return AppSuccess(pin);
  }

  /// Personal-phone guard opens the link, sets their own PIN, and this phone
  /// is bound to them (no name picking on every shift).
  AppResult<GuardProfile> acceptGuardInvite({
    required String code,
    required String newPin,
  }) {
    final found = _usableInvite(code, InviteKind.satpam);
    if (found.isFailure) return AppFailure(found.errorOrNull!);
    final invite = found.valueOrNull!;
    final guard = _guardById(invite.guardId!);
    if (guard == null || !guard.isActive) {
      return KomplekRepository._fail(
        'NOT_FOUND',
        'Data satpam tidak ditemukan. Minta link baru ke koordinator.',
      );
    }
    final pinError = AppInputValidators.validatePin(newPin);
    if (pinError != null) {
      return KomplekRepository._fail('INVALID_PIN_FORMAT', pinError);
    }
    if (isWeakPin(newPin, phone: guard.phone)) {
      return KomplekRepository._fail(
        'WEAK_PIN',
        'PIN terlalu mudah ditebak (termasuk 6 angka terakhir nomor HP satpam). Pakai 6 angka lain yang tidak berurutan.',
      );
    }
    if (pinAuthService.isPinUsedByOtherGuard(
      newPin.trim(),
      excludeGuardId: guard.id,
      activeGuardIds: _guards.where((g) => g.isActive).map((g) => g.id),
    )) {
      return KomplekRepository._fail('PIN_IN_USE', _pinInUseMessage);
    }
    pinAuthService.resetPinByCoordinator(
      guardId: guard.id,
      newPin: newPin.trim(),
    );
    _boundGuardId = guard.id;
    _isGuardPostDevice = false;
    final idx = _invites.indexWhere((i) => i.code == invite.code);
    _invites[idx] = invite.copyWith(usedByName: guard.fullName);
    for (final u in _demoAccounts) {
      if (u.id == guard.userId) {
        _currentUser = u;
        break;
      }
    }
    _activeMode = AppMode.warga;
    _appendAudit(
      module: 'devices',
      action: '${guard.fullName} memasang aplikasi di HP pribadi',
      oldValue: '-',
      newValue: 'HP terikat ke ${guard.fullName}',
      actorOverride: guard.fullName,
    );
    _notify();
    return AppSuccess(guard);
  }

  // ---------------------------------------------------------------------------
  // Step 4: residents register their own house
  // ---------------------------------------------------------------------------

  House? findHouseByAddress(String block, String number) {
    final a = normalizeAddress(block, number);
    if (a == null) return null;
    String strip(String n) => n.replaceFirst(RegExp(r'^0+(?=.)'), '');
    for (final h in _houses) {
      if (h.block.toUpperCase() == a.block &&
          strip(h.number.toUpperCase()) == strip(a.number)) {
        return h;
      }
    }
    return null;
  }

  /// Residents type their block and number. If the house is not in the list
  /// yet, it is created when a committee member approves the registration.
  AppResult<ResidentRegistrationRequest> submitResidentRegistrationByAddress({
    required String fullName,
    required String phone,
    required String block,
    required String number,
    required HouseMemberType memberType,
    String email = '',
    bool houseRented = false,
  }) {
    final address = normalizeAddress(block, number);
    if (address == null) {
      return KomplekRepository._fail(
        'INVALID_ADDRESS',
        'Isi blok (contoh A) dan nomor rumah (contoh 12 atau 12A).',
      );
    }
    final existing = findHouseByAddress(address.block, address.number);
    if (existing != null) {
      return submitResidentRegistration(
        fullName: fullName,
        phone: phone,
        houseId: existing.id,
        memberType: memberType,
        email: email,
        houseRented: houseRented,
      );
    }
    final nameError = AppInputValidators.validateFullName(fullName);
    if (nameError != null) {
      return KomplekRepository._fail('INVALID_REGISTRATION', nameError);
    }
    final phoneError = AppInputValidators.validateIndonesianPhone(
      phone,
      fieldName: 'Nomor WhatsApp',
    );
    if (phoneError != null) {
      return KomplekRepository._fail('INVALID_PHONE', phoneError);
    }
    final cleanEmail = email.trim();
    if (cleanEmail.isNotEmpty) {
      final emailError = AppInputValidators.validateEmail(cleanEmail);
      if (emailError != null) {
        return KomplekRepository._fail('INVALID_EMAIL', emailError);
      }
    }
    final cleanPhone = AppInputValidators.normalizeIndonesianPhone(phone);
    final houseId = houseIdFor(address.block, address.number);
    final label = '${address.block}-${address.number}';
    if (_registrationRequests.any(
      (r) =>
          r.status == RegistrationStatus.pending &&
          r.houseId == houseId &&
          r.phone == cleanPhone,
    )) {
      return KomplekRepository._fail(
        'DUPLICATE_REGISTRATION',
        'Pendaftaran dengan nomor ini untuk Rumah $label masih menunggu persetujuan pengurus.',
      );
    }
    final req = ResidentRegistrationRequest(
      id: 'reg_${DateTime.now().microsecondsSinceEpoch}',
      fullName: AppInputValidators.sanitizeText(
        fullName,
        maxLength: AppTextLimits.personName,
      ),
      phone: cleanPhone,
      email: cleanEmail.isEmpty ? _currentUser.email ?? '' : cleanEmail,
      houseId: houseId,
      houseLabel: label,
      memberType: memberType,
      submittedAtWib: nowWib,
      isNewHouse: true,
      houseRented: houseRented || memberType == HouseMemberType.tenant,
    );
    _registrationRequests.insert(0, req);
    _notify();
    return AppSuccess(req);
  }

  /// Called on approval of a registration for a house that is not listed yet.
  void _createHouseFromRegistration(ResidentRegistrationRequest req) {
    if (_houseById(req.houseId) != null) return;
    final parts = req.houseLabel.split('-');
    final block = parts.first;
    final house = _addHouse(
      id: req.houseId,
      block: block,
      number: parts.sublist(1).join('-'),
      gang: 'Blok $block',
      status: req.memberType == HouseMemberType.tenant
          ? HouseStatus.rented
          : HouseStatus.occupied,
    );
    _appendAudit(
      module: 'houses',
      action: 'Rumah ${house.displayLabel} ditambahkan dari pendaftaran warga',
      oldValue: '-',
      newValue: 'Kode unik ${house.uniqueCodeFormatted}',
    );
  }

  /// Adds a house with the lowest free 3-digit unique code, and issues its
  /// bills for the months already issued to other houses, starting from the
  /// current month (never backdated).
  House _addHouse({
    required String id,
    required String block,
    required String number,
    required String gang,
    required HouseStatus status,
  }) {
    final used = _houses.map((h) => h.uniqueCode).toSet();
    var code = 1;
    while (used.contains(code) && code < 999) {
      code++;
    }
    final house = House(
      id: id,
      complexId: _config.complexId,
      block: block,
      number: number,
      gang: gang,
      uniqueCode: code,
      status: status,
    );
    _houses.add(house);
    final now = nowWib;
    final current = BillingMonth(now.year, now.month);
    final months = <BillingMonth>{
      for (final b in _bills)
        if (b.month.compareTo(current) >= 0) b.month,
    }.toList()..sort();
    for (final m in months) {
      _bills = billingEngine.generateBillsForMonth(
        houses: <House>[house],
        components: _feeComponents,
        month: m,
        existingBills: _bills,
      );
    }
    return house;
  }

  /// Unique even when the clock is frozen (tests) or two items are made in
  /// the same microsecond.
  String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${KomplekOnboarding._idCounter++}';

  String _uniqueInviteCode() {
    while (true) {
      final code = generateCode(8);
      if (code != _joinCode && !_invites.any((i) => i.code == code)) {
        return code;
      }
    }
  }
}
