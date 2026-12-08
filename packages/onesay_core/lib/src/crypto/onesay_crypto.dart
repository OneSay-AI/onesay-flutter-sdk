import 'dart:convert';
import 'dart:typed_data';

/// Pure Dart RFC 6234 SHA-256, RFC 2104 HMAC-SHA256, and RFC 5869 HKDF-SHA256
/// cryptographic primitives with zero external package dependencies.
abstract final class OneSayCrypto {
  static const int sha256DigestLength = 32;
  static const int sha256BlockLength = 64;
  static const int hkdfMaxOutputLength = 255 * sha256DigestLength;

  static const List<int> _k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
    0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
    0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
    0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
    0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  /// Computes the 32-byte FIPS 180-4 / RFC 6234 SHA-256 digest of [data].
  static Uint8List sha256(List<int> data) {
    final int messageLen = data.length;
    final int paddedLen = ((messageLen + 9 + 63) ~/ 64) * 64;
    final Uint8List padded = Uint8List(paddedLen);
    for (int i = 0; i < messageLen; i++) {
      padded[i] = data[i] & 0xff;
    }
    padded[messageLen] = 0x80;

    // 64-bit big-endian bit length, computed safely for 32-bit/53-bit targets.
    final int bitLenHi = messageLen ~/ 0x20000000;
    final int bitLenLo = (messageLen << 3) & 0xffffffff;
    padded[paddedLen - 8] = (bitLenHi >>> 24) & 0xff;
    padded[paddedLen - 7] = (bitLenHi >>> 16) & 0xff;
    padded[paddedLen - 6] = (bitLenHi >>> 8) & 0xff;
    padded[paddedLen - 5] = bitLenHi & 0xff;
    padded[paddedLen - 4] = (bitLenLo >>> 24) & 0xff;
    padded[paddedLen - 3] = (bitLenLo >>> 16) & 0xff;
    padded[paddedLen - 2] = (bitLenLo >>> 8) & 0xff;
    padded[paddedLen - 1] = bitLenLo & 0xff;

    int h0 = 0x6a09e667;
    int h1 = 0xbb67ae85;
    int h2 = 0x3c6ef372;
    int h3 = 0xa54ff53a;
    int h4 = 0x510e527f;
    int h5 = 0x9b05688c;
    int h6 = 0x1f83d9ab;
    int h7 = 0x5be0cd19;

    final Uint32List w = Uint32List(64);
    for (int chunk = 0; chunk < paddedLen; chunk += 64) {
      for (int i = 0; i < 16; i++) {
        final int j = chunk + i * 4;
        w[i] = ((padded[j] << 24) |
                (padded[j + 1] << 16) |
                (padded[j + 2] << 8) |
                padded[j + 3]) &
            0xffffffff;
      }
      for (int i = 16; i < 64; i++) {
        final int w15 = w[i - 15];
        final int w2 = w[i - 2];
        final int s0 = _rotr(w15, 7) ^ _rotr(w15, 18) ^ (w15 >>> 3);
        final int s1 = _rotr(w2, 17) ^ _rotr(w2, 19) ^ (w2 >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      int a = h0;
      int b = h1;
      int c = h2;
      int d = h3;
      int e = h4;
      int f = h5;
      int g = h6;
      int h = h7;

      for (int i = 0; i < 64; i++) {
        final int s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final int ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final int temp1 = (h + s1 + ch + _k[i] + w[i]) & 0xffffffff;
        final int s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final int maj = (a & b) ^ (a & c) ^ (b & c);
        final int temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    zeroizeBytes(padded);
    for (int i = 0; i < w.length; i++) {
      w[i] = 0;
    }

    final Uint8List digest = Uint8List(sha256DigestLength);
    final List<int> words = <int>[h0, h1, h2, h3, h4, h5, h6, h7];
    for (int i = 0; i < 8; i++) {
      final int word = words[i];
      digest[i * 4] = (word >>> 24) & 0xff;
      digest[i * 4 + 1] = (word >>> 16) & 0xff;
      digest[i * 4 + 2] = (word >>> 8) & 0xff;
      digest[i * 4 + 3] = word & 0xff;
    }
    return digest;
  }

  /// Computes the lowercase 64-character hex SHA-256 digest of [data].
  static String sha256Hex(List<int> data) => bytesToHex(sha256(data));

  /// Computes the lowercase 64-character hex SHA-256 digest of a UTF-8 [text].
  static String sha256StringHex(String text) => sha256Hex(utf8.encode(text));

  /// Computes the 32-byte RFC 2104 HMAC-SHA256 tag for [key] and [message].
  static Uint8List hmacSha256(List<int> key, List<int> message) {
    final Uint8List keyBlock = Uint8List(sha256BlockLength);
    if (key.length > sha256BlockLength) {
      final Uint8List hashedKey = sha256(key);
      keyBlock.setRange(0, sha256DigestLength, hashedKey);
      zeroizeBytes(hashedKey);
    } else {
      for (int i = 0; i < key.length; i++) {
        keyBlock[i] = key[i] & 0xff;
      }
    }

    final Uint8List innerInput = Uint8List(sha256BlockLength + message.length);
    final Uint8List outerInput = Uint8List(sha256BlockLength + sha256DigestLength);
    for (int i = 0; i < sha256BlockLength; i++) {
      innerInput[i] = keyBlock[i] ^ 0x36;
      outerInput[i] = keyBlock[i] ^ 0x5c;
    }
    for (int i = 0; i < message.length; i++) {
      innerInput[sha256BlockLength + i] = message[i] & 0xff;
    }

    final Uint8List innerDigest = sha256(innerInput);
    outerInput.setRange(sha256BlockLength, outerInput.length, innerDigest);
    final Uint8List tag = sha256(outerInput);

    zeroizeBytes(keyBlock);
    zeroizeBytes(innerInput);
    zeroizeBytes(innerDigest);
    zeroizeBytes(outerInput);
    return tag;
  }

  /// Computes the lowercase 64-character hex RFC 2104 HMAC-SHA256 tag.
  static String hmacSha256Hex(List<int> key, List<int> message) =>
      bytesToHex(hmacSha256(key, message));

  /// RFC 5869 HKDF-Extract using SHA-256.
  static Uint8List hkdfExtract({
    required List<int> ikm,
    List<int>? salt,
  }) {
    final List<int> effectiveSalt =
        (salt == null || salt.isEmpty) ? Uint8List(sha256DigestLength) : salt;
    return hmacSha256(effectiveSalt, ikm);
  }

  /// RFC 5869 HKDF-Expand using SHA-256.
  static Uint8List hkdfExpand({
    required List<int> prk,
    List<int> info = const <int>[],
    required int length,
  }) {
    if (prk.length < sha256DigestLength) {
      throw ArgumentError.value(
        prk.length,
        'prk',
        'HKDF-Expand PRK must be at least $sha256DigestLength bytes.',
      );
    }
    if (length < 0 || length > hkdfMaxOutputLength) {
      throw ArgumentError.value(
        length,
        'length',
        'HKDF-Expand output length must be within 0..$hkdfMaxOutputLength.',
      );
    }
    if (length == 0) {
      return Uint8List(0);
    }

    final int blocks = (length + sha256DigestLength - 1) ~/ sha256DigestLength;
    final Uint8List okm = Uint8List(length);
    Uint8List previous = Uint8List(0);
    int written = 0;

    for (int counter = 1; counter <= blocks; counter++) {
      final Uint8List input = Uint8List(previous.length + info.length + 1);
      input.setRange(0, previous.length, previous);
      for (int i = 0; i < info.length; i++) {
        input[previous.length + i] = info[i] & 0xff;
      }
      input[input.length - 1] = counter;

      final Uint8List nextBlock = hmacSha256(prk, input);
      zeroizeBytes(input);
      zeroizeBytes(previous);

      final int copyLen =
          (length - written) < sha256DigestLength ? (length - written) : sha256DigestLength;
      okm.setRange(written, written + copyLen, nextBlock);
      written += copyLen;
      previous = nextBlock;
    }

    zeroizeBytes(previous);
    return okm;
  }

  /// One-shot RFC 5869 HKDF-SHA256 derivation (`Extract` followed by `Expand`).
  static Uint8List hkdfSha256({
    required List<int> ikm,
    List<int>? salt,
    List<int> info = const <int>[],
    required int length,
  }) {
    final Uint8List prk = hkdfExtract(ikm: ikm, salt: salt);
    try {
      return hkdfExpand(prk: prk, info: info, length: length);
    } finally {
      zeroizeBytes(prk);
    }
  }

  /// Converts [bytes] to a lowercase hexadecimal string.
  static String bytesToHex(List<int> bytes) {
    const String alphabet = '0123456789abcdef';
    final StringBuffer buffer = StringBuffer();
    for (final int raw in bytes) {
      final int b = raw & 0xff;
      buffer.write(alphabet[b >>> 4]);
      buffer.write(alphabet[b & 0x0f]);
    }
    return buffer.toString();
  }

  /// Constant-time comparison of two byte sequences.
  static bool constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= (a[i] ^ b[i]) & 0xff;
    }
    return diff == 0;
  }

  /// Overwrites every byte in [buffer] with `0`.
  static void zeroizeBytes(Uint8List buffer) {
    for (int i = 0; i < buffer.length; i++) {
      buffer[i] = 0;
    }
  }

  static int _rotr(int value, int count) =>
      ((value >>> count) | ((value << (32 - count)) & 0xffffffff)) & 0xffffffff;
}
