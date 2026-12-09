import 'package:flutter/foundation.dart';

/// Explicit error type for domain, data, and UI layers.
@immutable
class AppException implements Exception {
  const AppException({required this.code, required this.message, this.cause});

  final String code;
  final String message;
  final Object? cause;

  @override
  String toString() => 'AppException($code): $message';
}

/// Explicit outcome wrapper — never return silent `null` on operational failures.
@immutable
sealed class AppResult<T> {
  const AppResult();

  bool get isSuccess => this is AppSuccess<T>;
  bool get isFailure => this is AppFailure<T>;

  T? get valueOrNull => switch (this) {
        AppSuccess<T>(value: final v) => v,
        AppFailure<T>() => null,
      };

  AppException? get errorOrNull => switch (this) {
        AppSuccess<T>() => null,
        AppFailure<T>(error: final e) => e,
      };

  R fold<R>({
    required R Function(T value) onSuccess,
    required R Function(AppException error) onFailure,
  }) {
    return switch (this) {
      AppSuccess<T>(value: final v) => onSuccess(v),
      AppFailure<T>(error: final e) => onFailure(e),
    };
  }
}

@immutable
final class AppSuccess<T> extends AppResult<T> {
  const AppSuccess(this.value);

  final T value;
}

@immutable
final class AppFailure<T> extends AppResult<T> {
  const AppFailure(this.error);

  final AppException error;
}
