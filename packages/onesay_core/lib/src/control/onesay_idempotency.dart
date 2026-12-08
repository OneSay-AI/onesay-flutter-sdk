import 'dart:math';

import 'generated/generated_spec.dart';
import 'onesay_error.dart';

/// Validation and generation helpers for canonical HTTP `Idempotency-Key` headers.
/// Matches `#/components/parameters/IdempotencyKey/schema`:
/// 8 to 255 ASCII characters restricted to `[A-Za-z0-9._:-]`.
abstract final class OneSayIdempotency {
  static const int minLength = 8;
  static const int maxLength = 255;

  static final Random _secureRandom = Random.secure();

  /// Returns `true` when [key] strictly satisfies the canonical OpenAPI `Idempotency-Key` schema.
  static bool isValid(String? key) {
    if (key == null) return false;
    final int length = key.length;
    if (length < minLength || length > maxLength) {
      return false;
    }
    for (int i = 0; i < length; i++) {
      final int code = key.codeUnitAt(i);
      final bool isDigit = code >= 0x30 && code <= 0x39;
      final bool isUpper = code >= 0x41 && code <= 0x5A;
      final bool isLower = code >= 0x61 && code <= 0x7A;
      final bool isPunct = code == 0x2E || code == 0x5F || code == 0x3A || code == 0x2D;
      if (!(isDigit || isUpper || isLower || isPunct)) {
        return false;
      }
    }
    return true;
  }

  /// Validates an `Idempotency-Key` or throws a non-retryable [OneSayError].
  static String validate(String? key) {
    if (key == null || !isValid(key)) {
      throw OneSayError.invalidInput(
        '${OneSaySpecMetadata.idempotencyKeyHeader} must be $minLength..$maxLength ASCII characters matching [A-Za-z0-9._:-]+.',
      );
    }
    return key;
  }

  /// Generates a cryptographically random RFC 4122 UUIDv4-backed idempotency key
  /// that always passes canonical validation.
  static String generate({String prefix = 'onesay'}) {
    final StringBuffer sanitized = StringBuffer();
    for (int i = 0; i < prefix.length && sanitized.length < 32; i++) {
      final int code = prefix.codeUnitAt(i);
      final bool allowed = (code >= 0x30 && code <= 0x39) ||
          (code >= 0x41 && code <= 0x5A) ||
          (code >= 0x61 && code <= 0x7A) ||
          code == 0x2D ||
          code == 0x5F;
      if (allowed) {
        sanitized.writeCharCode(code);
      }
    }
    final String effectivePrefix = sanitized.isEmpty ? 'onesay' : sanitized.toString();
    return '$effectivePrefix-${_randomUuidV4()}';
  }

  /// Derives the deterministic room-preparation retry key `<baseKey>:ready-<attempt>`
  /// for HTTP 202 polling.
  static String deriveRoomPreparationKey({
    required String baseKey,
    required int attempt,
  }) {
    final String validBase = validate(baseKey);
    if (attempt < 1) {
      throw OneSayError.invalidInput('Room preparation attempt number must be >= 1.');
    }
    return validate('$validBase:ready-$attempt');
  }

  static String _randomUuidV4() {
    final List<int> bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    const String hex = '0123456789abcdef';
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < 16; i++) {
      if (i == 4 || i == 6 || i == 8 || i == 10) {
        out.write('-');
      }
      final int b = bytes[i];
      out.write(hex[b >>> 4]);
      out.write(hex[b & 0x0f]);
    }
    return out.toString();
  }
}
