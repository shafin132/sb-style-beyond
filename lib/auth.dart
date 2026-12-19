import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_config.dart';

class AuthException implements Exception {
  final String message;
  AuthException(this.message);
  @override
  String toString() => message;
}

/// ক্রেতার লগইন (Firebase Authentication REST API)
class AuthState extends ChangeNotifier {
  String uid = '', email = '', name = '', phone = '';
  String? _idToken, _refresh;
  DateTime _exp = DateTime.fromMillisecondsSinceEpoch(0);

  bool get loggedIn => uid.isNotEmpty;

  /// ফোন নম্বর দিয়ে খোলা অ্যাকাউন্ট ভেতরে এই ধরনের ইমেইল ব্যবহার করে
  static const phoneDomain = '@phone.sbstyle.app';
  bool get isPhoneAccount => email.endsWith(phoneDomain);
  String get contact => isPhoneAccount ? email.replaceAll(phoneDomain, '') : email;

  /// +88017..., 017 12345678 ইত্যাদি থেকে 01XXXXXXXXX বানায়; ভুল হলে null
  static String? normPhone(String s) {
    var d = s.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.startsWith('880')) d = '0${d.substring(3)}';
    return RegExp(r'^01\d{9}$').hasMatch(d) ? d : null;
  }

  /// ইমেইল বা ফোন নম্বর থেকে লগইন ইমেইল; ভুল হলে null
  static String? toEmail(String input) {
    final t = input.trim();
    if (t.contains('@')) return t.length > 3 ? t : null;
    final p = normPhone(t);
    return p == null ? null : '$p$phoneDomain';
  }

  static const _timeout = Duration(seconds: 15);
  static String get _idUrl => 'https://identitytoolkit.googleapis.com/v1/accounts';

  Future<void> restore() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final r = sp.getString('sb_refresh');
      if (r == null || r.isEmpty) return;
      uid = sp.getString('sb_uid') ?? '';
      email = sp.getString('sb_email') ?? '';
      name = sp.getString('sb_name') ?? '';
      phone = sp.getString('sb_phone') ?? '';
      _refresh = r;
      await token();
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('sb_uid', uid);
    await sp.setString('sb_email', email);
    await sp.setString('sb_name', name);
    await sp.setString('sb_phone', phone);
    await sp.setString('sb_refresh', _refresh ?? '');
  }

  String _msg(String code) {
    if (code.startsWith('EMAIL_EXISTS')) return 'এই ইমেইলে আগেই অ্যাকাউন্ট আছে, লগইন করুন';
    if (code.startsWith('INVALID_LOGIN_CREDENTIALS') ||
        code.startsWith('INVALID_PASSWORD') ||
        code.startsWith('EMAIL_NOT_FOUND')) {
      return 'ইমেইল বা পাসওয়ার্ড ভুল';
    }
    if (code.startsWith('WEAK_PASSWORD')) return 'পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের দিন';
    if (code.startsWith('INVALID_EMAIL')) return 'সঠিক ইমেইল দিন';
    if (code.startsWith('TOO_MANY_ATTEMPTS')) return 'অনেকবার চেষ্টা হয়েছে, কিছুক্ষণ পরে আবার করুন';
    return 'কিছু একটা সমস্যা হয়েছে, আবার চেষ্টা করুন';
  }

  Future<Map<String, dynamic>> _call(String action, Map<String, dynamic> body) async {
    http.Response r;
    try {
      r = await http
          .post(Uri.parse('$_idUrl:$action?key=$kApiKey'),
              headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
          .timeout(_timeout);
    } catch (_) {
      throw AuthException('ইন্টারনেট দেখে আবার চেষ্টা করুন');
    }
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    if (r.statusCode != 200) {
      throw AuthException(_msg(((j['error'] ?? {})['message'] ?? '') as String));
    }
    return j;
  }

  void _apply(Map<String, dynamic> j) {
    uid = (j['localId'] ?? uid) as String;
    email = (j['email'] ?? email) as String;
    _idToken = j['idToken'] as String?;
    _refresh = (j['refreshToken'] ?? _refresh) as String?;
    final secs = int.tryParse('${j['expiresIn'] ?? 3600}') ?? 3600;
    _exp = DateTime.now().add(Duration(seconds: secs));
  }

  /// emailIn ফাঁকা থাকলে ফোন নম্বর দিয়েই অ্যাকাউন্ট হয়
  Future<void> register(String nameIn, String phoneIn, String emailIn, String pass) async {
    final ph = normPhone(phoneIn);
    if (ph == null) throw AuthException('সঠিক মোবাইল নম্বর দিন');
    final mail = emailIn.trim().isEmpty ? '$ph$phoneDomain' : emailIn.trim();
    final j = await _call('signUp', {'email': mail, 'password': pass, 'returnSecureToken': true});
    _apply(j);
    name = nameIn.trim();
    phone = ph;
    try {
      await _call('update', {'idToken': _idToken, 'displayName': name, 'returnSecureToken': false});
    } catch (_) {}
    await _save();
    notifyListeners();
  }

  Future<void> login(String idIn, String pass) async {
    final mail = toEmail(idIn);
    if (mail == null) throw AuthException('সঠিক ইমেইল বা ফোন নম্বর দিন');
    final j = await _call('signInWithPassword', {'email': mail, 'password': pass, 'returnSecureToken': true});
    _apply(j);
    name = (j['displayName'] ?? '') as String;
    final sp = await SharedPreferences.getInstance();
    phone = sp.getString('sb_phone') ?? '';
    if (isPhoneAccount) phone = contact;
    await _save();
    notifyListeners();
  }

  /// পাসওয়ার্ড রিসেটের লিংক ইমেইলে পাঠায় (শুধু আসল ইমেইলের অ্যাকাউন্টে কাজ করে)
  Future<void> sendReset(String mail) async {
    try {
      await _call('sendOobCode', {'requestType': 'PASSWORD_RESET', 'email': mail.trim()});
    } on AuthException catch (e) {
      if (e.message == 'ইমেইল বা পাসওয়ার্ড ভুল') throw AuthException('এই ইমেইলে কোনো অ্যাকাউন্ট পাওয়া যায়নি');
      rethrow;
    }
  }

  Future<void> savePhone(String p) async {
    phone = p;
    await _save();
  }

  /// সচল টোকেন; মেয়াদ শেষ হলে নতুন করে নেয়
  Future<String?> token() async {
    if (!loggedIn || _refresh == null) return null;
    if (_idToken != null && _exp.isAfter(DateTime.now().add(const Duration(seconds: 60)))) return _idToken;
    try {
      final r = await http
          .post(Uri.parse('https://securetoken.googleapis.com/v1/token?key=$kApiKey'),
              headers: {'Content-Type': 'application/x-www-form-urlencoded'},
              body: 'grant_type=refresh_token&refresh_token=${Uri.encodeQueryComponent(_refresh!)}')
          .timeout(_timeout);
      if (r.statusCode != 200) {
        await logout();
        return null;
      }
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      _idToken = j['id_token'] as String?;
      _refresh = (j['refresh_token'] ?? _refresh) as String?;
      _exp = DateTime.now().add(Duration(seconds: int.tryParse('${j['expires_in'] ?? 3600}') ?? 3600));
      await _save();
      return _idToken;
    } catch (_) {
      return _idToken;
    }
  }

  Future<void> logout() async {
    uid = '';
    email = '';
    name = '';
    _idToken = null;
    _refresh = null;
    final sp = await SharedPreferences.getInstance();
    for (final k in ['sb_uid', 'sb_email', 'sb_name', 'sb_refresh']) {
      await sp.remove(k);
    }
    notifyListeners();
  }
}

final auth = AuthState();
