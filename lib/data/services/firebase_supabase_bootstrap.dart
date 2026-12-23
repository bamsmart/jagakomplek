import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:jaga_komplek/core/result/app_result.dart';
import 'package:jaga_komplek/core/utils/sensitive_redactor.dart';
import 'package:jaga_komplek/data/services/push_notification_service.dart';
import 'package:jaga_komplek/data/services/supabase_data_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_rest_client.dart';
import 'package:jaga_komplek/data/services/supabase_rpc_gateway.dart';
import 'package:jaga_komplek/data/services/supabase_storage_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Live [SupabaseRpcTransport] backed by `supabase_flutter` (`SupabaseClient`).
class SupabaseFlutterRpcTransport implements SupabaseRpcTransport {
  const SupabaseFlutterRpcTransport(this._client);

  final SupabaseClient _client;

  static const Duration rpcTimeout = Duration(seconds: 20);

  @override
  Future<Map<String, dynamic>> callRpc(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    final dynamic raw = await _client
        .rpc<dynamic>(functionName, params: params)
        .timeout(rpcTimeout);
    if (raw is Map<String, dynamic>) {
      return raw;
    }
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is List && raw.isNotEmpty) {
      final first = raw.first;
      if (first is Map<String, dynamic>) return first;
      if (first is Map) return Map<String, dynamic>.from(first);
    }
    return <String, dynamic>{'value': raw};
  }

  @override
  Future<List<Map<String, dynamic>>> callRpcList(
    String functionName,
    Map<String, dynamic> params,
  ) async {
    final dynamic raw = await _client
        .rpc<dynamic>(functionName, params: params)
        .timeout(rpcTimeout);
    if (raw is List) {
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (raw is Map) {
      return <Map<String, dynamic>>[Map<String, dynamic>.from(raw)];
    }
    return const <Map<String, dynamic>>[];
  }
}

/// Coordinates Firebase Auth (Google + Anonymous HP Pos) with Supabase
/// Third-Party Auth & the `firebase-set-claims` Edge Function (F2.1–F2.4, F3.1).
class FirebaseSupabaseSessionService {
  FirebaseSupabaseSessionService({
    required this.environment,
    fb_auth.FirebaseAuth? firebaseAuth,
    SupabaseClient? supabaseClient,
  }) : _auth = firebaseAuth ?? fb_auth.FirebaseAuth.instance,
       _supabase = supabaseClient ?? Supabase.instance.client;

  final BackendEnvironment environment;
  final fb_auth.FirebaseAuth _auth;
  final SupabaseClient _supabase;

  static bool _initialized = false;

  /// Initializes Firebase Core and Supabase Third-Party Auth once at startup.
  ///
  /// Supabase receives a fresh Firebase ID token via the `accessToken` callback
  /// on every request instead of using Supabase's own auth session.
  static Future<bool> initialize({
    required BackendEnvironment environment,
    FirebaseOptions? firebaseOptions,
  }) async {
    if (_initialized) return true;
    if (!environment.isConfigured) return false;

    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: firebaseOptions);
    }

    await Supabase.initialize(
      url: environment.supabaseUrl,
      publishableKey: environment.supabasePublishableKey,
      accessToken: () async {
        final user = fb_auth.FirebaseAuth.instance.currentUser;
        if (user == null) return null;
        return user.getIdToken();
      },
    );

    _initialized = true;
    return true;
  }

  fb_auth.User? get currentFirebaseUser => _auth.currentUser;

  Stream<fb_auth.User?> get authStateChanges => _auth.authStateChanges();

  /// The signed-in user once Firebase has restored its saved session.
  ///
  /// On web (and sometimes Android) `currentUser` is still null for a moment
  /// at start-up while the saved session is read from storage. Deciding the
  /// first screen in that moment showed "Masuk" to someone who was already
  /// signed in, so wait for the first auth event (bounded by [timeout]).
  Future<fb_auth.User?> waitForRestoredUser({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final now = _auth.currentUser;
    if (now != null) return now;
    try {
      return await _auth.authStateChanges().first.timeout(timeout);
    } catch (_) {
      return _auth.currentUser;
    }
  }

  SupabaseRpcGateway get rpcGateway =>
      SupabaseRpcGateway(SupabaseFlutterRpcTransport(_supabase));

  late final SupabaseStorageService storageService = SupabaseStorageService(
    _supabase,
  );

  late final SupabaseDataGateway dataGateway = SupabaseDataGateway(
    _supabase,
    rpcGateway: rpcGateway,
    storageService: storageService,
  );

  late final PushNotificationService pushService = PushNotificationService(
    rpcGateway: rpcGateway,
    webVapidKey: environment.firebaseWebVapidKey,
  );

  /// Ensures the signed-in Firebase user carries `role: "authenticated"` (and
  /// `kind: "pos"` for paired guard post phones) by invoking the Supabase Edge
  /// Function `firebase-set-claims` and force-refreshing the ID token once.
  ///
  /// Pass [forceSync] = `true` right after `pair_pos_device` so the token
  /// upgrades from `kind: "user"` to `kind: "pos"`.
  Future<AppResult<String>> ensureSupabaseClaims({
    bool forceSync = false,
  }) async {
    try {
      final user = _auth.currentUser;
      if (user == null) {
        return const AppFailure<String>(
          AppException(
            code: 'NOT_SIGNED_IN',
            message: 'Silakan masuk terlebih dahulu.',
          ),
        );
      }

      if (!forceSync) {
        final tokenResult = await user.getIdTokenResult().timeout(
          SupabaseFlutterRpcTransport.rpcTimeout,
        );
        final existingRole = tokenResult.claims?['role'] as String?;
        if (existingRole == 'authenticated') {
          final token = await user.getIdToken().timeout(
            SupabaseFlutterRpcTransport.rpcTimeout,
          );
          if (token != null && token.isNotEmpty) {
            return AppSuccess<String>(token);
          }
        }
      }

      final rawToken = await user.getIdToken().timeout(
        SupabaseFlutterRpcTransport.rpcTimeout,
      );
      if (rawToken == null || rawToken.isEmpty) {
        return const AppFailure<String>(
          AppException(
            code: 'SESSION_EXPIRED',
            message: 'Sesi masuk tidak ditemukan. Silakan masuk ulang.',
          ),
        );
      }

      final response = await _supabase.functions
          .invoke(
            'firebase-set-claims',
            headers: <String, String>{'Authorization': 'Bearer $rawToken'},
          )
          .timeout(SupabaseFlutterRpcTransport.rpcTimeout);
      if (response.status >= 400) {
        return const AppFailure<String>(
          AppException(
            code: 'CLAIMS_SYNC_FAILED',
            message:
                'Gagal menyinkronkan sesi dengan server. Coba lagi sebentar.',
          ),
        );
      }

      final refreshed = await user
          .getIdToken(true)
          .timeout(SupabaseFlutterRpcTransport.rpcTimeout);
      if (refreshed == null || refreshed.isEmpty) {
        return const AppFailure<String>(
          AppException(
            code: 'TOKEN_REFRESH_FAILED',
            message: 'Gagal menyegarkan sesi. Silakan masuk kembali.',
          ),
        );
      }
      return AppSuccess<String>(refreshed);
    } catch (err) {
      return AppFailure<String>(SupabaseErrorMapper.map(err));
    }
  }

  /// Signs in a resident or committee member via Google (Android & Web/PWA).
  Future<AppResult<fb_auth.User>> signInWithGoogle() async {
    try {
      final provider = fb_auth.GoogleAuthProvider()..addScope('email');
      fb_auth.UserCredential credential;
      if (kIsWeb) {
        try {
          credential = await _auth.signInWithPopup(provider);
        } catch (_) {
          // iOS standalone PWA fallback when popups are blocked by Safari.
          await _auth.signInWithRedirect(provider);
          final redirectResult = await _auth.getRedirectResult();
          if (redirectResult.user == null) {
            return const AppFailure<fb_auth.User>(
              AppException(
                code: 'REDIRECT_PENDING',
                message: 'Mengalihkan ke halaman masuk Google...',
              ),
            );
          }
          credential = redirectResult;
        }
      } else if (_googleWebClientId.isNotEmpty) {
        // Native account picker (Credential Manager). Avoids the browser
        // redirect of signInWithProvider, which fails with "missing initial
        // state" on storage-partitioned browsers such as Samsung Internet.
        final idToken = await _nativeGoogleIdToken();
        if (idToken == null) {
          return const AppFailure<fb_auth.User>(
            AppException(
              code: 'SIGN_IN_CANCELLED',
              message: 'Masuk dengan Google dibatalkan.',
            ),
          );
        }
        credential = await _auth.signInWithCredential(
          fb_auth.GoogleAuthProvider.credential(idToken: idToken),
        );
      } else {
        credential = await _auth.signInWithProvider(provider);
      }

      final user = credential.user;
      if (user == null) {
        return const AppFailure<fb_auth.User>(
          AppException(
            code: 'SIGN_IN_CANCELLED',
            message: 'Masuk dengan Google dibatalkan.',
          ),
        );
      }

      final claimsRes = await ensureSupabaseClaims();
      if (claimsRes.isFailure) {
        return AppFailure<fb_auth.User>(claimsRes.errorOrNull!);
      }
      return AppSuccess<fb_auth.User>(user);
    } catch (err) {
      return AppFailure<fb_auth.User>(SupabaseErrorMapper.map(err));
    }
  }

  /// Signs in with an email and password account that the app team created in
  /// the Firebase console (Play Store reviewers). There is no sign-up here:
  /// residents and committee members use Google.
  Future<AppResult<fb_auth.User>> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth
          .signInWithEmailAndPassword(email: email.trim(), password: password)
          .timeout(SupabaseFlutterRpcTransport.rpcTimeout);
      final user = credential.user;
      if (user == null) {
        return const AppFailure<fb_auth.User>(
          AppException(
            code: emailSignInWrongCode,
            message: 'Email atau kata sandi salah.',
          ),
        );
      }
      final claimsRes = await ensureSupabaseClaims();
      if (claimsRes.isFailure) {
        return AppFailure<fb_auth.User>(claimsRes.errorOrNull!);
      }
      return AppSuccess<fb_auth.User>(user);
    } on fb_auth.FirebaseAuthException catch (err) {
      return AppFailure<fb_auth.User>(mapEmailSignInError(err));
    } catch (err) {
      return AppFailure<fb_auth.User>(SupabaseErrorMapper.map(err));
    }
  }

  static const String emailSignInWrongCode = 'EMAIL_SIGN_IN_WRONG';
  static const String emailSignInTooManyCode = 'EMAIL_SIGN_IN_TOO_MANY';
  static const String emailSignInDisabledCode = 'EMAIL_SIGN_IN_DISABLED';

  /// Unknown email and wrong password give the same answer on purpose, so the
  /// form cannot be used to find out which emails have an account.
  @visibleForTesting
  static AppException mapEmailSignInError(fb_auth.FirebaseAuthException err) {
    switch (err.code) {
      case 'invalid-credential':
      case 'INVALID_LOGIN_CREDENTIALS':
      case 'wrong-password':
      case 'user-not-found':
      case 'user-disabled':
      case 'invalid-email':
        return const AppException(
          code: emailSignInWrongCode,
          message: 'Email atau kata sandi salah.',
        );
      case 'too-many-requests':
        return const AppException(
          code: emailSignInTooManyCode,
          message: 'Terlalu banyak percobaan. Tunggu beberapa menit.',
        );
      case 'operation-not-allowed':
        return const AppException(
          code: emailSignInDisabledCode,
          message: 'Masuk dengan email belum aktif di server.',
        );
      default:
        return SupabaseErrorMapper.map(err);
    }
  }

  /// OAuth "Web client ID" of the Firebase project (Authentication → Google →
  /// Web SDK configuration). Needed by the native Android account picker to
  /// mint an ID token Firebase accepts; when empty the browser flow is used.
  static const String _googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
  );

  static bool _googleSignInReady = false;

  /// Returns a Google ID token from the native account picker, or `null`
  /// when the user closes the picker.
  Future<String?> _nativeGoogleIdToken() async {
    final google = GoogleSignIn.instance;
    if (!_googleSignInReady) {
      await google.initialize(serverClientId: _googleWebClientId);
      _googleSignInReady = true;
    }
    try {
      final account = await google.authenticate(
        scopeHint: const <String>['email'],
      );
      return account.authentication.idToken;
    } on GoogleSignInException catch (err) {
      // Android's Credential Manager reports several setup problems as
      // "canceled" too. Keep the real reason so it is visible in logcat and
      // can be told apart from the person closing the picker.
      final detail = err.description ?? '';
      final safeDetail = SensitiveRedactor.redact(detail, singleLine: true);
      debugPrint('GoogleSignIn ${err.code.name}: $safeDetail');
      if (err.code == GoogleSignInExceptionCode.canceled &&
          !_looksLikeSetupProblem(detail)) {
        return null;
      }
      throw AppException(
        code: 'GOOGLE_SIGN_IN_SETUP',
        message:
            'Login Google ditolak oleh HP ini${detail.isEmpty ? '' : ' ($detail)'}. '
            'Biasanya sidik jari SHA-1 aplikasi ini belum terdaftar di '
            'Firebase, atau Google Play Services perlu diperbarui.',
      );
    }
  }

  /// "Account reauth failed" ([16]) and developer-console errors ([10],
  /// [28444]) come back as cancellations but mean the app's SHA-1 or OAuth
  /// client is not set up for this build.
  static bool _looksLikeSetupProblem(String detail) {
    final d = detail.toLowerCase();
    return d.contains('reauth') ||
        d.contains('[16]') ||
        d.contains('[10]') ||
        d.contains('28444') ||
        d.contains('developer console') ||
        d.contains('developer_error');
  }

  /// Signs in a shared guard post phone anonymously before pairing via QR (F3.1).
  Future<AppResult<fb_auth.User>> signInAsPosDevice() async {
    try {
      final credential = await _auth.signInAnonymously();
      final user = credential.user;
      if (user == null) {
        return const AppFailure<fb_auth.User>(
          AppException(
            code: 'POS_AUTH_FAILED',
            message: 'Gagal mengaktifkan sesi HP pos.',
          ),
        );
      }
      final claimsRes = await ensureSupabaseClaims();
      if (claimsRes.isFailure) {
        return AppFailure<fb_auth.User>(claimsRes.errorOrNull!);
      }
      return AppSuccess<fb_auth.User>(user);
    } catch (err) {
      return AppFailure<fb_auth.User>(SupabaseErrorMapper.map(err));
    }
  }

  /// Completes a pending Web/PWA Google redirect sign-in (Safari iOS fallback)
  /// if the browser just returned from Google's OAuth page.
  Future<AppResult<fb_auth.User?>> consumePendingWebRedirect() async {
    if (!kIsWeb) return const AppSuccess<fb_auth.User?>(null);
    try {
      final redirectResult = await _auth.getRedirectResult();
      final user = redirectResult.user;
      if (user == null) return const AppSuccess<fb_auth.User?>(null);
      final claimsRes = await ensureSupabaseClaims();
      if (claimsRes.isFailure) {
        return AppFailure<fb_auth.User?>(claimsRes.errorOrNull!);
      }
      return AppSuccess<fb_auth.User?>(user);
    } catch (err) {
      return AppFailure<fb_auth.User?>(SupabaseErrorMapper.map(err));
    }
  }

  /// Signs out cleanly and deletes the current device's push token.
  /// Wrapped in short timeouts so sign-out never hangs when the device is offline.
  Future<void> signOut({String? fcmToken}) async {
    try {
      await pushService
          .unregisterCurrentToken(explicitToken: fcmToken)
          .timeout(const Duration(seconds: 3));
    } catch (err) {
      final safe = SensitiveRedactor.redact('$err', singleLine: true);
      debugPrint('Skip remote push token cleanup while offline: $safe');
    }
    try {
      await dataGateway.unsubscribeLiveEvents().timeout(
        const Duration(seconds: 2),
      );
    } catch (_) {
      // Ignore realtime socket teardown errors while offline.
    }
    if (_googleSignInReady) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Next sign-in still shows the account picker.
      }
    }
    await _auth.signOut();
  }
}
