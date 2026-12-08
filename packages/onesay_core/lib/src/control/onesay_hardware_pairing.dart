import 'dart:convert';

import 'generated/generated_spec.dart';
import 'onesay_error.dart';

/// Parsed result of a hardware companion QR pairing URL (RFC 8628 single-device pairing flow).
final class ParsedPairingQrCode {
  ParsedPairingQrCode({
    required this.url,
    required this.host,
    required this.path,
    required this.userCode,
  }) : formattedUserCode = userCode.length >= 6
            ? '${userCode.substring(0, 3)}-${userCode.substring(3)}'
            : userCode;

  final Uri url;
  final String host;
  final String path;

  /// Normalized 6-character uppercase Crockford Base32 user code.
  final String userCode;

  /// Human-readable `XXX-XXX` pairing code format.
  final String formattedUserCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ParsedPairingQrCode &&
          other.url == url &&
          other.host == host &&
          other.path == path &&
          other.userCode == userCode);

  @override
  int get hashCode => Object.hash(url, host, path, userCode);
}

/// Strict RFC 8628 hardware companion pairing helpers:
/// Crockford Base32 6-character code normalization, QR URL parsing with duplicate
/// parameter rejection, and recursive zero-secret response verification.
abstract final class OneSayHardwarePairing {
  static const int codeLength = 6;
  static const int maxQrUrlLength = 2048;

  /// Secret field names that MUST NEVER appear in companion pairing lookup/claim/list responses.
  static const Set<String> forbiddenSecretFieldNames = <String>{
    'device_secret',
    'device_code',
    'provisioning_code',
    'secret_hash',
  };

  /// Accepted QR URL pathnames (normalized without trailing slash).
  static const Set<String> supportedPaths = <String>{
    '/pair',
    '/cloud/pair',
  };

  static const Set<int> _separators = <int>{
    0x20, // space
    0x09, // tab
    0x0D, // CR
    0x0A, // LF
    0x2D, // hyphen-minus
    0x5F, // underscore
    0x00B7, // middle dot
    0x2022, // bullet
    0x2027, // hyphenation point
    0x2219, // mathematical bullet symbol
    0x2013, // en dash
    0x2014, // em dash
    0xFF0D, // fullwidth hyphen-minus
  };

  static const String _crockfordAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static final String _legacyForbiddenDomain = <String>['onesay', 'io'].join('.');

  /// Normalizes a 6-character Crockford Base32 hardware pairing code:
  /// - Strips spaces, hyphens, underscores, middle dots, bullets, and dashes.
  /// - Uppercases ASCII letters and maps visual lookalikes (`O -> 0`, `I -> 1`, `L -> 1`).
  /// - Strictly rejects `U`, non-Crockford characters, and lengths other than 6.
  static String normalizePairingUserCode(String raw) {
    final StringBuffer out = StringBuffer();
    for (final int rune in raw.runes) {
      if (_separators.contains(rune)) {
        continue;
      }
      if (rune > 0x7F) {
        throw OneSayError.invalidInput(
          'Hardware pairing code must contain only Crockford Base32 ASCII characters.',
          code: OneSayErrorCode.pairingCodeInvalid,
        );
      }
      int code = rune;
      if (code >= 0x61 && code <= 0x7A) {
        code -= 32; // ASCII lowercase -> uppercase
      }
      if (code == 0x4F) {
        code = 0x30; // 'O' -> '0'
      } else if (code == 0x49 || code == 0x4C) {
        code = 0x31; // 'I', 'L' -> '1'
      }
      final String ch = String.fromCharCode(code);
      if (!_crockfordAlphabet.contains(ch)) {
        throw OneSayError.invalidInput(
          'Hardware pairing code contains an invalid character (note: U is not valid in Crockford Base32).',
          code: OneSayErrorCode.pairingCodeInvalid,
        );
      }
      out.write(ch);
      if (out.length > codeLength) {
        throw OneSayError.invalidInput(
          'Hardware pairing code must be exactly $codeLength characters.',
          code: OneSayErrorCode.pairingCodeInvalid,
        );
      }
    }
    if (out.length != codeLength) {
      throw OneSayError.invalidInput(
        'Hardware pairing code must be exactly $codeLength characters.',
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }
    return out.toString();
  }

  /// Formats a valid 6-character pairing code as `XXX-XXX`.
  static String formatPairingUserCode(String raw) {
    final String normalized = normalizePairingUserCode(raw);
    return '${normalized.substring(0, 3)}-${normalized.substring(3)}';
  }

  /// Parses and validates a hardware pairing QR URL (`/pair?code=...` or `/cloud/pair/?code=...`).
  /// - Enforces HTTPS (or HTTP strictly on loopback hosts `localhost`, `127.0.0.1`, `::1`).
  /// - Rejects embedded URL credentials, retired legacy domains, duplicate `code`/`user_code`
  ///   query parameters, unsupported paths, and invalid Crockford Base32 codes.
  /// - Supports optional [allowedHosts] pinning for multi-region or custom portals.
  static ParsedPairingQrCode parsePairingQrUrl(
    String rawUrl, {
    Set<String>? allowedHosts,
  }) {
    final String trimmed = rawUrl.trim();
    if (trimmed.isEmpty || trimmed.length > maxQrUrlLength) {
      throw OneSayError.invalidInput(
        'Pairing QR URL is empty or too long.',
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }
    for (int i = 0; i < trimmed.length; i++) {
      final int unit = trimmed.codeUnitAt(i);
      if (unit < 0x20 || unit == 0x7F || unit == 0x20) {
        throw OneSayError.invalidInput(
          'Pairing QR URL contains invalid whitespace or control characters.',
          code: OneSayErrorCode.pairingCodeInvalid,
        );
      }
    }
    if (trimmed.contains('#')) {
      throw OneSayError.invalidInput(
        'Pairing QR URL must not contain a URL fragment (#...).',
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }

    final int schemeSep = trimmed.indexOf('://');
    if (schemeSep > 0) {
      final int afterScheme = schemeSep + 3;
      final int pathStart = trimmed.indexOf('/', afterScheme);
      final int queryStart = trimmed.indexOf('?', afterScheme);
      int authEnd = trimmed.length;
      if (pathStart != -1 && pathStart < authEnd) authEnd = pathStart;
      if (queryStart != -1 && queryStart < authEnd) authEnd = queryStart;
      if (trimmed.substring(afterScheme, authEnd).contains('@')) {
        throw OneSayError.invalidInput(
          'Pairing QR URL must not contain embedded credentials.',
          code: OneSayErrorCode.pairingCodeInvalid,
        );
      }
    }

    final Uri? parsed = Uri.tryParse(trimmed);
    if (parsed == null || !parsed.hasScheme || !parsed.hasAuthority || parsed.host.isEmpty) {
      throw OneSayError.invalidInput(
        'Pairing QR URL is malformed.',
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }
    if (parsed.hasFragment) {
      throw OneSayError.invalidInput(
        'Pairing QR URL must not contain a URL fragment (#...).',
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }
    if (parsed.userInfo.isNotEmpty || parsed.authority.contains('@')) {
      throw OneSayError.invalidInput(
        'Pairing QR URL must not contain embedded credentials.',
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }

    final String scheme = parsed.scheme.toLowerCase();
    final String host = parsed.host.toLowerCase();
    String hostNoDots = host;
    while (hostNoDots.endsWith('.')) {
      hostNoDots = hostNoDots.substring(0, hostNoDots.length - 1);
    }
    if (hostNoDots == _legacyForbiddenDomain ||
        hostNoDots.endsWith('.$_legacyForbiddenDomain')) {
      throw OneSayError.invalidInput(
        'Pairing QR URL must not target a retired legacy domain.',
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }

    final bool isLoopback =
        host == 'localhost' || host == '127.0.0.1' || host == '::1' || host == '[::1]';
    if (!(scheme == 'https' || (scheme == 'http' && isLoopback))) {
      throw OneSayError.invalidInput(
        'Pairing QR URL must use HTTPS (or loopback HTTP for local development).',
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }

    if (allowedHosts != null) {
      final Set<String> normalizedAllowed =
          allowedHosts.map((String h) => h.trim().toLowerCase()).toSet();
      if (!normalizedAllowed.contains(host)) {
        throw OneSayError.invalidInput(
          "Pairing QR URL host '$host' is not in the configured allowed host list.",
          code: OneSayErrorCode.pairingCodeInvalid,
        );
      }
    }

    String normalizedPath = parsed.path;
    while (normalizedPath.length > 1 && normalizedPath.endsWith('/')) {
      normalizedPath = normalizedPath.substring(0, normalizedPath.length - 1);
    }
    if (!supportedPaths.contains(normalizedPath)) {
      throw OneSayError.invalidInput(
        "Pairing QR URL path '${parsed.path}' must be '/pair' or '/cloud/pair/'.",
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }

    // Parse raw query pairs directly so duplicate `?code=...&code=...` or
    // mixed `?code=...&user_code=...` parameters are ALWAYS rejected fail-closed.
    final List<String> codeValues = <String>[];
    if (parsed.hasQuery && parsed.query.isNotEmpty) {
      for (final String pair in parsed.query.split('&')) {
        if (pair.isEmpty) continue;
        final int eq = pair.indexOf('=');
        final String rawName = eq == -1 ? pair : pair.substring(0, eq);
        final String rawVal = eq == -1 ? '' : pair.substring(eq + 1);
        final String decodedName;
        final String decodedVal;
        try {
          decodedName = Uri.decodeQueryComponent(rawName);
          decodedVal = Uri.decodeQueryComponent(rawVal);
        } on ArgumentError {
          throw OneSayError.invalidInput(
            'Pairing QR URL contains malformed percent-encoding.',
            code: OneSayErrorCode.pairingCodeInvalid,
          );
        }
        if (decodedName == 'code' || decodedName == 'user_code') {
          codeValues.add(decodedVal);
        }
      }
    }

    if (codeValues.length != 1 || codeValues.first.isEmpty) {
      throw OneSayError.invalidInput(
        "Pairing QR URL must contain exactly one non-empty 'code' or 'user_code' query parameter.",
        code: OneSayErrorCode.pairingCodeInvalid,
      );
    }

    final String normalizedCode = normalizePairingUserCode(codeValues.first);
    return ParsedPairingQrCode(
      url: parsed,
      host: host,
      path: normalizedPath,
      userCode: normalizedCode,
    );
  }

  /// Recursively verifies that raw UTF-8 JSON bytes from a companion pairing response
  /// contain ZERO forbidden secret fields (`device_secret`, `device_code`,
  /// `provisioning_code`, `secret_hash`).
  static void assertNoForbiddenSecretFieldsInBytes(List<int> rawResponseBytes) {
    if (rawResponseBytes.isEmpty) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(rawResponseBytes));
    } on FormatException {
      throw OneSayError.responseInvalid('Companion pairing response is not valid JSON.');
    }
    assertNoForbiddenSecretFields(decoded);
  }

  /// Recursively verifies that a decoded JSON value contains ZERO forbidden secret fields.
  static void assertNoForbiddenSecretFields(Object? value) {
    if (value is Map<Object?, Object?>) {
      for (final MapEntry<Object?, Object?> entry in value.entries) {
        final String key = entry.key.toString();
        if (forbiddenSecretFieldNames.contains(key)) {
          throw OneSayError(
            code: OneSayErrorCode.messageInvalid,
            rawCode: OneSayErrorCode.messageInvalid.wireCode,
            message:
                "Companion pairing response unexpectedly contained forbidden secret field '$key'.",
            type: 'sdk.pairing_secret_violation',
            isRetryable: false,
          );
        }
        assertNoForbiddenSecretFields(entry.value);
      }
    } else if (value is List<Object?>) {
      for (final Object? element in value) {
        assertNoForbiddenSecretFields(element);
      }
    }
  }
}
