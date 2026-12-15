import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/constants.dart';
import '../core/crypto_utils.dart';
import '../models/user_profile_model.dart';

class SessionSnapshot {
  const SessionSnapshot({this.cookieHeader, this.sapisid, this.secure3pApisid});

  final String? cookieHeader;
  final String? sapisid;
  final String? secure3pApisid;

  static const empty = SessionSnapshot();

  bool get signedIn {
    if (sapisid != null && sapisid!.isNotEmpty) return true;
    if (secure3pApisid != null && secure3pApisid!.isNotEmpty) return true;
    return cookieHeader?.contains('LOGIN_INFO=') ?? false;
  }
}

/// Stores the Google session the user creates inside Y-STREAM's own WebView.
class AuthService extends ChangeNotifier {
  AuthService({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  SessionSnapshot _snapshot = SessionSnapshot.empty;
  UserProfileModel _profile = UserProfileModel.guest;
  Future<UserProfileModel> Function()? _profileLoader;

  SessionSnapshot get snapshot => _snapshot;
  UserProfileModel get profile => _profile;
  bool get isSignedIn => _snapshot.signedIn;

  void attachProfileLoader(Future<UserProfileModel> Function() loader) {
    _profileLoader = loader;
  }

  /// Reads `SAPISID` and `cookies` from encrypted storage, then the legacy header.
  /// A cached profile is applied before the live InnerTube sync.
  Future<void> restore() async {
    try {
      final stored = await Future.wait([
        _storage.read(key: AppConstants.sapisidStorageKey),
        _storage.read(key: AppConstants.cookiesStorageKey),
        _storage.read(key: AppConstants.sessionCookieKey),
        _storage.read(key: AppConstants.profileCacheKey),
      ]);
      _apply(_mergeStoredSession(stored[0], stored[1], stored[2]));
      final cached = _cachedProfile(stored[3]);
      if (_snapshot.signedIn) {
        _profile =
            cached ?? const UserProfileModel(signedIn: true, name: 'Signed in');
      }
    } catch (error) {
      debugPrint('Session restore skipped: $error');
      _apply(null);
    }
    if (!_snapshot.signedIn) _profile = UserProfileModel.guest;
    notifyListeners();
    if (_snapshot.signedIn) unawaited(refreshProfile());
  }

  Future<void> saveSession(
    String cookieHeader, {
    String? sapisid,
    String? loginInfo,
    String? sid,
    String? hsid,
  }) async {
    if (!sessionLooksSignedIn(cookieHeader)) {
      throw StateError('Sign-in did not return a YouTube session.');
    }
    final resolvedSapisid = (sapisid != null && sapisid.isNotEmpty)
        ? sapisid
        : CryptoUtils.cookieValue(cookieHeader, 'SAPISID');
    final resolvedLogin =
        loginInfo ?? CryptoUtils.cookieValue(cookieHeader, 'LOGIN_INFO');
    final resolvedSid = sid ?? CryptoUtils.cookieValue(cookieHeader, 'SID');
    final resolvedHsid = hsid ?? CryptoUtils.cookieValue(cookieHeader, 'HSID');
    await Future.wait([
      _storage.write(key: AppConstants.cookiesStorageKey, value: cookieHeader),
      _storage.write(key: AppConstants.sessionCookieKey, value: cookieHeader),
      _writeCookie(AppConstants.sapisidStorageKey, resolvedSapisid),
      _writeCookie(AppConstants.loginInfoStorageKey, resolvedLogin),
      _writeCookie(AppConstants.sidStorageKey, resolvedSid),
      _writeCookie(AppConstants.hsidStorageKey, resolvedHsid),
    ]);
    _apply(cookieHeader);
    notifyListeners();
    await refreshProfile();
  }

  /// Pulls the live WebView jar so a later Google cookie cannot keep
  /// hiding the YouTube session that was saved at sign-in.
  Future<void> syncWebViewCookies() async {
    if (!_snapshot.signedIn) return;
    try {
      final fresh = await readWebViewCookies();
      if (fresh == null || !sessionLooksSignedIn(fresh)) return;
      if (fresh == _snapshot.cookieHeader) return;
      final sapisid = CryptoUtils.cookieValue(fresh, 'SAPISID');
      final loginInfo = CryptoUtils.cookieValue(fresh, 'LOGIN_INFO');
      final sid = CryptoUtils.cookieValue(fresh, 'SID');
      final hsid = CryptoUtils.cookieValue(fresh, 'HSID');
      await Future.wait([
        _storage.write(key: AppConstants.cookiesStorageKey, value: fresh),
        _storage.write(key: AppConstants.sessionCookieKey, value: fresh),
        _writeCookie(AppConstants.sapisidStorageKey, sapisid),
        _writeCookie(AppConstants.loginInfoStorageKey, loginInfo),
        _writeCookie(AppConstants.sidStorageKey, sid),
        _writeCookie(AppConstants.hsidStorageKey, hsid),
      ]);
      _apply(fresh);
    } catch (error) {
      debugPrint('Cookie sync skipped: $error');
    }
  }

  Future<void> refreshProfile() async {
    if (_snapshot.signedIn) await syncWebViewCookies();
    final loader = _profileLoader;
    if (!_snapshot.signedIn || loader == null) {
      _profile = _snapshot.signedIn
          ? const UserProfileModel(signedIn: true, name: 'Signed in')
          : UserProfileModel.guest;
      notifyListeners();
      return;
    }
    try {
      final fresh = await loader();
      final freshName = fresh.name?.trim();
      final cachedName = _profile.name?.trim();
      final placeholder =
          freshName == null || freshName.isEmpty || freshName == 'Signed in';
      final cached =
          cachedName != null &&
          cachedName.isNotEmpty &&
          cachedName != 'Signed in';
      if (!(placeholder && cached)) {
        _profile = fresh;
        await _writeProfileCache(_profile);
      }
    } catch (error) {
      debugPrint('Profile refresh failed: $error');
      if (_profile.name == null || _profile.name!.trim().isEmpty) {
        _profile = const UserProfileModel(signedIn: true, name: 'Signed in');
      }
    }
    notifyListeners();
  }

  Future<void> signOut() async {
    try {
      await _storage.deleteAll();
    } catch (error) {
      debugPrint('Session delete failed: $error');
      try {
        await Future.wait([
          _storage.delete(key: AppConstants.sessionCookieKey),
          _storage.delete(key: AppConstants.cookiesStorageKey),
          _storage.delete(key: AppConstants.sapisidStorageKey),
          _storage.delete(key: AppConstants.loginInfoStorageKey),
          _storage.delete(key: AppConstants.sidStorageKey),
          _storage.delete(key: AppConstants.hsidStorageKey),
          _storage.delete(key: AppConstants.profileCacheKey),
        ]);
      } catch (fallback) {
        debugPrint('Session key delete failed: $fallback');
      }
    }
    try {
      await const MethodChannel(AppConstants.sessionChannel)
          .invokeMethod<void>('clearCookies');
    } catch (error) {
      debugPrint('WebView cookie clear skipped: $error');
    }
    _apply(null);
    _profile = UserProfileModel.guest;
    notifyListeners();
  }

  Future<String?> readWebViewCookies() async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    final value = await const MethodChannel(AppConstants.sessionChannel)
        .invokeMethod<String>('readCookies');
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  void _apply(String? cookieHeader) {
    if (cookieHeader == null || cookieHeader.isEmpty) {
      _snapshot = SessionSnapshot.empty;
      return;
    }
    _snapshot = SessionSnapshot(
      cookieHeader: cookieHeader,
      sapisid: CryptoUtils.cookieValue(cookieHeader, 'SAPISID'),
      secure3pApisid: CryptoUtils.cookieValue(
        cookieHeader,
        '__Secure-3PAPISID',
      ),
    );
  }

  Future<void> _writeCookie(String key, String? value) {
    if (value == null || value.isEmpty) return _storage.delete(key: key);
    return _storage.write(key: key, value: value);
  }

  Future<void> _writeProfileCache(UserProfileModel profile) async {
    if (!profile.signedIn) {
      await _storage.delete(key: AppConstants.profileCacheKey);
      return;
    }
    try {
      await _storage.write(
        key: AppConstants.profileCacheKey,
        value: jsonEncode(profile.toCache()),
      );
    } catch (error) {
      debugPrint('Profile cache skipped: $error');
    }
  }

  UserProfileModel? _cachedProfile(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return UserProfileModel.fromCache(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }
}

String? _mergeStoredSession(String? sapisid, String? cookies, String? legacy) {
  final header = (cookies != null && cookies.isNotEmpty) ? cookies : legacy;
  if (header == null || header.isEmpty) {
    if (sapisid == null || sapisid.isEmpty) return null;
    return 'SAPISID=$sapisid';
  }
  if (sapisid == null || sapisid.isEmpty || header.contains('SAPISID=')) {
    return header;
  }
  return '$header; SAPISID=$sapisid';
}

bool sessionLooksSignedIn(String cookies) {
  return cookies.contains('SAPISID=') ||
      cookies.contains('__Secure-3PAPISID=') ||
      cookies.contains('LOGIN_INFO=');
}
