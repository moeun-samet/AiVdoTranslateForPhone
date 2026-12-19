import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';

class LicenseStatus {
  final bool isValid;
  final String message;
  final String? key;
  final String? durCode;
  final int? activatedAt;
  final int? expiresAt;
  final int remainingSeconds;

  const LicenseStatus({
    required this.isValid,
    required this.message,
    this.key,
    this.durCode,
    this.activatedAt,
    this.expiresAt,
    this.remainingSeconds = 0,
  });

  String get formattedRemaining {
    if (!isValid) return 'Not Activated';
    if (durCode == 'LIFE') return 'Lifetime (គ្មានកំណត់)';
    return _formatSec(remainingSeconds);
  }

  /// Live remaining duration string computed against [nowSec] (for 1s ticker UI).
  String formatRemainingAt(int nowSec) {
    if (!isValid) return 'Not Activated';
    if (durCode == 'LIFE') return 'Lifetime (គ្មានកំណត់)';
    final rem = expiresAt != null ? (expiresAt! - nowSec) : remainingSeconds;
    return _formatSec(rem);
  }

  static String _formatSec(int totalSec) {
    if (totalSec <= 0) return 'Expired (ផុតកំណត់)';
    final days = totalSec ~/ 86400;
    final hours = (totalSec % 86400) ~/ 3600;
    final mins = (totalSec % 3600) ~/ 60;
    final secs = totalSec % 60;
    final sPad = secs.toString().padLeft(2, '0');
    final mPad = mins.toString().padLeft(2, '0');
    if (days > 0) return '$days ថ្ងៃ $hours ម៉ោង $mPad នាទី $sPad វិនាទី';
    if (hours > 0) return '$hours ម៉ោង $mPad នាទី $sPad វិនាទី';
    if (mins > 0) return '$mins នាទី $sPad វិនាទី';
    return '$secs វិនាទី';
  }
}

class LicensingService {
  static const _kHwidKey = 'ai_vt_device_hwid';
  static const _kLicenseDataKey = 'ai_vt_phone_license_data_b64';
  static const _kLastSeenClockKey = 'ai_vt_last_seen_clock';
  static const _channel = MethodChannel('ai_video_translator/media_store');
  static bool _phoneTableEnsured = false;

  Future<String> getMachineHwid() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final seed = await _channel.invokeMethod<String>('getAndroidDeviceSeed');
      if (seed != null && seed.isNotEmpty) {
        final raw = '$seed::${AppConfig.licenseMasterKey}';
        final hwid = sha256.convert(utf8.encode(raw)).toString().substring(0, 24).toUpperCase();
        await prefs.setString(_kHwidKey, hwid);
        return hwid;
      }
    } catch (_) {}

    var hwid = prefs.getString(_kHwidKey);
    if (hwid != null && hwid.length == 24) {
      return hwid;
    }
    final rng = Random.secure();
    final seed = List<int>.generate(32, (_) => rng.nextInt(256));
    final raw = '${base64Encode(seed)}::${DateTime.now().microsecondsSinceEpoch}::${AppConfig.licenseMasterKey}';
    hwid = sha256.convert(utf8.encode(raw)).toString().substring(0, 24).toUpperCase();
    await prefs.setString(_kHwidKey, hwid);
    return hwid;
  }

  Future<String> getFormattedDeviceId() async {
    final hwid = await getMachineHwid();
    final clean = hwid.replaceAll('-', '').toUpperCase().substring(0, 12);
    return 'DEV-${clean.substring(0, 4)}-${clean.substring(4, 8)}-${clean.substring(8, 12)}';
  }

  static String computeKeySignature(String durCode, int sec, String nonce) {
    final payload =
        '${AppConfig.phoneLicenseSaltPrefix}:PHONE:$durCode:$sec:$nonce:${AppConfig.phoneLicenseMasterKey}';
    final hmacSha256 = Hmac(sha256, utf8.encode(AppConfig.phoneLicenseMasterKey));
    return hmacSha256.convert(utf8.encode(payload)).toString().substring(0, 12).toUpperCase();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static final RegExp _validDurCodeRe = RegExp(r'^[A-Z0-9]{2,8}$');
  static final RegExp _validHexRe = RegExp(r'^[A-F0-9]+$');

  static ({bool valid, String durCode, int sec, String error}) parseAndVerifyKeySignature(String keyStr) {
    final parts = keyStr.trim().toUpperCase().split('-');
    if (parts.isNotEmpty && parts[0] == 'ACT') {
      return (
        valid: false,
        durCode: '',
        sec: 0,
        error: 'Key នេះសម្រាប់តែកម្មវិធីកុំព្យូទ័រ (PC) ប៉ុណ្ណោះ! សូមប្រើ Key ទូរស័ព្ទ (PHN-...)។',
      );
    }
    if (parts.length == 5 && parts[0] == AppConfig.phoneLicensePrefix) {
      final durCode = parts[1];
      final nonce = parts[2];
      final secHex = parts[3];
      final sig = parts[4];
      if (!_validDurCodeRe.hasMatch(durCode) ||
          nonce.isEmpty ||
          nonce.length > 16 ||
          !_validHexRe.hasMatch(secHex) ||
          sig.length != 12 ||
          !_validHexRe.hasMatch(sig)) {
        return (valid: false, durCode: '', sec: 0, error: 'ទម្រង់ Phone Key មិនត្រឹមត្រូវ! (Invalid PHN Format)');
      }
      final sec = int.tryParse(secHex, radix: 16);
      if (sec == null || sec < 0) {
        return (valid: false, durCode: '', sec: 0, error: 'ទម្រង់កូដរយៈពេលមិនត្រឹមត្រូវ! (Invalid Duration Format)');
      }
      final expected = computeKeySignature(durCode, sec, nonce);
      if (_constantTimeEquals(sig, expected)) {
        return (valid: true, durCode: durCode, sec: sec, error: '');
      }
    }
    return (valid: false, durCode: '', sec: 0, error: 'កូដ Phone Key មិនត្រឹមត្រូវ ឬត្រូវគេកែបន្លំ! (Invalid PHN Key)');
  }

  Future<void> _ensurePhoneTable() async {
    if (_phoneTableEnsured) return;
    await _queryNeonHttp('''
      CREATE TABLE IF NOT EXISTS ${AppConfig.phoneNeonLicenseTable} (
        key VARCHAR(64) PRIMARY KEY,
        dur_code VARCHAR(16) NOT NULL,
        duration_seconds BIGINT NOT NULL,
        bound_hwid VARCHAR(64),
        activated_at BIGINT,
        expires_at BIGINT,
        created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
        is_revoked BOOLEAN DEFAULT FALSE,
        notes TEXT
      )
    ''');
    _phoneTableEnsured = true;
  }

  String _escapeSql(dynamic val) {
    if (val == null) return 'NULL';
    if (val is bool) return val ? 'TRUE' : 'FALSE';
    if (val is num) return val.toString();
    return "'${val.toString().replaceAll("'", "''")}'";
  }

  Future<List<Map<String, dynamic>>> _queryNeonHttp(String sql) async {
    final resp = await http
        .post(
          Uri.parse(AppConfig.neonHttpEndpoint),
          headers: {
            'Neon-Connection-String': AppConfig.neonConnectionString,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'query': sql}),
        )
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Neon HTTP ${resp.statusCode}: ${resp.body}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final rows = decoded['rows'] as List<dynamic>? ?? const [];
    return rows.cast<Map<String, dynamic>>();
  }

  static int? _toInt(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString());
  }

  static bool _toBool(dynamic v) {
    if (v is bool) return v;
    final s = v?.toString().toLowerCase();
    return s == 'true' || s == 't' || s == '1';
  }

  Future<LicenseStatus> verifyAndBindKey(String rawKey) async {
    final keyStr = rawKey.trim().toUpperCase();
    final parsed = parseAndVerifyKeySignature(keyStr);
    if (!parsed.valid) {
      return LicenseStatus(isValid: false, message: parsed.error);
    }

    final currentHwid = await getMachineHwid();
    final existing = await checkLicenseStatus();
    if (existing.isValid && existing.key == keyStr) {
      return LicenseStatus(
        isValid: true,
        message: 'Key នេះកំពុងដំណើរការស្រាប់លើទូរស័ព្ទនេះ!',
        key: existing.key,
        durCode: existing.durCode,
        activatedAt: existing.activatedAt,
        expiresAt: existing.expiresAt,
        remainingSeconds: existing.remainingSeconds,
      );
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    try {
      await _ensurePhoneTable();
      final escKey = _escapeSql(keyStr);
      final escHwid = _escapeSql(currentHwid);
      const tbl = AppConfig.phoneNeonLicenseTable;
      final rows = await _queryNeonHttp(
        'SELECT bound_hwid, activated_at, expires_at, is_revoked, dur_code, duration_seconds FROM $tbl WHERE key = $escKey',
      );

      int activatedAt = now;
      int expiresAt;
      String effectiveDurCode = parsed.durCode;
      int effectiveSec = parsed.sec;

      if (rows.isNotEmpty) {
        final r = rows.first;
        final boundHwid = r['bound_hwid'] as String?;
        final actAt = _toInt(r['activated_at']);
        final expAt = _toInt(r['expires_at']);
        final isRevoked = _toBool(r['is_revoked']);
        final dbDurCode = (r['dur_code'] as String?)?.trim().toUpperCase();
        final dbSec = _toInt(r['duration_seconds']);
        if (dbDurCode != null && dbDurCode.isNotEmpty) {
          effectiveDurCode = dbDurCode;
        }
        if (dbSec != null && dbSec >= 0) {
          effectiveSec = dbSec;
        }

        if (isRevoked) {
          return const LicenseStatus(
            isValid: false,
            message: 'Key នេះត្រូវបាន Admin ផ្អាកដំណើរការ (Revoked)!',
          );
        }
        if (boundHwid != null && boundHwid.isNotEmpty && boundHwid != currentHwid) {
          return const LicenseStatus(
            isValid: false,
            message: 'Key នេះមានអ្នកប្រើប្រាស់រួចហើយ! Key មួយអាចប្រើបានតែលើទូរស័ព្ទមួយគ្រឿងប៉ុណ្ណោះ។',
          );
        }
        if (boundHwid != null && boundHwid == currentHwid) {
          if (effectiveDurCode != 'LIFE' && effectiveSec > 0 && expAt != null && expAt < now) {
            try {
              await _queryNeonHttp('DELETE FROM $tbl WHERE key = $escKey');
            } catch (_) {}
            return const LicenseStatus(
              isValid: false,
              message: 'Key នេះបានផុតកំណត់ប្រើប្រាស់ហើយ!',
            );
          }
          activatedAt = actAt ?? now;
          expiresAt = expAt ?? (now + effectiveSec);
        } else {
          expiresAt = (effectiveDurCode == 'LIFE' || effectiveSec == 0)
              ? now + (100 * 365 * 86400)
              : now + effectiveSec;
          final updated = await _queryNeonHttp(
            'UPDATE $tbl SET bound_hwid = $escHwid, activated_at = $now, expires_at = $expiresAt '
            'WHERE key = $escKey AND COALESCE(is_revoked, FALSE) = FALSE '
            'AND (bound_hwid IS NULL OR bound_hwid = $escHwid) '
            'RETURNING bound_hwid, activated_at, expires_at',
          );
          if (updated.isEmpty) {
            return const LicenseStatus(
              isValid: false,
              message: 'Key នេះត្រូវបានប្រើប្រាស់លើទូរស័ព្ទផ្សេងរួចហើយ ឬត្រូវបានផ្អាក!',
            );
          }
          activatedAt = _toInt(updated.first['activated_at']) ?? now;
          expiresAt = _toInt(updated.first['expires_at']) ?? expiresAt;
        }
      } else {
        expiresAt = (effectiveDurCode == 'LIFE' || effectiveSec == 0)
            ? now + (100 * 365 * 86400)
            : now + effectiveSec;
        final escDur = _escapeSql(effectiveDurCode);
        await _queryNeonHttp(
          'INSERT INTO $tbl (key, dur_code, duration_seconds, bound_hwid, activated_at, expires_at) '
          'VALUES ($escKey, $escDur, $effectiveSec, $escHwid, $now, $expiresAt)',
        );
      }

      final hwidSigPayload =
          '${AppConfig.phoneLicenseSaltPrefix}:PHONE:$currentHwid:$activatedAt:$expiresAt:$keyStr:${AppConfig.phoneLicenseMasterKey}';
      final hwidSig = Hmac(sha256, utf8.encode(AppConfig.phoneLicenseMasterKey))
          .convert(utf8.encode(hwidSigPayload))
          .toString();

      final licenseData = {
        'key': keyStr,
        'dur_code': effectiveDurCode,
        'duration_seconds': effectiveSec,
        'activated_at': activatedAt,
        'expires_at': expiresAt,
        'bound_hwid': currentHwid,
        'signature': hwidSig,
      };
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLicenseDataKey, base64Encode(utf8.encode(jsonEncode(licenseData))));
      await _saveLastSeenClock(prefs, currentHwid, now);

      return LicenseStatus(
        isValid: true,
        message: 'សកម្មភាព Activate ជោគជ័យ! ចងភ្ជាប់ទូរស័ព្ទនេះរួចរាល់។',
        key: keyStr,
        durCode: effectiveDurCode,
        activatedAt: activatedAt,
        expiresAt: expiresAt,
        remainingSeconds: max(0, expiresAt - now),
      );
    } catch (e) {
      return LicenseStatus(
        isValid: false,
        message: 'មិនអាចភ្ជាប់ទៅកាន់ប្រព័ន្ធផ្ទៀងផ្ទាត់ Key បានទេ! សូមពិនិត្យ Internet។ ($e)',
      );
    }
  }

  Future<LicenseStatus> checkLicenseStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final b64 = prefs.getString(_kLicenseDataKey);
    if (b64 == null || b64.isEmpty) {
      return const LicenseStatus(isValid: false, message: 'No license activated');
    }
    try {
      final data = jsonDecode(utf8.decode(base64Decode(b64))) as Map<String, dynamic>;
      final currentHwid = await getMachineHwid();
      if (data['bound_hwid'] != currentHwid) {
        return const LicenseStatus(isValid: false, message: 'Device ID mismatch');
      }
      final keyStr = data['key'] as String;
      if (!keyStr.startsWith('${AppConfig.phoneLicensePrefix}-')) {
        await prefs.remove(_kLicenseDataKey);
        return const LicenseStatus(isValid: false, message: 'Phone key (PHN-...) required');
      }
      final durCode = data['dur_code'] as String;
      final actAt = (data['activated_at'] as num).toInt();
      final expAt = (data['expires_at'] as num).toInt();
      final sig = data['signature'] as String;

      final hwidSigPayload =
          '${AppConfig.phoneLicenseSaltPrefix}:PHONE:$currentHwid:$actAt:$expAt:$keyStr:${AppConfig.phoneLicenseMasterKey}';
      final expectedSig = Hmac(sha256, utf8.encode(AppConfig.phoneLicenseMasterKey))
          .convert(utf8.encode(hwidSigPayload))
          .toString();
      if (!_constantTimeEquals(sig, expectedSig)) {
        return const LicenseStatus(isValid: false, message: 'Corrupted license signature');
      }

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final clockOk = await _verifyAndUpdateClock(prefs, currentHwid, now);
      if (!clockOk) {
        return const LicenseStatus(
          isValid: false,
          message: 'Clock tampering detected — please restore device time & Sync Now',
        );
      }
      if (durCode != 'LIFE' && expAt < now) {
        await prefs.remove(_kLicenseDataKey);
        return const LicenseStatus(isValid: false, message: 'License expired');
      }
      return LicenseStatus(
        isValid: true,
        message: 'Active',
        key: keyStr,
        durCode: durCode,
        activatedAt: actAt,
        expiresAt: expAt,
        remainingSeconds: max(0, expAt - now),
      );
    } catch (_) {
      return const LicenseStatus(isValid: false, message: 'Invalid local license');
    }
  }

  /// Restores an active phone license bound to this device HWID from Neon DB after app reinstall.
  Future<LicenseStatus?> restoreLicenseFromNeon() async {
    try {
      await _ensurePhoneTable();
      final currentHwid = await getMachineHwid();
      final escHwid = _escapeSql(currentHwid);
      const tbl = AppConfig.phoneNeonLicenseTable;
      final rows = await _queryNeonHttp(
        'SELECT key, dur_code, duration_seconds, activated_at, expires_at, is_revoked '
        'FROM $tbl WHERE bound_hwid = $escHwid AND COALESCE(is_revoked, FALSE) = FALSE '
        'ORDER BY activated_at DESC LIMIT 1',
      );
      if (rows.isEmpty) return null;

      final r = rows.first;
      final keyStr = r['key'] as String;
      if (!keyStr.startsWith('${AppConfig.phoneLicensePrefix}-')) {
        return null;
      }
      final durCode = r['dur_code'] as String;
      final sec = _toInt(r['duration_seconds']) ?? 0;
      final actAt = _toInt(r['activated_at']) ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
      final expAt = _toInt(r['expires_at']) ?? 0;

      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (durCode != 'LIFE' && sec > 0 && expAt < now) {
        return null;
      }

      final hwidSigPayload =
          '${AppConfig.phoneLicenseSaltPrefix}:PHONE:$currentHwid:$actAt:$expAt:$keyStr:${AppConfig.phoneLicenseMasterKey}';
      final hwidSig = Hmac(sha256, utf8.encode(AppConfig.phoneLicenseMasterKey))
          .convert(utf8.encode(hwidSigPayload))
          .toString();

      final licenseData = {
        'key': keyStr,
        'dur_code': durCode,
        'duration_seconds': sec,
        'activated_at': actAt,
        'expires_at': expAt,
        'bound_hwid': currentHwid,
        'signature': hwidSig,
      };
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLicenseDataKey, base64Encode(utf8.encode(jsonEncode(licenseData))));
      await _saveLastSeenClock(prefs, currentHwid, now);

      return LicenseStatus(
        isValid: true,
        message: 'Restored license from device backup',
        key: keyStr,
        durCode: durCode,
        activatedAt: actAt,
        expiresAt: expAt,
        remainingSeconds: max(0, expAt - now),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clearLicense() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kLicenseDataKey);
  }

  String _signClock(String hwid, int ts) {
    final payload = '${AppConfig.phoneLicenseSaltPrefix}:CLK:$hwid:$ts:${AppConfig.phoneLicenseMasterKey}';
    return Hmac(sha256, utf8.encode(AppConfig.phoneLicenseMasterKey))
        .convert(utf8.encode(payload))
        .toString()
        .substring(0, 16);
  }

  Future<void> _saveLastSeenClock(SharedPreferences prefs, String hwid, int ts) async {
    await prefs.setString(_kLastSeenClockKey, '$ts:${_signClock(hwid, ts)}');
  }

  Future<bool> _verifyAndUpdateClock(SharedPreferences prefs, String hwid, int now) async {
    final raw = prefs.getString(_kLastSeenClockKey);
    if (raw == null || raw.isEmpty) {
      await _saveLastSeenClock(prefs, hwid, now);
      return true;
    }
    final parts = raw.split(':');
    if (parts.length != 2) return false;
    final lastTs = int.tryParse(parts[0]);
    if (lastTs == null || !_constantTimeEquals(parts[1], _signClock(hwid, lastTs))) {
      return false;
    }
    // Reject > 5 minutes backward clock rollback.
    if (now < lastTs - 300) {
      return false;
    }
    if (now > lastTs) {
      await _saveLastSeenClock(prefs, hwid, now);
    }
    return true;
  }
}
