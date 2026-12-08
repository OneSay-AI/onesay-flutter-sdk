import 'dart:convert';

import '../crypto/onesay_crypto.dart';
import 'generated/generated_spec.dart';
import 'onesay_error.dart';

/// Deterministic canonical JSON serializer for OneSay Consent contracts.
///
/// Guarantees:
/// - Object keys sorted by raw UTF-8 byte order (never locale-dependent or UTF-16 order).
/// - Strings escaped using canonical JSON control escapes plus `<`, `>`, `&`, U+2028, and U+2029.
/// - Zero extraneous whitespace; rejects unpaired UTF-16 surrogates, NaN, infinities,
///   and (by default for Consent payloads) negative or non-integer numbers.
abstract final class OneSayCanonicalJson {
  static const int _maxSafeInteger = 9007199254740991;

  /// Serializes an arbitrary JSON-compatible Dart value (`null`, `bool`, `int`, `double`,
  /// `String`, `List`, `Map<String, Object?>`) into deterministic canonical JSON.
  static String serialize(
    Object? value, {
    bool allowNegativeOrFloatingNumbers = false,
  }) {
    final StringBuffer output = StringBuffer();
    _appendCanonical(
      value,
      output,
      allowNegativeOrFloatingNumbers: allowNegativeOrFloatingNumbers,
    );
    return output.toString();
  }

  /// Parses raw JSON text and returns its canonical JSON representation.
  static String serializeJsonString(
    String rawJson, {
    bool allowNegativeOrFloatingNumbers = false,
  }) {
    if (!allowNegativeOrFloatingNumbers && _containsNegativeZeroLiteral(rawJson)) {
      throw OneSayError.invalidInput(
        'Canonical Consent JSON rejects negative zero literals.',
        code: OneSayErrorCode.consentRequestMismatch,
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      throw OneSayError.invalidInput('Input is not valid JSON for canonical serialization.');
    }
    return serialize(
      decoded,
      allowNegativeOrFloatingNumbers: allowNegativeOrFloatingNumbers,
    );
  }

  /// Compares two Dart strings by raw UTF-8 byte order (matching Go `string` byte order).
  static int compareUtf8Bytes(String a, String b) {
    final List<int> bytesA = utf8.encode(a);
    final List<int> bytesB = utf8.encode(b);
    final int minLen = bytesA.length < bytesB.length ? bytesA.length : bytesB.length;
    for (int i = 0; i < minLen; i++) {
      final int diff = bytesA[i] - bytesB[i];
      if (diff != 0) return diff;
    }
    return bytesA.length - bytesB.length;
  }

  static void _appendCanonical(
    Object? value,
    StringBuffer output, {
    required bool allowNegativeOrFloatingNumbers,
  }) {
    if (value == null) {
      output.write('null');
      return;
    }
    if (value is bool) {
      output.write(value ? 'true' : 'false');
      return;
    }
    if (value is int) {
      if (!allowNegativeOrFloatingNumbers && (value < 0 || value > _maxSafeInteger)) {
        throw OneSayError.invalidInput(
          'Canonical Consent JSON requires non-negative safe integers.',
          code: OneSayErrorCode.consentRequestMismatch,
        );
      }
      output.write(value.toString());
      return;
    }
    if (value is double) {
      if (!value.isFinite) {
        throw OneSayError.invalidInput(
          'Canonical JSON does not permit NaN or infinite numbers.',
          code: OneSayErrorCode.consentRequestMismatch,
        );
      }
      if (!allowNegativeOrFloatingNumbers) {
        final bool isNegativeZero = value == 0.0 && value.isNegative;
        if (isNegativeZero ||
            value < 0 ||
            value > _maxSafeInteger ||
            value.truncateToDouble() != value) {
          throw OneSayError.invalidInput(
            'Canonical Consent JSON requires non-negative safe integers.',
            code: OneSayErrorCode.consentRequestMismatch,
          );
        }
        output.write(value.toInt().toString());
        return;
      }
      if (value == 0.0) {
        output.write('0');
      } else if (value.truncateToDouble() == value &&
          value >= -_maxSafeInteger &&
          value <= _maxSafeInteger) {
        output.write(value.toInt().toString());
      } else {
        output.write(value.toString());
      }
      return;
    }
    if (value is String) {
      _appendEscapedString(value, output);
      return;
    }
    if (value is List<Object?>) {
      output.write('[');
      for (int i = 0; i < value.length; i++) {
        if (i > 0) output.write(',');
        _appendCanonical(
          value[i],
          output,
          allowNegativeOrFloatingNumbers: allowNegativeOrFloatingNumbers,
        );
      }
      output.write(']');
      return;
    }
    if (value is Map<Object?, Object?>) {
      final List<MapEntry<String, Object?>> entries = <MapEntry<String, Object?>>[];
      for (final MapEntry<Object?, Object?> entry in value.entries) {
        final Object? rawKey = entry.key;
        if (rawKey is! String) {
          throw OneSayError.invalidInput(
            'Canonical JSON object keys must be strings.',
            code: OneSayErrorCode.consentRequestMismatch,
          );
        }
        _validateNoUnpairedSurrogates(rawKey);
        entries.add(MapEntry<String, Object?>(rawKey, entry.value));
      }
      entries.sort((MapEntry<String, Object?> a, MapEntry<String, Object?> b) =>
          compareUtf8Bytes(a.key, b.key));
      output.write('{');
      for (int i = 0; i < entries.length; i++) {
        if (i > 0) output.write(',');
        _appendEscapedString(entries[i].key, output);
        output.write(':');
        _appendCanonical(
          entries[i].value,
          output,
          allowNegativeOrFloatingNumbers: allowNegativeOrFloatingNumbers,
        );
      }
      output.write('}');
      return;
    }
    throw OneSayError.invalidInput(
      'Unsupported value type for canonical JSON serialization: ${value.runtimeType}.',
      code: OneSayErrorCode.consentRequestMismatch,
    );
  }

  static void _validateNoUnpairedSurrogates(String text) {
    for (int i = 0; i < text.length; i++) {
      final int unit = text.codeUnitAt(i);
      if (unit >= 0xD800 && unit <= 0xDBFF) {
        if (i + 1 >= text.length) {
          throw OneSayError.invalidInput(
            'Canonical JSON string contains an unpaired high UTF-16 surrogate.',
            code: OneSayErrorCode.consentRequestMismatch,
          );
        }
        final int next = text.codeUnitAt(i + 1);
        if (next < 0xDC00 || next > 0xDFFF) {
          throw OneSayError.invalidInput(
            'Canonical JSON string contains an unpaired high UTF-16 surrogate.',
            code: OneSayErrorCode.consentRequestMismatch,
          );
        }
        i++;
      } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
        throw OneSayError.invalidInput(
          'Canonical JSON string contains an unpaired low UTF-16 surrogate.',
          code: OneSayErrorCode.consentRequestMismatch,
        );
      }
    }
  }

  static void _appendEscapedString(String text, StringBuffer output) {
    _validateNoUnpairedSurrogates(text);
    output.write('"');
    for (int i = 0; i < text.length; i++) {
      final int unit = text.codeUnitAt(i);
      if (unit >= 0xD800 && unit <= 0xDBFF) {
        // Valid surrogate pair already verified above.
        output.writeCharCode(unit);
        output.writeCharCode(text.codeUnitAt(i + 1));
        i++;
        continue;
      }
      switch (unit) {
        case 0x22:
          output.write(r'\"');
        case 0x5C:
          output.write(r'\\');
        case 0x08:
          output.write(r'\b');
        case 0x09:
          output.write(r'\t');
        case 0x0A:
          output.write(r'\n');
        case 0x0C:
          output.write(r'\f');
        case 0x0D:
          output.write(r'\r');
        case 0x3C:
          output.write(r'\u003c');
        case 0x3E:
          output.write(r'\u003e');
        case 0x26:
          output.write(r'\u0026');
        case 0x2028:
          output.write(r'\u2028');
        case 0x2029:
          output.write(r'\u2029');
        default:
          if (unit <= 0x1F) {
            final String hex = unit.toRadixString(16).padLeft(4, '0');
            output.write('\\u$hex');
          } else {
            output.writeCharCode(unit);
          }
      }
    }
    output.write('"');
  }

  /// Detects a raw JSON `-0` numeric token outside of string literals so Dart's
  /// `jsonDecode('-0') -> int(0)` cannot silently hide a negative zero.
  static bool _containsNegativeZeroLiteral(String rawJson) {
    bool inString = false;
    for (int i = 0; i < rawJson.length; i++) {
      final int unit = rawJson.codeUnitAt(i);
      if (inString) {
        if (unit == 0x5C) {
          i++;
        } else if (unit == 0x22) {
          inString = false;
        }
        continue;
      }
      if (unit == 0x22) {
        inString = true;
        continue;
      }
      if (unit == 0x2D && i + 1 < rawJson.length && rawJson.codeUnitAt(i + 1) == 0x30) {
        final bool afterIsDelimiter = i + 2 >= rawJson.length ||
            !_isAsciiDigit(rawJson.codeUnitAt(i + 2));
        if (afterIsDelimiter) {
          return true;
        }
      }
    }
    return false;
  }

  static bool _isAsciiDigit(int unit) => unit >= 0x30 && unit <= 0x39;
}

/// Computes canonical OneSay Consent action SHA-256 digests:
/// `sha256(utf8(domainPrefix + canonicalJson))`.
abstract final class OneSayConsentDigest {
  /// Default domain prefix prepended prior to SHA-256 hashing of canonical Consent payloads.
  static const String defaultDomainPrefix = 'onesay.consent.action.v1\n';

  /// Computes `sha256(utf8(domainPrefix + canonicalJson))` from a structured JSON value.
  static String compute(
    Object? value, {
    String domainPrefix = defaultDomainPrefix,
  }) {
    final String canonical = OneSayCanonicalJson.serialize(
      value,
      allowNegativeOrFloatingNumbers: false,
    );
    return computeFromCanonicalJson(canonical, domainPrefix: domainPrefix);
  }

  /// Computes `sha256(utf8(domainPrefix + canonicalJson))` from already-canonical JSON.
  static String computeFromCanonicalJson(
    String canonicalJson, {
    String domainPrefix = defaultDomainPrefix,
  }) {
    return OneSayCrypto.sha256StringHex('$domainPrefix$canonicalJson');
  }
}

/// Validator and total-order comparator for canonical positive signed-64-bit
/// authority revision strings (`"1"` .. `"9223372036854775807"`).
abstract final class OneSayAuthorityRevision {
  static const String maxRevision = '9223372036854775807';

  /// Returns `true` when [value] is a valid canonical authority revision string.
  static bool isValid(Object? value) {
    if (value is! String) return false;
    final int len = value.length;
    if (len == 0 || len > maxRevision.length) return false;
    final int first = value.codeUnitAt(0);
    if (first < 0x31 || first > 0x39) return false; // Must start with '1'..'9'
    for (int i = 1; i < len; i++) {
      final int c = value.codeUnitAt(i);
      if (c < 0x30 || c > 0x39) return false;
    }
    if (len == maxRevision.length && value.compareTo(maxRevision) > 0) {
      return false;
    }
    return true;
  }

  /// Validates and returns [value] as a canonical authority revision string.
  static String parse(Object? value) {
    if (!isValid(value)) {
      throw OneSayError.invalidInput(
        'Authority revision must be a canonical decimal integer string within 1..$maxRevision.',
      );
    }
    return value as String;
  }

  /// Parses a wire JSON fragment representing an authority revision.
  /// Strictly requires a single valid JSON string containing a canonical revision.
  static String parseWireJson(String rawJson) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      throw OneSayError.invalidInput('Authority revision wire JSON is malformed.');
    }
    return parse(decoded);
  }

  /// Compares two valid authority revisions numerically (`-1`, `0`, or `1`).
  /// Returns `null` if either revision is invalid.
  static int? tryCompare(Object? left, Object? right) {
    if (!isValid(left) || !isValid(right)) return null;
    final String a = left as String;
    final String b = right as String;
    if (a.length != b.length) {
      return a.length < b.length ? -1 : 1;
    }
    final int cmp = a.compareTo(b);
    return cmp < 0 ? -1 : (cmp > 0 ? 1 : 0);
  }
}
