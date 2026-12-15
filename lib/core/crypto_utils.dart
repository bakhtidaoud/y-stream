import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'constants.dart';

/// Digests used for the signed-in user's own session proof and local cache keys.
abstract final class CryptoUtils {
  static String sha1Hex(String value) {
    return sha1.convert(utf8.encode(value)).toString();
  }

  static String sha256Hex(String value) {
    return sha256.convert(utf8.encode(value)).toString();
  }

  /// SHA-1 of `"$timestamp $sapisid $origin"`, returned as YouTube's
  /// `timestamp_hash` SAPISIDHASH token.
  static String generateSapisidHash(
    String sapisid,
    String origin, {
    DateTime? now,
  }) {
    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    final hash = sha1Hex('$timestamp $sapisid $origin');
    return '${timestamp}_$hash';
  }

  /// Authorization header YouTube's web client sends for the signed-in user.
  static String sapisidAuthorization({
    required String sapisid,
    String? secure1pApisid,
    String? secure3pApisid,
    String origin = AppConstants.youtubeOrigin,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final parts = <String>[
      'SAPISIDHASH ${generateSapisidHash(sapisid, origin, now: clock)}',
    ];
    if (secure1pApisid != null && secure1pApisid.isNotEmpty) {
      parts.add(
        'SAPISID1PHASH ${generateSapisidHash(secure1pApisid, origin, now: clock)}',
      );
    }
    if (secure3pApisid != null && secure3pApisid.isNotEmpty) {
      parts.add(
        'SAPISID3PHASH ${generateSapisidHash(secure3pApisid, origin, now: clock)}',
      );
    }
    return parts.join(' ');
  }

  static String? cookieValue(String header, String name) {
    for (final part in header.split(';')) {
      final trimmed = part.trim();
      final index = trimmed.indexOf('=');
      if (index <= 0) continue;
      if (trimmed.substring(0, index) == name) {
        return trimmed.substring(index + 1);
      }
    }
    return null;
  }
}
