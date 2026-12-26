import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'firebase_config.dart';

/// Firestore REST API দিয়ে পণ্য/ব্যানার/কুপন পড়া এবং অর্ডার পাঠানো।
class Api {
  static bool get enabled => kProjectId != 'REPLACE_ME' && kApiKey != 'REPLACE_ME';
  static const _timeout = Duration(seconds: 15);

  static String get _base =>
      'https://firestore.googleapis.com/v1/projects/$kProjectId/databases/(default)/documents';

  // ---- Firestore টাইপড ভ্যালু <-> সাধারণ ডেটা ----
  static dynamic _decode(Map<String, dynamic> v) {
    if (v.containsKey('stringValue')) return v['stringValue'];
    if (v.containsKey('integerValue')) return int.parse(v['integerValue'] as String);
    if (v.containsKey('doubleValue')) return (v['doubleValue'] as num).toDouble();
    if (v.containsKey('booleanValue')) return v['booleanValue'];
    if (v.containsKey('timestampValue')) return v['timestampValue'];
    if (v.containsKey('arrayValue')) {
      final vals = (v['arrayValue']['values'] as List?) ?? [];
      return vals.map((e) => _decode(e as Map<String, dynamic>)).toList();
    }
    if (v.containsKey('mapValue')) {
      return _fields((v['mapValue']['fields'] as Map<String, dynamic>?) ?? {});
    }
    return null;
  }

  static Map<String, dynamic> _fields(Map<String, dynamic> f) =>
      f.map((k, v) => MapEntry(k, _decode(v as Map<String, dynamic>)));

  static Map<String, dynamic> _encode(dynamic x) {
    if (x is String) return {'stringValue': x};
    if (x is int) return {'integerValue': x.toString()};
    if (x is bool) return {'booleanValue': x};
    if (x is DateTime) return {'timestampValue': x.toUtc().toIso8601String()};
    if (x is List) return {'arrayValue': {'values': x.map(_encode).toList()}};
    if (x is Map) return {'mapValue': {'fields': x.map((k, v) => MapEntry(k as String, _encode(v)))}};
    return {'nullValue': null};
  }

  static Map<String, dynamic> _doc(dynamic d) {
    final m = _fields((d['fields'] as Map<String, dynamic>?) ?? {});
    m['id'] = (d['name'] as String).split('/').last;
    return m;
  }

  // ---- পড়া ----
  static Future<List<Map<String, dynamic>>> products() async {
    const fs = ['name', 'cat', 'price', 'emoji', 'bg', 'desc', 'image', 'active', 'createdAt', 'stock', 'colors', 'salePrice', 'saleEnd'];
    final mask = fs.map((f) => 'mask.fieldPaths=$f').join('&');
    final r = await http.get(Uri.parse('$_base/products?pageSize=300&$mask&key=$kApiKey')).timeout(_timeout);
    if (r.statusCode != 200) throw Exception('products ${r.statusCode}');
    final docs = (jsonDecode(r.body)['documents'] as List?) ?? [];
    final list = docs.map(_doc).toList();
    list.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return list;
  }

  static Future<Map<String, dynamic>?> _one(String path) async {
    final r = await http.get(Uri.parse('$_base/$path?key=$kApiKey')).timeout(_timeout);
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) throw Exception('$path ${r.statusCode}');
    return _doc(jsonDecode(r.body));
  }

  static Future<Map<String, dynamic>?> banner() => _one('settings/banner');
  static Future<Map<String, dynamic>?> banners() => _one('settings/banners');
  static Future<Map<String, dynamic>?> delivery() => _one('settings/delivery');
  static Future<Map<String, dynamic>?> resellerSettings() => _one('settings/reseller');

  static Future<Map<String, dynamic>?> _get(String path, String token) async {
    final r = await http
        .get(Uri.parse('$_base/$path?key=$kApiKey'), headers: {'Authorization': 'Bearer $token'})
        .timeout(_timeout);
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) throw Exception('$path ${r.statusCode}');
    return _doc(jsonDecode(r.body));
  }

  static Future<Map<String, dynamic>?> reseller(String uid, String token) => _get('resellers/$uid', token);

  /// একই TrxID দ্বিতীয়বার ব্যবহার আটকাতে: আগে TrxID "দখল" করতে হয়। আগে নেওয়া থাকলে false।
  static Future<bool> claimTrx(String trx, String uid, String token) async {
    final body = jsonEncode({'fields': {'uid': _encode(uid)}});
    final r = await http
        .post(Uri.parse('$_base/usedTrx?documentId=$trx&key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode == 409 || r.statusCode == 403) {
      // আগে নিজেই নিয়ে থাকলে (আবেদন মাঝপথে আটকে গিয়েছিল) আবার চেষ্টা করতে দেওয়া হবে
      final g = await http
          .get(Uri.parse('$_base/usedTrx/$trx?key=$kApiKey'), headers: {'Authorization': 'Bearer $token'})
          .timeout(_timeout);
      if (g.statusCode == 200) return _doc(jsonDecode(g.body))['uid'] == uid;
      return false;
    }
    if (r.statusCode != 200) throw Exception('claim ${r.statusCode}');
    return true;
  }

  static Future<void> applyReseller(String uid, Map<String, dynamic> data, String token) async {
    final body = jsonEncode({'fields': data.map((k, v) => MapEntry(k, _encode(v)))});
    final r = await http
        .post(Uri.parse('$_base/resellers?documentId=$uid&key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('apply ${r.statusCode}');
  }

  /// রিসেলার দাম (শুধু অনুমোদিত রিসেলার পড়তে পারে): পণ্যের id -> দাম
  static Future<Map<String, int>> wholesale(String token) async {
    final r = await http
        .get(Uri.parse('$_base/wholesale?pageSize=300&key=$kApiKey'), headers: {'Authorization': 'Bearer $token'})
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('wholesale ${r.statusCode}');
    final docs = (jsonDecode(r.body)['documents'] as List?) ?? [];
    final out = <String, int>{};
    for (final d in docs) {
      final m = _doc(d);
      final pr = m['price'];
      if (pr is num) out[m['id'] as String] = pr.toInt();
    }
    return out;
  }

  static Future<Map<String, dynamic>?> support() => _one('settings/support');
  static Future<Map<String, dynamic>?> paymentInfo() => _one('settings/payment');
  static Future<Map<String, dynamic>?> product(String id) => _one('products/$id');

  /// কুপনের ছাড় (শতাংশ) ফেরত দেয়; কুপন না থাকলে বা বন্ধ থাকলে null।
  static Future<int?> couponPercent(String code) async {
    final c = code.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (c.isEmpty) return null;
    final m = await _one('coupons/$c');
    if (m == null || m['active'] == false) return null;
    final p = m['percent'];
    return p is int && p > 0 ? p : null;
  }

  // ---- লেখা ----
  static Future<void> placeOrder(Map<String, dynamic> order, {String? token}) async {
    final body = jsonEncode({'fields': order.map((k, v) => MapEntry(k, _encode(v)))});
    final r = await http
        .post(Uri.parse('$_base/orders?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', if (token != null) 'Authorization': 'Bearer $token'},
            body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('order ${r.statusCode}');
    notifyOrder(order);
  }

  /// টেলিগ্রামে নতুন অর্ডারের খবর (অ্যাডমিন প্যানেলে টোকেন ও চ্যাট আইডি দেওয়া থাকলে)
  static Future<void> notifyOrder(Map<String, dynamic> o) async {
    try {
      final c = (o['customer'] as Map?) ?? {};
      final items = ((o['items'] as List?) ?? [])
          .map((i) => '• ${i['name']} (${i['size']}, ${i['color']}) x${i['qty']}')
          .join('\n');
      final res = o['reseller'] is Map ? '\n🛍️ রিসেলার: ${(o['reseller'] as Map)['name']}' : '';
      final text = '🛒 নতুন অর্ডার!$res\n👤 ${c['name']}\n📞 ${c['phone']}\n📍 ${c['address']} (${c['area'] ?? ''})\n$items\n💰 মোট: ৳${o['total']}\n💳 ${o['payment']}'
          '${o['trxId'] != null ? '\nTrxID: ${o['trxId']}' : ''}';
      await tg(text);
    } catch (_) {}
  }

  static Future<void> tg(String text) async {
    try {
      final t = await _one('settings/telegram');
      final tok = (t?['token'] ?? '').toString().trim();
      final chat = (t?['chat'] ?? '').toString().trim();
      if (tok.isEmpty || chat.isEmpty) return;
      await http
          .post(Uri.parse('https://api.telegram.org/bot$tok/sendMessage'), body: {'chat_id': chat, 'text': text})
          .timeout(_timeout);
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> rechargePacks() => _one('settings/packs');
  static Future<Map<String, dynamic>?> rechargeCfg() => _one('settings/recharge');

  static Future<void> addRecharge(Map<String, dynamic> data, String token) async {
    final body = jsonEncode({'fields': data.map((k, v) => MapEntry(k, _encode(v)))});
    final r = await http
        .post(Uri.parse('$_base/recharges?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('recharge ${r.statusCode}');
  }

  static Future<List<Map<String, dynamic>>> myRecharges(String uid, String token) async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'recharges'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'uid'},
            'op': 'EQUAL',
            'value': {'stringValue': uid}
          }
        },
        'limit': 50
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('recharges ${r.statusCode}');
    final list = (jsonDecode(r.body) as List).where((e) => e is Map && e['document'] != null).map((e) => _doc(e['document'])).toList();
    list.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return list;
  }

  // ---- ওয়ালেট (শুধু এই দোকানে কেনার ব্যালেন্স) ----
  static String newId() {
    const c = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final r = Random.secure();
    return List.generate(20, (_) => c[r.nextInt(c.length)]).join();
  }

  static Future<int> walletBalance(String uid, String token) async {
    final d = await _get('wallets/$uid', token);
    final b = d?['balance'];
    return b is int ? b : 0;
  }

  /// [টাকার ব্যালেন্স, কয়েন]
  static Future<List<int>> walletInfo(String uid, String token) async {
    final d = await _get('wallets/$uid', token);
    final b = d?['balance'], c = d?['coins'];
    return [b is int ? b : 0, c is int ? c : 0];
  }

  static Future<void> addTopup(Map<String, dynamic> data, String token) async {
    final body = jsonEncode({'fields': data.map((k, v) => MapEntry(k, _encode(v)))});
    final r = await http
        .post(Uri.parse('$_base/topups?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('topup ${r.statusCode}');
  }

  static Future<List<Map<String, dynamic>>> myTopups(String uid, String token) async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'topups'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'uid'},
            'op': 'EQUAL',
            'value': {'stringValue': uid}
          }
        },
        'limit': 50
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('topups ${r.statusCode}');
    final list = (jsonDecode(r.body) as List).where((e) => e is Map && e['document'] != null).map((e) => _doc(e['document'])).toList();
    list.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return list;
  }

  static Future<void> addWithdraw(Map<String, dynamic> data, String token) async {
    final body = jsonEncode({'fields': data.map((k, v) => MapEntry(k, _encode(v)))});
    final r = await http
        .post(Uri.parse('$_base/withdrawals?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('withdraw ${r.statusCode}');
  }

  static Future<List<Map<String, dynamic>>> myWithdrawals(String uid, String token) async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'withdrawals'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'uid'},
            'op': 'EQUAL',
            'value': {'stringValue': uid}
          }
        },
        'limit': 50
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('withdrawals ${r.statusCode}');
    final list = (jsonDecode(r.body) as List).where((e) => e is Map && e['document'] != null).map((e) => _doc(e['document'])).toList();
    list.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return list;
  }

  /// অর্ডার তৈরি আর ওয়ালেট থেকে টাকা কাটা — একসঙ্গে (একটা ব্যাচে), নইলে কিছুই হবে না
  static Future<void> placeOrderWallet(Map<String, dynamic> order, String uid, int used, int balance, String token) async {
    final id = newId();
    final root = 'projects/$kProjectId/databases/(default)/documents';
    final body = jsonEncode({
      'writes': [
        {
          'update': {'name': '$root/orders/$id', 'fields': order.map((k, v) => MapEntry(k, _encode(v)))},
          'currentDocument': {'exists': false}
        },
        {
          'update': {
            'name': '$root/wallets/$uid',
            'fields': {
              'balance': _encode(balance - used),
              'lastOrder': _encode(id),
              'updatedAt': _encode(DateTime.now()),
            }
          },
          'updateMask': {
            'fieldPaths': ['balance', 'lastOrder', 'updatedAt']
          },
          'currentDocument': {'exists': true}
        }
      ]
    });
    final r = await http
        .post(Uri.parse('$_base:commit?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('walletorder ${r.statusCode}');
    notifyOrder(order);
  }


  // ---- রিসেলার টাকা তোলা (resellerWithdrawals) ----
  static Future<void> addResellerWd(Map<String, dynamic> data, String uid, String token) async {
    final id = newId();
    final aid = newId();
    final root = 'projects/$kProjectId/databases/(default)/documents';
    await _commit([
      {
        'update': {'name': '$root/resellerWithdrawals/$id', 'fields': data.map((k, v) => MapEntry(k, _encode(v)))},
        'currentDocument': {'exists': false}
      },
      {
        'update': {
          'name': '$root/wdAudit/$aid',
          'fields': {
            'wd': _encode(id),
            'uid': _encode(uid),
            'actor': _encode(uid),
            'action': _encode('request'),
            'amount': _encode(data['amount']),
            'note': _encode('রিসেলারের রিকোয়েস্ট'),
            'at': _encode(DateTime.now()),
          }
        },
        'currentDocument': {'exists': false}
      },
    ], token);
  }

  static Future<void> cancelResellerWd(String id, String uid, int amount, String token) async {
    final aid = newId();
    final root = 'projects/$kProjectId/databases/(default)/documents';
    await _commit([
      {
        'update': {
          'name': '$root/resellerWithdrawals/$id',
          'fields': {'status': _encode('cancelled'), 'cancelledAt': _encode(DateTime.now())}
        },
        'updateMask': {
          'fieldPaths': ['status', 'cancelledAt']
        },
        'currentDocument': {'exists': true}
      },
      {
        'update': {
          'name': '$root/wdAudit/$aid',
          'fields': {
            'wd': _encode(id),
            'uid': _encode(uid),
            'actor': _encode(uid),
            'action': _encode('cancelled'),
            'amount': _encode(amount),
            'note': _encode('রিসেলার নিজে বাতিল করেছে'),
            'at': _encode(DateTime.now()),
          }
        },
        'currentDocument': {'exists': false}
      },
    ], token);
  }

  static Future<List<Map<String, dynamic>>> myResellerWds(String uid, String token) async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'resellerWithdrawals'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'uid'},
            'op': 'EQUAL',
            'value': {'stringValue': uid}
          }
        },
        'limit': 200
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('resellerWds ${r.statusCode}');
    final list = (jsonDecode(r.body) as List).where((e) => e is Map && e['document'] != null).map((e) => _doc(e['document'])).toList();
    list.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return list;
  }

  // ---- ওয়ালেট আইডি ও ট্রান্সফার ----
  static Future<Map<String, dynamic>?> walletCfg() => _one('settings/wallet');

  static Future<void> _commit(List<Map<String, dynamic>> writes, String token) async {
    final r = await http
        .post(Uri.parse('$_base:commit?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: jsonEncode({'writes': writes}))
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('commit ${r.statusCode}');
  }

  /// ৯ ডিজিটের ওয়ালেট আইডি; না থাকলে বানায়
  static Future<String?> ensurePid(String uid, String name, String token) async {
    final w = await _get('wallets/$uid', token);
    final cur = w?['pid'];
    if (cur is String && cur.length == 9) return cur;
    final root = 'projects/$kProjectId/databases/(default)/documents';
    final rnd = Random.secure();
    for (var i = 0; i < 6; i++) {
      final pid = '${1 + rnd.nextInt(9)}${List.generate(8, (_) => rnd.nextInt(10)).join()}';
      try {
        await _commit([
          {
            'update': {
              'name': '$root/walletIds/$pid',
              'fields': {'uid': _encode(uid), 'name': _encode(name)}
            },
            'currentDocument': {'exists': false}
          },
          if (w == null)
            {
              'update': {
                'name': '$root/wallets/$uid',
                'fields': {'balance': _encode(0), 'pid': _encode(pid), 'name': _encode(name)}
              },
              'currentDocument': {'exists': false}
            }
          else
            {
              'update': {
                'name': '$root/wallets/$uid',
                'fields': {'pid': _encode(pid), 'name': _encode(name)}
              },
              'updateMask': {
                'fieldPaths': ['pid', 'name']
              },
              'currentDocument': {'exists': true}
            }
        ], token);
        return pid;
      } catch (_) {}
    }
    return null;
  }

  static Future<Map<String, dynamic>?> lookupPid(String pid, String token) => _get('walletIds/$pid', token);

  /// from থেকে to-তে amount টাকা ট্রান্সফার (এক কমিটে)
  static Future<void> transfer(
      {required String from, required String fromName, required String fromPid, required String to, required String toName, required String toPid, required int amount, required String token}) async {
    final id = newId();
    final root = 'projects/$kProjectId/databases/(default)/documents';
    await _commit([
      {
        'update': {
          'name': '$root/transfers/$id',
          'fields': {
            'from': _encode(from),
            'to': _encode(to),
            'fromName': _encode(fromName),
            'toName': _encode(toName),
            'fromPid': _encode(fromPid),
            'toPid': _encode(toPid),
            'amount': _encode(amount),
            'createdAt': _encode(DateTime.now()),
          }
        },
        'currentDocument': {'exists': false}
      },
      {
        'update': {
          'name': '$root/wallets/$from',
          'fields': {'lastTransfer': _encode(id), 'updatedAt': _encode(DateTime.now())}
        },
        'updateMask': {
          'fieldPaths': ['lastTransfer', 'updatedAt']
        },
        'updateTransforms': [
          {
            'fieldPath': 'balance',
            'increment': {'integerValue': '${-amount}'}
          }
        ],
        'currentDocument': {'exists': true}
      },
      {
        'update': {
          'name': '$root/wallets/$to',
          'fields': {'lastIn': _encode(id), 'updatedAt': _encode(DateTime.now())}
        },
        'updateMask': {
          'fieldPaths': ['lastIn', 'updatedAt']
        },
        'updateTransforms': [
          {
            'fieldPath': 'balance',
            'increment': {'integerValue': '$amount'}
          }
        ],
        'currentDocument': {'exists': true}
      }
    ], token);
  }

  static Future<List<Map<String, dynamic>>> myTransfers(String uid, String token) async {
    final all = <Map<String, dynamic>>[];
    for (final f in ['from', 'to']) {
      final body = jsonEncode({
        'structuredQuery': {
          'from': [
            {'collectionId': 'transfers'}
          ],
          'where': {
            'fieldFilter': {
              'field': {'fieldPath': f},
              'op': 'EQUAL',
              'value': {'stringValue': uid}
            }
          },
          'limit': 30
        }
      });
      final r = await http
          .post(Uri.parse('$_base:runQuery?key=$kApiKey'),
              headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
          .timeout(_timeout);
      if (r.statusCode != 200) throw Exception('transfers ${r.statusCode}');
      all.addAll((jsonDecode(r.body) as List).where((e) => e is Map && e['document'] != null).map((e) => _doc(e['document'])));
    }
    all.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return all;
  }

  // ---- স্টাইল গ্যালারি ----
  static Future<List<Map<String, dynamic>>> gallery() async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'gallery'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'approved'},
            'op': 'EQUAL',
            'value': {'booleanValue': true}
          }
        },
        'limit': 40
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'), headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('gallery ${r.statusCode}');
    final list = (jsonDecode(r.body) as List).where((e) => e is Map && e['document'] != null).map((e) => _doc(e['document'])).toList();
    list.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return list;
  }

  static Future<void> addGallery(Map<String, dynamic> data, String token) async {
    final body = jsonEncode({'fields': data.map((k, v) => MapEntry(k, _encode(v)))});
    final r = await http
        .post(Uri.parse('$_base/gallery?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(const Duration(seconds: 40));
    if (r.statusCode != 200) throw Exception('gallery ${r.statusCode}');
  }

  // ---- ডিজাইন ভোট ----
  static Future<List<Map<String, dynamic>>> polls() async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'polls'}
        ],
        'limit': 20
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'), headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('polls ${r.statusCode}');
    final list = (jsonDecode(r.body) as List)
        .where((e) => e is Map && e['document'] != null)
        .map((e) => _doc(e['document']))
        .where((d) => d['active'] == true)
        .toList();
    list.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return list;
  }

  /// প্রতিটি অপশনে কত ভোট
  static Future<List<int>> pollTally(String pid, int options) async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'pollVotes'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'pollId'},
            'op': 'EQUAL',
            'value': {'stringValue': pid}
          }
        },
        'limit': 5000
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'), headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('tally ${r.statusCode}');
    final t = List<int>.filled(options, 0);
    for (final e in jsonDecode(r.body) as List) {
      if (e is Map && e['document'] != null) {
        final c = _doc(e['document'])['choice'];
        if (c is int && c >= 0 && c < options) t[c]++;
      }
    }
    return t;
  }

  static Future<int?> myVote(String pid, String uid) async {
    final d = await _one('pollVotes/${pid}_$uid');
    final c = d?['choice'];
    return c is int ? c : null;
  }

  static Future<bool> castVote(String pid, String uid, int choice, String token) async {
    final body = jsonEncode({
      'fields': {
        'pollId': _encode(pid),
        'uid': _encode(uid),
        'choice': _encode(choice),
        'createdAt': _encode(DateTime.now()),
      }
    });
    final r = await http
        .post(Uri.parse('$_base/pollVotes?documentId=${pid}_$uid&key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode == 409) return false;
    if (r.statusCode != 200) throw Exception('vote ${r.statusCode}');
    return true;
  }

  static Future<Map<String, dynamic>?> live() => _one('settings/live');
  static Future<Map<String, dynamic>?> loyalty() => _one('settings/loyalty');
  static Future<Map<String, dynamic>?> bundles() => _one('settings/bundles');
  static Future<Map<String, dynamic>?> outfitCfg() => _one('settings/outfit');

  // ---- ফেরত/বদল ----
  static Future<bool> addReturn(String orderId, Map<String, dynamic> data, String token) async {
    final body = jsonEncode({'fields': data.map((k, v) => MapEntry(k, _encode(v)))});
    final r = await http
        .post(Uri.parse('$_base/returns?documentId=$orderId&key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode == 409) return false;
    if (r.statusCode != 200) throw Exception('return ${r.statusCode}');
    return true;
  }

  static Future<Map<String, Map<String, dynamic>>> myReturns(String uid, String token) async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'returns'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'uid'},
            'op': 'EQUAL',
            'value': {'stringValue': uid}
          }
        },
        'limit': 100
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('returns ${r.statusCode}');
    final m = <String, Map<String, dynamic>>{};
    for (final e in jsonDecode(r.body) as List) {
      if (e is Map && e['document'] != null) {
        final d = _doc(e['document']);
        m[d['id'] as String] = d;
      }
    }
    return m;
  }

  // ---- কর্পোরেট অর্ডার ----
  static Future<void> addCorporate(Map<String, dynamic> data, String token) async {
    final body = jsonEncode({'fields': data.map((k, v) => MapEntry(k, _encode(v)))});
    final r = await http
        .post(Uri.parse('$_base/corporate?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('corporate ${r.statusCode}');
  }

  static Future<List<Map<String, dynamic>>> myCorporate(String uid, String token) async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'corporate'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'uid'},
            'op': 'EQUAL',
            'value': {'stringValue': uid}
          }
        },
        'limit': 30
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('corporate ${r.statusCode}');
    final l = (jsonDecode(r.body) as List).where((e) => e is Map && e['document'] != null).map((e) => _doc(e['document'])).toList();
    l.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return l;
  }

  // ---- রিভিউ ----
  static Future<List<Map<String, dynamic>>> reviews(String pid) async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'reviews'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'productId'},
            'op': 'EQUAL',
            'value': {'stringValue': pid}
          }
        },
        'limit': 50
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'), headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('reviews ${r.statusCode}');
    final list = (jsonDecode(r.body) as List)
        .where((e) => e is Map && e['document'] != null)
        .map((e) => _doc(e['document']))
        .toList();
    list.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return list;
  }

  /// true = সেভ হয়েছে, false = আগেই রিভিউ দেওয়া আছে
  static Future<bool> addReview(String pid, String uid, Map<String, dynamic> data, String token) async {
    final body = jsonEncode({'fields': data.map((k, v) => MapEntry(k, _encode(v)))});
    final r = await http
        .post(Uri.parse('$_base/reviews?documentId=${pid}_$uid&key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode == 409) return false;
    if (r.statusCode != 200) throw Exception('review ${r.statusCode}');
    return true;
  }

  /// লগইন করা ক্রেতার নিজের অর্ডার
  static Future<List<Map<String, dynamic>>> myOrders(String uid, String token) async {
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': 'orders'}
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'uid'},
            'op': 'EQUAL',
            'value': {'stringValue': uid}
          }
        },
        'limit': 100
      }
    });
    final r = await http
        .post(Uri.parse('$_base:runQuery?key=$kApiKey'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'}, body: body)
        .timeout(_timeout);
    if (r.statusCode != 200) throw Exception('myOrders ${r.statusCode}');
    final list = (jsonDecode(r.body) as List)
        .where((e) => e is Map && e['document'] != null)
        .map((e) => _doc(e['document']))
        .toList();
    list.sort((a, b) => ((b['createdAt'] ?? '') as String).compareTo((a['createdAt'] ?? '') as String));
    return list;
  }
}
