import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'auth.dart';
import 'i18n.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await auth.restore();
  await wish.restore();
  await loadLang();
  member.addListener(cart.poke);
  auth.addListener(member.refresh);
  member.refresh();
  store.load();
  runApp(const SbApp());
  WidgetsBinding.instance.addPostFrameCallback((_) => checkUpdate());
  WidgetsBinding.instance.addPostFrameCallback((_) => openSharedProduct());
}

const kShopUrl = 'https://shafin132.github.io/sb-style-beyond/';

/// ওয়েবে ?p=<পণ্যের id> লিংক দিয়ে এলে সরাসরি ওই পণ্য খোলে
Future<void> openSharedProduct() async {
  if (!kIsWeb) return;
  final id = Uri.base.queryParameters['p'];
  if (id == null || id.isEmpty) return;
  try {
    final m = await Api.product(id);
    if (m == null || m['active'] == false) return;
    await Future.delayed(const Duration(milliseconds: 300));
    navKey.currentState?.push(MaterialPageRoute(builder: (_) => ProductPage(Product.fromMap(m))));
  } catch (_) {}
}

/// CI বিল্ডের নম্বর (--dart-define=BUILD_NUMBER=...)। নতুন APK বের হলে এটা বাড়ে।
const kBuild = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);
final navKey = GlobalKey<NavigatorState>();

Future<void> checkUpdate() async {
  if (kIsWeb || kBuild == 0) return;
  try {
    final r = await http
        .get(Uri.parse('https://api.github.com/repos/shafin132/sb-style-beyond/releases/tags/latest'))
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return;
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final m = RegExp(r'v(\d+)').firstMatch('${j['name'] ?? ''}');
    if (m == null || int.parse(m.group(1)!) <= kBuild) return;
    final assets = (j['assets'] as List?) ?? [];
    final url = assets.isNotEmpty ? '${assets.first['browser_download_url']}' : '';
    if (url.isEmpty) return;
    final notes = '${j['body'] ?? ''}'.trim();
    final ctx = navKey.currentContext;
    if (ctx == null) return;
    // ignore: use_build_context_synchronously
    showDialog(
      context: ctx,
      builder: (c) => AlertDialog(
        title: const Text('নতুন আপডেট এসেছে 🎉'),
        content: SingleChildScrollView(
          child: Text(
            notes.isEmpty ? 'অ্যাপে নতুন ফিচার ও উন্নতি যোগ হয়েছে।' : notes,
            style: const TextStyle(height: 1.6),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('পরে')),
          FilledButton(
            onPressed: () {
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
              Navigator.pop(c);
            },
            child: const Text('আপডেট করুন'),
          ),
        ],
      ),
    );
  } catch (_) {}
}

const kInk = Color(0xFF1D1B1A);
const kGold = Color(0xFF9A6B1A);
const kLogoGold = Color(0xFFE2B45A);
const kBg = Color(0xFFF4F1EE);
const kMuted = Color(0xFF7A7470);

// ---------- নমুনা ডেটা (পরে Firebase থেকে আসবে) ----------
Color parseColor(dynamic h) {
  try {
    return Color(int.parse('FF${(h as String).replaceFirst('#', '')}', radix: 16));
  } catch (_) {
    return const Color(0xFFEEEEEE);
  }
}

class Product {
  final String id;
  final String name, cat, emoji, desc, image;
  final int price;
  final Color bg;
  final Map<String, int> stock;
  final List<String> colors;
  final int oldPrice; // অফার চলাকালে আসল দাম (০ = অফার নেই)
  final DateTime? saleEnd;
  final int coins; // কিনলে প্রতি পিসে যত কয়েন
  final bool preorder;
  final String preorderNote;
  final String video;
  final bool view360;
  const Product(this.id, this.name, this.cat, this.price, this.emoji, this.bg, this.desc,
      [this.image = '', this.stock = const {}, this.colors = const [], this.oldPrice = 0, this.saleEnd, this.coins = 0, this.preorder = false, this.preorderNote = '', this.video = '', this.view360 = false]);

  bool get onSale => oldPrice > 0 && saleEnd != null && saleEnd!.isAfter(DateTime.now());

  /// অ্যাডমিনের দেওয়া রং ("নাম|#hex"); না থাকলে ডিফল্ট রং
  Map<String, Color> get colorMap {
    final out = <String, Color>{};
    for (final c in colors) {
      final i = c.indexOf('|');
      if (i > 0) out[c.substring(0, i)] = parseColor(c.substring(i + 1));
    }
    return out.isEmpty ? colorOptions : out;
  }

  /// স্টক দেওয়া থাকলে শুধু সেই সাইজগুলো, না থাকলে সব সাইজ
  List<String> get sizeList => stock.isEmpty ? sizes : allSizes.where(stock.containsKey).toList();

  factory Product.fromMap(Map<String, dynamic> m) {
    final base = ((m['price'] ?? 0) as num).toInt();
    final sp = ((m['salePrice'] ?? 0) as num).toInt();
    final se = DateTime.tryParse((m['saleEnd'] ?? '').toString())?.toLocal();
    final sale = sp > 0 && sp < base && se != null && se.isAfter(DateTime.now());
    return Product(
      m['id'] as String,
      (m['name'] ?? '') as String,
      (m['cat'] ?? 'পুরুষ') as String,
      sale ? sp : base,
      (m['emoji'] ?? '👕') as String,
      parseColor(m['bg']),
      (m['desc'] ?? '') as String,
      (m['image'] ?? '') as String,
      m['preorder'] == true ? {for (final e in stockOf(m['stock']).entries) e.key: 9999} : stockOf(m['stock']),
      m['colors'] is List ? (m['colors'] as List).map((e) => e.toString()).toList() : const <String>[],
      sale ? base : 0,
      sale ? se : null,
      ((m['coins'] ?? 0) as num).toInt(),
      m['preorder'] == true,
      (m['preorderNote'] ?? '').toString(),
      (m['video'] ?? '').toString().trim(),
      m['view360'] == true,
    );
  }
}

Map<String, int> stockOf(dynamic s) =>
    s is Map ? {for (final e in s.entries) e.key.toString(): (e.value as num).toInt()} : <String, int>{};

/// পণ্যের ছবি: লিংক থাকলে ছবি, না থাকলে ইমোজি।
Widget productPic(Product p, double emojiSize, {BoxFit fit = BoxFit.cover}) =>
    picSrc(p.image, p.emoji, emojiSize, fit);

Widget picSrc(String src, String emoji, double emojiSize, BoxFit fit) {
  final fallback = Text(emoji, style: TextStyle(fontSize: emojiSize));
  if (src.isEmpty) return Center(child: fallback);
  if (src.startsWith('data:')) {
    try {
      return Image.memory(
        base64Decode(src.substring(src.indexOf(',') + 1)),
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => Center(child: fallback),
      );
    } catch (_) {
      return Center(child: fallback);
    }
  }
  return Image.network(
    src,
    fit: fit,
    width: double.infinity,
    height: double.infinity,
    errorBuilder: (_, __, ___) => Center(child: fallback),
  );
}

/// পণ্য, ব্যানার — Firebase থেকে লোড হয়। Firebase সেট না থাকলে নমুনা পণ্য দেখায়।
class Store extends ChangeNotifier {
  List<Product> items = sampleProducts;
  String bannerTitle = 'শীতের সেল! ২০% ছাড়';
  String bannerSub = 'প্রথম অর্ডারে কোড: WINTER20';
  List<Map<String, String>> customSlides = [];
  bool loading = false;
  bool failed = false;
  int feeDhaka = 80, feeOutside = 80, freeAbove = 3000;
  List<Map<String, dynamic>> bundles = [];
  Map<String, dynamic> outfit = {};

  Future<void> load() async {
    if (!Api.enabled) return;
    loading = true;
    failed = false;
    notifyListeners();
    try {
      final list = await Api.products();
      items = list.where((m) => m['active'] != false).map(Product.fromMap).toList();
      try {
        final d = await Api.delivery();
        if (d != null) {
          feeDhaka = ((d['dhaka'] ?? feeDhaka) as num).toInt();
          feeOutside = ((d['outside'] ?? feeOutside) as num).toInt();
          freeAbove = ((d['freeAbove'] ?? freeAbove) as num).toInt();
        }
      } catch (_) {}
      try {
        outfit = (await Api.outfitCfg()) ?? {};
      } catch (_) {}
      try {
        final bd = await Api.bundles();
        bundles = ((bd?['items'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      } catch (_) {}
      final b = await Api.banner();
      if (b != null) {
        bannerTitle = (b['title'] ?? '') as String;
        bannerSub = (b['subtitle'] ?? '') as String;
      }
      try {
        final bs = await Api.banners();
        final l = (bs?['slides'] as List?) ?? [];
        customSlides = [
          for (final s in l)
            if (s is Map)
              {
                'title': (s['title'] ?? '').toString(),
                'sub': (s['sub'] ?? '').toString(),
                'image': (s['image'] ?? '').toString(),
                'link': (s['link'] ?? '').toString(),
              }
        ];
      } catch (_) {}
    } catch (_) {
      failed = true;
      items = [];
    }
    loading = false;
    notifyListeners();
  }
}

final store = Store();

const sampleProducts = <Product>[
  Product('1', 'কটন পাঞ্জাবি', 'পুরুষ', 1850, '👘', Color(0xFFFDE8D7), 'আরামদায়ক খাঁটি সুতি কাপড়ের পাঞ্জাবি। ঈদ ও উৎসবের জন্য আদর্শ।'),
  Product('2', 'ডেনিম জ্যাকেট', 'পুরুষ', 2900, '🧥', Color(0xFFDBE7F5), 'টেকসই ডেনিমের স্টাইলিশ জ্যাকেট, শীতের সকালের জন্য পারফেক্ট।'),
  Product('3', 'জামদানি শাড়ি', 'নারী', 6500, '🥻', Color(0xFFFBDCE8), 'হাতে বোনা ঐতিহ্যবাহী জামদানি, নকশা করা পাড়সহ।'),
  Product('4', 'কুর্তি সেট', 'নারী', 2200, '👗', Color(0xFFE6DEFA), 'হালকা কাপড়ের তিন পিসের কুর্তি সেট, প্রতিদিনের পরার জন্য।'),
  Product('5', 'কিডস টি-শার্ট', 'শিশু', 650, '👕', Color(0xFFD9F2E3), 'নরম কটন, ত্বকের জন্য নিরাপদ। রঙিন প্রিন্টে শিশুদের প্রিয়।'),
  Product('6', 'স্কুল ড্রেস সেট', 'শিশু', 1400, '🎽', Color(0xFFFFF1C4), 'শার্ট ও প্যান্ট সেট, মজবুত সেলাই ও ফেইড-প্রুফ রং।'),
  Product('7', 'পোলো শার্ট', 'পুরুষ', 990, '👔', Color(0xFFE0EAEA), 'প্রিমিয়াম পিকে কটনের ক্লাসিক পোলো শার্ট।'),
  Product('8', 'উইন্টার হুডি', 'নারী', 1750, '🧣', Color(0xFFF4D9D0), 'ভেতরে ফ্লিস, শীতে গরম ও আরামদায়ক।'),
];

const categories = ['সব', 'পুরুষ', 'নারী', 'শিশু'];
const sizes = ['S', 'M', 'L', 'XL'];
const allSizes = ['S', 'M', 'L', 'XL', 'XXL'];
const colorOptions = <String, Color>{
  'কালো': Color(0xFF222222),
  'নেভি': Color(0xFF1F3A68),
  'সাদা': Color(0xFFF5F5F5),
  'মেরুন': Color(0xFF7A1F33),
};

String bn(Object n) => n.toString().replaceAllMapped(
    RegExp(r'\d'), (m) => '০১২৩৪৫৬৭৮৯'[int.parse(m[0]!)]);
String money(int n) => '৳${bn(n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ','))}';

// ---------- কার্ট ----------
class CartItem {
  final Product product;
  final String size, color;
  final bool outfit;
  int qty;
  CartItem(this.product, this.size, this.color, this.qty, [this.outfit = false]);
}

/// মেম্বারশিপ: ডেলিভারড অর্ডারের মোট কেনা থেকে লেভেল (০ ব্রোঞ্জ, ১ সিলভার, ২ গোল্ড) ও সুবিধা
class Member extends ChangeNotifier {
  int tier = 0;
  int silverPct = 2, goldPct = 5;
  bool silverFree = false, goldFree = true;

  int get pct => tier == 2 ? goldPct : tier == 1 ? silverPct : 0;
  bool get freeDelivery => tier == 2 ? goldFree : tier == 1 ? silverFree : false;
  String get label => tier == 2 ? '🥇 গোল্ড' : tier == 1 ? '🥈 সিলভার' : '🥉 ব্রোঞ্জ';

  String perks([int t = -1]) {
    final x = t < 0 ? tier : t;
    final pc = x == 2 ? goldPct : x == 1 ? silverPct : 0;
    final fd = x == 2 ? goldFree : x == 1 ? silverFree : false;
    final parts = [if (pc > 0) 'সব কেনায় $pc% ছাড়', if (fd) 'ফ্রি ডেলিভারি'];
    return parts.isEmpty ? 'কোনো বিশেষ সুবিধা নেই' : parts.join(' + ');
  }

  Future<void> refresh() async {
    try {
      final c = await Api.loyalty();
      if (c != null) {
        silverPct = ((c['silverPct'] ?? silverPct) as num).toInt();
        goldPct = ((c['goldPct'] ?? goldPct) as num).toInt();
        silverFree = (c['silverFree'] ?? silverFree) == true;
        goldFree = (c['goldFree'] ?? goldFree) == true;
      }
    } catch (_) {}
    var t = 0;
    try {
      if (auth.loggedIn) {
        final tk = await auth.token();
        if (tk != null) {
          final list = await Api.myOrders(auth.uid, tk);
          final spent = list.where((o) => o['status'] == 'ডেলিভারড').fold<int>(0, (a, o) => a + ((o['total'] ?? 0) as num).toInt());
          final pts = spent ~/ 100;
          t = pts >= 500 ? 2 : pts >= 200 ? 1 : 0;
        }
      }
    } catch (_) {}
    tier = t;
    notifyListeners();
  }
}

final member = Member();

class Cart extends ChangeNotifier {
  void poke() => notifyListeners();

  final List<CartItem> items = [];
  String couponCode = '';
  int couponPercent = 0;

  int get count => items.fold(0, (a, i) => a + i.qty);
  int get subtotal => items.fold(0, (a, i) => a + i.qty * i.product.price);
  int get couponDiscount => subtotal * couponPercent ~/ 100;

  /// সেট অফার: সেটের সব পণ্য কার্টে থাকলে প্রতিটি সেটে ছাড় (স্বয়ংক্রিয়)
  int get bundleDiscount {
    var d = 0;
    for (final b in store.bundles) {
      final ids = ((b['ids'] as List?) ?? []).map((e) => e.toString()).toList();
      final pct = ((b['percent'] ?? 0) as num).toInt();
      if (ids.length < 2 || pct <= 0) continue;
      var sets = 1 << 30, price = 0;
      for (final id in ids) {
        final its = items.where((i) => i.product.id == id).toList();
        final q = its.fold<int>(0, (a, i) => a + i.qty);
        if (q == 0) {
          sets = 0;
          break;
        }
        if (q < sets) sets = q;
        price += its.first.product.price;
      }
      if (sets > 0) d += sets * price * pct ~/ 100;
    }
    return d;
  }

  /// আউটফিট বিল্ডার: বিল্ডার থেকে যোগ করা পণ্য যত বেশি, ছাড় তত বেশি
  int get outfitDiscount {
    final o = items.where((i) => i.outfit).toList();
    final n = o.fold<int>(0, (a, i) => a + i.qty);
    if (n < 2 || store.outfit['on'] == false) return 0;
    int g(String k, int d) => ((store.outfit[k] ?? d) as num).toInt();
    final pct = n >= 4 ? g('p4', 15) : n == 3 ? g('p3', 10) : g('p2', 5);
    final sum = o.fold<int>(0, (a, i) => a + i.qty * i.product.price);
    return sum * pct ~/ 100;
  }

  int get memberDiscount => subtotal * member.pct ~/ 100;
  int get discount => (couponDiscount + bundleDiscount + outfitDiscount + memberDiscount).clamp(0, subtotal);
  bool dhaka = true;
  int get delivery {
    if (items.isEmpty) return 0;
    if (member.freeDelivery) return 0;
    if (store.freeAbove > 0 && subtotal >= store.freeAbove) return 0;
    return dhaka ? store.feeDhaka : store.feeOutside;
  }

  void setDhaka(bool v) {
    dhaka = v;
    notifyListeners();
  }

  int get total => subtotal - discount + delivery;

  void setCoupon(String code, int percent) {
    couponCode = code;
    couponPercent = percent;
    notifyListeners();
  }

  void add(Product p, String size, String color, [bool outfit = false]) {
    for (final i in items) {
      if (i.product.id == p.id && i.size == size && i.color == color && i.outfit == outfit) {
        i.qty++;
        notifyListeners();
        return;
      }
    }
    items.add(CartItem(p, size, color, 1, outfit));
    notifyListeners();
  }

  int qtyOf(String id, String size) =>
      items.where((i) => i.product.id == id && i.size == size).fold(0, (a, i) => a + i.qty);

  void change(CartItem item, int d) {
    if (d > 0) {
      final left = item.product.stock[item.size];
      if (left != null && item.qty >= left) {
        notifyListeners();
        return;
      }
    }
    item.qty += d;
    if (item.qty < 1) items.remove(item);
    notifyListeners();
  }

  void clear() {
    items.clear();
    couponCode = '';
    couponPercent = 0;
    notifyListeners();
  }
}

final cart = Cart();
final tab = ValueNotifier<int>(0);

// ---------- অ্যাপ ----------
class SbApp extends StatelessWidget {
  const SbApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: lang,
      builder: (_, l, __) => _app(l),
    );
  }

  Widget _app(String l) {
    return MaterialApp(
      key: ValueKey(l),
      navigatorKey: navKey,
      title: 'SB Style Beyond',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: kBg,
        colorScheme: ColorScheme.fromSeed(seedColor: kGold, primary: kGold, surface: kBg),
        appBarTheme: const AppBarTheme(backgroundColor: kBg, surfaceTintColor: kBg),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: kGold,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(52),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
      home: const Shell(),
    );
  }
}

class Logo extends StatelessWidget {
  const Logo({super.key});
  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: kInk,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: kLogoGold, width: 1.5),
        ),
        child: const Text('SB',
            style: TextStyle(color: kLogoGold, fontWeight: FontWeight.bold, fontSize: 16, fontFamily: 'serif')),
      ),
      const SizedBox(width: 9),
      const Text('Style Beyond', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, letterSpacing: 0.3)),
    ]);
  }
}

class Shell extends StatelessWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([tab, cart]),
      builder: (context, _) {
        const pages = [HomePage(), CartPage(), ResellerPage(), ServicesPage(), ProfilePage()];
        return Scaffold(
          body: SafeArea(child: pages[tab.value]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab.value,
            onDestinationSelected: (i) => tab.value = i,
            destinations: [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: tr('হোম')),
              NavigationDestination(
                icon: Badge(label: Text(bn(cart.count)), isLabelVisible: cart.count > 0, child: const Icon(Icons.shopping_cart_outlined)),
                selectedIcon: const Icon(Icons.shopping_cart),
                label: tr('কার্ট'),
              ),
              NavigationDestination(icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront), label: tr('রিসেলার')),
              NavigationDestination(icon: Icon(Icons.grid_view_outlined), selectedIcon: Icon(Icons.grid_view_rounded), label: tr('সার্ভিস')),
              NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: tr('প্রোফাইল')),
            ],
          ),
        );
      },
    );
  }
}

// ---------- হোম ----------
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String cat = 'সব';
  String q = '';
  String sort = 'new';
  int? minP, maxP;
  Set<String> sizeSel = {}, colorSel = {};
  bool onlySale = false, inStockOnly = false;

  int get filterCount =>
      (sort != 'new' ? 1 : 0) + (minP != null || maxP != null ? 1 : 0) + (sizeSel.isNotEmpty ? 1 : 0) +
      (colorSel.isNotEmpty ? 1 : 0) + (onlySale ? 1 : 0) + (inStockOnly ? 1 : 0);

  List<Product> _filtered() {
    final ql = q.toLowerCase();
    var l = store.items.where((p) {
      if (cat != 'সব' && p.cat != cat) return false;
      if (ql.isNotEmpty && !p.name.toLowerCase().contains(ql) && !p.desc.toLowerCase().contains(ql)) return false;
      if (minP != null && p.price < minP!) return false;
      if (maxP != null && p.price > maxP!) return false;
      if (onlySale && !p.onSale) return false;
      if (sizeSel.isNotEmpty && !p.sizeList.any((s) => sizeSel.contains(s) && (p.stock[s] ?? 1) > 0)) return false;
      if (colorSel.isNotEmpty && !p.colorMap.keys.any(colorSel.contains)) return false;
      if (inStockOnly && p.stock.isNotEmpty && !p.stock.values.any((v) => v > 0)) return false;
      return true;
    }).toList();
    if (sort == 'low') l.sort((a, b) => a.price.compareTo(b.price));
    if (sort == 'high') l.sort((a, b) => b.price.compareTo(a.price));
    return l;
  }

  Future<void> _openFilter() async {
    final top = store.items.fold<int>(0, (a, p) => p.price > a ? p.price : a);
    final maxLimit = (top < 500 ? 500 : ((top + 99) ~/ 100) * 100).toDouble();
    var s = sort, on = onlySale, st = inStockOnly;
    var range = RangeValues((minP ?? 0).toDouble(), (maxP ?? maxLimit.toInt()).toDouble().clamp(0, maxLimit));
    final sz = {...sizeSel}, cl = {...colorSel};
    final allColors = <String, Color>{};
    for (final p in store.items) {
      allColors.addAll(p.colorMap);
    }
    final res = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                const Text('ফিল্টার ও সাজানো', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 12),
                const Text('সাজান', style: TextStyle(fontWeight: FontWeight.bold)),
                Wrap(spacing: 8, children: [
                  for (final e in {'new': 'নতুন আগে', 'low': 'দাম কম → বেশি', 'high': 'দাম বেশি → কম'}.entries)
                    ChoiceChip(label: Text(e.value), selected: s == e.key, showCheckmark: false, onSelected: (_) => setS(() => s = e.key)),
                ]),
                const SizedBox(height: 12),
                Text('দাম: ${money(range.start.round())} – ${money(range.end.round())}', style: const TextStyle(fontWeight: FontWeight.bold)),
                RangeSlider(
                  values: range,
                  min: 0,
                  max: maxLimit,
                  divisions: (maxLimit / 50).round(),
                  onChanged: (v) => setS(() => range = v),
                ),
                const Text('সাইজ', style: TextStyle(fontWeight: FontWeight.bold)),
                Wrap(spacing: 8, children: [
                  for (final z in allSizes)
                    FilterChip(
                      label: Text(z),
                      selected: sz.contains(z),
                      showCheckmark: false,
                      onSelected: (v) => setS(() => v ? sz.add(z) : sz.remove(z)),
                    ),
                ]),
                const SizedBox(height: 12),
                const Text('রং', style: TextStyle(fontWeight: FontWeight.bold)),
                Wrap(spacing: 8, children: [
                  for (final e in allColors.entries)
                    FilterChip(
                      avatar: CircleAvatar(backgroundColor: e.value, radius: 9),
                      label: Text(e.key),
                      selected: cl.contains(e.key),
                      showCheckmark: false,
                      onSelected: (v) => setS(() => v ? cl.add(e.key) : cl.remove(e.key)),
                    ),
                ]),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('শুধু অফারের পণ্য'),
                  value: on,
                  onChanged: (v) => setS(() => on = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('শুধু স্টকে আছে এমন'),
                  value: st,
                  onChanged: (v) => setS(() => st = v),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      onPressed: () {
                        setState(() {
                          sort = 'new';
                          minP = maxP = null;
                          sizeSel = {};
                          colorSel = {};
                          onlySale = inStockOnly = false;
                        });
                        Navigator.pop(ctx, false);
                      },
                      child: const Text('রিসেট'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('দেখান')),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
    if (res == true) {
      setState(() {
        sort = s;
        minP = range.start <= 0 ? null : range.start.round();
        maxP = range.end >= maxLimit ? null : range.end.round();
        sizeSel = sz;
        colorSel = cl;
        onlySale = on;
        inStockOnly = st;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (c, _) => RefreshIndicator(onRefresh: store.load, color: kGold, child: _content(c)),
      );

  Widget _content(BuildContext context) {
    final list = _filtered();
    return CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Logo(),
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: kInk),
              onPressed: () => tab.value = 1,
              icon: Badge(label: Text(bn(cart.count)), isLabelVisible: cart.count > 0, child: const Icon(Icons.shopping_cart_outlined)),
            ),
          ]),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => q = v.trim()),
                decoration: InputDecoration(
                  hintText: tr('পোশাক খুঁজুন...'),
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: filterCount > 0 ? kInk : Colors.white, foregroundColor: filterCount > 0 ? Colors.white : kInk, minimumSize: const Size(52, 52)),
              onPressed: _openFilter,
              icon: Badge(label: Text(bn(filterCount)), isLabelVisible: filterCount > 0, child: const Icon(Icons.tune)),
            ),
          ]),
        ),
      ),
      const SliverToBoxAdapter(child: LiveStrip()),
      const SliverToBoxAdapter(child: BannerCarousel()),
      const SliverToBoxAdapter(child: BundleSection()),
      const SliverToBoxAdapter(child: OutfitEntry()),
      const SliverToBoxAdapter(child: GallerySection()),
      const SliverToBoxAdapter(child: PollSection()),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final c in categories)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(c),
                    selected: cat == c,
                    showCheckmark: false,
                    selectedColor: kInk,
                    labelStyle: TextStyle(color: cat == c ? Colors.white : kInk),
                    onSelected: (_) => setState(() => cat = c),
                  ),
                ),
            ],
          ),
        ),
      ),
      if (list.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Center(
              child: store.loading
                  ? const CircularProgressIndicator(color: kGold)
                  : Text(
                      store.failed ? 'ইন্টারনেট সমস্যা 😕\nনিচে টেনে আবার চেষ্টা করুন' : 'কোনো পণ্য পাওয়া যায়নি 😕',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: kMuted, height: 1.6),
                    ),
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.78,
            ),
            itemCount: list.length,
            itemBuilder: (context, i) => ProductCard(list[i]),
          ),
        ),
    ]);
  }
}

const _slideColors = <List<Color>>[
  [kInk, Color(0xFF4A3B24)],
  [Color(0xFF8E1B2E), Color(0xFFD1495B)],
  [Color(0xFF1F3A68), Color(0xFF3F72AF)],
  [Color(0xFF1E5B3A), Color(0xFF4CAF7A)],
  [Color(0xFF5B2A86), Color(0xFFA06CD5)],
  [Color(0xFF9A6B1A), Color(0xFFE2B45A)],
];

/// হোমের অটো-স্লাইড অফার ব্যানার
class BannerCarousel extends StatefulWidget {
  const BannerCarousel({super.key});
  @override
  State<BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<BannerCarousel> {
  final ctrl = PageController();
  Timer? timer;
  int page = 0;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !ctrl.hasClients) return;
      final n = _slides().length;
      if (n < 2) return;
      ctrl.animateToPage((page + 1) % n, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    ctrl.dispose();
    super.dispose();
  }

  List<Map<String, String>> _slides() {
    if (store.customSlides.isNotEmpty) return store.customSlides;
    return [
      if (store.bannerTitle.isNotEmpty) {'title': store.bannerTitle, 'sub': store.bannerSub, 'image': ''},
      if (store.freeAbove > 0)
        {'title': 'ফ্রি ডেলিভারি 🚚', 'sub': '${money(store.freeAbove)} এর বেশি কিনলে ডেলিভারি চার্জ ফ্রি', 'image': ''},
      {'title': 'ক্যাশ অন ডেলিভারি', 'sub': 'পণ্য হাতে পেয়ে টাকা দিন', 'image': ''},
      {'title': 'রিসেলার হোন 🛍️', 'sub': 'মাত্র ৳৫০০ ফিতে নিজের ব্যবসা শুরু করুন', 'image': '', 'link': 'tab:reseller'},
      {'title': 'প্রিমিয়াম কোয়ালিটি', 'sub': '১০০% কটন, আরামদায়ক ও টেকসই', 'image': ''},
      {'title': 'নতুন কালেকশন', 'sub': 'পোলো ও টি-শার্টের নতুন ডিজাইন দেখুন', 'image': ''},
    ];
  }

  void _open(String link) {
    if (link.startsWith('product:')) {
      final id = link.substring(8);
      for (final p in store.items) {
        if (p.id == id) {
          Navigator.push(context, MaterialPageRoute(builder: (_) => ProductPage(p)));
          return;
        }
      }
    } else if (link.startsWith('url:')) {
      var u = link.substring(4).trim();
      if (!u.startsWith('http')) u = 'https://$u';
      launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
    } else if (link == 'tab:reseller') {
      tab.value = 2;
    }
  }

  @override
  Widget build(BuildContext context) {
    final slides = _slides();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      height: 170,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18)),
      child: Stack(children: [
        PageView.builder(
          controller: ctrl,
          itemCount: slides.length,
          onPageChanged: (i) => setState(() => page = i),
          itemBuilder: (_, i) => GestureDetector(
            onTap: (slides[i]['link'] ?? '').isEmpty ? null : () => _open(slides[i]['link']!),
            child: _slide(slides[i], i),
          ),
        ),
        Positioned(
          bottom: 8,
          left: 0,
          right: 0,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < slides.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: i == page ? 18 : 7,
                height: 7,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), color: i == page ? kLogoGold : Colors.white54),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _slide(Map<String, String> s, int i) {
            final img = s['image'] ?? '';
            final title = s['title'] ?? '';
            final sub = s['sub'] ?? '';
            final texts = Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (title.isNotEmpty)
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kLogoGold, fontSize: 22, fontWeight: FontWeight.bold, height: 1.25)),
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14)),
              ],
            ]);
            if (img.isNotEmpty) {
              return Stack(fit: StackFit.expand, children: [
                picSrc(img, '', 0, BoxFit.cover),
                if (title.isNotEmpty || sub.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 26),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87]),
                    ),
                    child: texts,
                  ),
              ]);
            }
            return Container(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
              decoration: BoxDecoration(gradient: LinearGradient(colors: _slideColors[i % _slideColors.length])),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kLogoGold, fontSize: 24, fontWeight: FontWeight.bold, height: 1.25)),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(sub, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15)),
                ],
              ]),
            );
  }
}

class ProductCard extends StatelessWidget {
  final Product p;
  const ProductCard(this.p, {super.key});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ProductPage(p))),
      child: Ink(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Stack(children: [
              Positioned.fill(
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: p.bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(16))),
                  alignment: Alignment.center,
                  child: productPic(p, 56),
                ),
              ),
              Positioned(top: 4, right: 4, child: HeartButton(p.id)),
              if (p.preorder)
                Positioned(
                  bottom: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFF3A2C14), borderRadius: BorderRadius.circular(8)),
                    child: const Text('⏳ প্রি-অর্ডার', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ),
              if (p.onSale)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFFD32F2F), borderRadius: BorderRadius.circular(8)),
                    child: Text('-${bn(((p.oldPrice - p.price) * 100 / p.oldPrice).round())}%', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Row(children: [
                Text(money(p.price), style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
                if (p.onSale) ...[
                  const SizedBox(width: 6),
                  Text(money(p.oldPrice), style: const TextStyle(color: kMuted, fontSize: 12, decoration: TextDecoration.lineThrough)),
                ],
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ---------- পণ্যের পাতা ----------
class ProductPage extends StatefulWidget {
  final Product p;
  const ProductPage(this.p, {super.key});
  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  String? size;
  String? color;
  List<String> imgs = [];
  int pageNo = 0;

  @override
  void initState() {
    super.initState();
    final p = widget.p;
    if (p.image.isNotEmpty) imgs = [p.image];
    if (Api.enabled) {
      Api.product(p.id).then((m) {
        if (m == null || !mounted) return;
        final l = ((m['images'] as List?) ?? []).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
        if (l.isNotEmpty) setState(() => imgs = l);
      }).catchError((_) {});
    }
  }

  void toast(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final left = size == null ? null : p.stock[size!];
    return Scaffold(
      appBar: AppBar(actions: [
        IconButton(
          icon: const Icon(Icons.share_outlined),
          tooltip: tr('শেয়ার'),
          onPressed: () => Share.share('${p.name} — ${money(p.price)}\nSB Style Beyond-এ দেখুন: $kShopUrl?p=${p.id}'),
        ),
        HeartButton(p.id),
        const SizedBox(width: 8),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          height: 300,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(22)),
          child: Stack(children: [
            PageView.builder(
              itemCount: imgs.isEmpty ? 1 : imgs.length,
              onPageChanged: (i) => setState(() => pageNo = i),
              itemBuilder: (_, i) => picSrc(imgs.isEmpty ? '' : imgs[i], p.emoji, 110, BoxFit.contain),
            ),
            if (imgs.length > 1)
              Positioned(
                bottom: 10,
                left: 0,
                right: 0,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var i = 0; i < imgs.length; i++)
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: i == pageNo ? kGold : Colors.black26),
                    ),
                ]),
              ),
          ]),
        ),
        if (p.video.isNotEmpty || (p.view360 && imgs.length >= 3))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(children: [
              if (p.video.isNotEmpty)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse(p.video), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.play_circle_outline),
                    label: const Text('ভিডিও দেখুন'),
                  ),
                ),
              if (p.video.isNotEmpty && p.view360 && imgs.length >= 3) const SizedBox(width: 10),
              if (p.view360 && imgs.length >= 3)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => View360Page(p, imgs))),
                    icon: const Icon(Icons.threesixty),
                    label: const Text('৩৬০° ভিউ'),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: 16),
        Text(p.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(money(p.price), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: kGold)),
          if (p.onSale) ...[
            const SizedBox(width: 10),
            Text(money(p.oldPrice), style: const TextStyle(fontSize: 16, color: kMuted, decoration: TextDecoration.lineThrough)),
          ],
        ]),
        if (p.onSale) SaleTimer(p.saleEnd!),
        const SizedBox(height: 8),
        if (p.preorder)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFEFE6D2), borderRadius: BorderRadius.circular(12)),
            child: Text('⏳ প্রি-অর্ডার পণ্য${p.preorderNote.isEmpty ? '' : ': ${p.preorderNote}'}\nএখন অর্ডার করলে পণ্য আসার পর আপনাকে পাঠানো হবে।',
                style: const TextStyle(height: 1.5, fontWeight: FontWeight.bold)),
          ),
        if (p.coins > 0)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(12)),
            child: Text('🪙 এই পণ্য কিনলে প্রতি পিসে ${bn(p.coins)} কয়েন পাবেন', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF8A6A12))),
          ),
        Text(p.desc, style: const TextStyle(color: kMuted, height: 1.5)),
        const SizedBox(height: 16),
        Row(children: [
          const Text('সাইজ', style: TextStyle(fontWeight: FontWeight.bold)),
          const Spacer(),
          TextButton.icon(
            onPressed: () async {
              final avail = [for (final z in p.sizeList) if ((p.stock[z] ?? 1) > 0) z];
              final r = await showSizeFinder(context, avail);
              if (r != null && mounted) setState(() => size = r);
            },
            icon: const Icon(Icons.straighten, size: 18),
            label: const Text('আমার সাইজ কত?'),
          ),
        ]),
        Wrap(spacing: 8, children: [
          for (final s in p.sizeList)
            ChoiceChip(
              label: Text((p.stock[s] ?? 1) <= 0 ? '$s (শেষ)' : s),
              selected: size == s,
              showCheckmark: false,
              onSelected: (p.stock[s] ?? 1) <= 0 ? null : (_) => setState(() => size = s),
            ),
        ]),
        if (left != null && left > 0 && left <= 5)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('মাত্র ${bn(left)} পিস বাকি', style: const TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
          ),
        const SizedBox(height: 16),
        Text('রং${color == null ? '' : ': $color'}', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(spacing: 12, children: [
          for (final e in p.colorMap.entries)
            GestureDetector(
              onTap: () => setState(() => color = e.key),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: e.value,
                  shape: BoxShape.circle,
                  border: Border.all(color: color == e.key ? kGold : Colors.black26, width: color == e.key ? 3 : 1),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () {
            if (size == null || color == null) {
              toast('সাইজ ও রং বেছে নিন');
              return;
            }
            final cap = p.stock[size!];
            if (cap != null && cart.qtyOf(p.id, size!) + 1 > cap) {
              toast('এই সাইজের স্টকে আর নেই');
              return;
            }
            cart.add(p, size!, color!);
            Navigator.pop(context);
            toast('কার্টে যোগ হয়েছে ✓');
          },
          child: Text(p.preorder ? 'প্রি-অর্ডারে কার্টে যোগ করুন' : 'কার্টে যোগ করুন'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.flash_on),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), foregroundColor: kGold, side: const BorderSide(color: kGold)),
          onPressed: () {
            if (size == null || color == null) {
              toast('সাইজ ও রং বেছে নিন');
              return;
            }
            final cap = p.stock[size!];
            if (cap != null && cart.qtyOf(p.id, size!) + 1 > cap) {
              toast('এই সাইজের স্টকে আর নেই');
              return;
            }
            cart.add(p, size!, color!);
            Navigator.push(context, MaterialPageRoute(builder: (_) => const CheckoutPage()));
          },
          label: const Text('এখনই অর্ডার করুন', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        ),
        ChatButtons(p),
        ReviewsSection(p.id),
        RelatedProducts(p),
      ]),
    );
  }
}

/// অফার শেষ হওয়ার কাউন্টডাউন
class SaleTimer extends StatefulWidget {
  final DateTime end;
  const SaleTimer(this.end, {super.key});
  @override
  State<SaleTimer> createState() => _SaleTimerState();
}

class _SaleTimerState extends State<SaleTimer> {
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  String two(int n) => bn(n.toString().padLeft(2, '0'));

  @override
  Widget build(BuildContext context) {
    final d = widget.end.difference(DateTime.now());
    if (d.isNegative) return const Padding(padding: EdgeInsets.only(top: 6), child: Text('অফার শেষ', style: TextStyle(color: Color(0xFFB3261E))));
    final days = d.inDays;
    final txt = '${days > 0 ? '${bn(days)} দিন ' : ''}${two(d.inHours % 24)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: const Color(0xFFFDE8E8), borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Text('⚡ ফ্ল্যাশ সেল শেষ হতে ', style: TextStyle(color: Color(0xFFB3261E), fontWeight: FontWeight.bold)),
        Text(txt, style: const TextStyle(color: Color(0xFFB3261E), fontWeight: FontWeight.bold, fontSize: 16)),
      ]),
    );
  }
}

/// একই ক্যাটাগরির আরও পণ্য
class RelatedProducts extends StatelessWidget {
  final Product p;
  const RelatedProducts(this.p, {super.key});
  @override
  Widget build(BuildContext context) {
    final l = store.items.where((x) => x.id != p.id && x.cat == p.cat).take(8).toList();
    if (l.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('আরও দেখুন', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
      const SizedBox(height: 10),
      SizedBox(
        height: 210,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: l.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) => SizedBox(width: 150, child: ProductCard(l[i])),
        ),
      ),
      const SizedBox(height: 20),
    ]);
  }
}

String waNumber(String raw) {
  var d = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('0')) d = '88$d';
  return d;
}

/// পণ্যের পাতায় WhatsApp / Messenger-এ জিজ্ঞেস করার বাটন
class ChatButtons extends StatefulWidget {
  final Product p;
  const ChatButtons(this.p, {super.key});
  @override
  State<ChatButtons> createState() => _ChatButtonsState();
}

class _ChatButtonsState extends State<ChatButtons> {
  Map<String, dynamic> info = {};

  @override
  void initState() {
    super.initState();
    if (Api.enabled) {
      Api.support().then((m) {
        if (m != null && mounted) setState(() => info = m);
      }).catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final wa = (info['whatsapp'] ?? '').toString().trim();
    var fb = (info['fb'] ?? '').toString().trim();
    final idm = RegExp(r'[?&]id=(\d+)').firstMatch(fb);
    if (idm != null) {
      fb = idm.group(1)!;
    } else if (fb.contains('/')) {
      fb = fb.split('?').first.split('/').where((e) => e.isNotEmpty).last;
    }
    if (wa.isEmpty && fb.isEmpty) return const SizedBox.shrink();
    final p = widget.p;
    final msg = 'আসসালামু আলাইকুম, আমি এই পণ্যটি সম্পর্কে জানতে চাই: ${p.name} (${money(p.price)})';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        if (wa.isNotEmpty)
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.chat, color: Color(0xFF1FA855)),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), foregroundColor: const Color(0xFF1FA855), side: const BorderSide(color: Color(0xFF1FA855))),
              label: const Text('WhatsApp'),
              onPressed: () => launchUrl(Uri.parse('https://wa.me/${waNumber(wa)}?text=${Uri.encodeComponent(msg)}'), mode: LaunchMode.externalApplication),
            ),
          ),
        if (wa.isNotEmpty && fb.isNotEmpty) const SizedBox(width: 10),
        if (fb.isNotEmpty)
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(Icons.message, color: Color(0xFF1877F2)),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), foregroundColor: const Color(0xFF1877F2), side: const BorderSide(color: Color(0xFF1877F2))),
              label: const Text('Messenger'),
              onPressed: () => launchUrl(Uri.parse('https://m.me/$fb'), mode: LaunchMode.externalApplication),
            ),
          ),
      ]),
    );
  }
}

/// রেটিং ও রিভিউ
class ReviewsSection extends StatefulWidget {
  final String pid;
  const ReviewsSection(this.pid, {super.key});
  @override
  State<ReviewsSection> createState() => _ReviewsSectionState();
}

class _ReviewsSectionState extends State<ReviewsSection> {
  List<Map<String, dynamic>> list = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Api.enabled) {
      setState(() => loading = false);
      return;
    }
    try {
      final l = await Api.reviews(widget.pid);
      if (mounted) setState(() => list = l);
    } catch (_) {}
    if (mounted) setState(() => loading = false);
  }

  void toast(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Widget stars(num r, {double size = 16}) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          Icon(i <= r.round() ? Icons.star : Icons.star_border, size: size, color: const Color(0xFFE2A21A)),
      ]);

  Future<void> _write() async {
    if (!auth.loggedIn) {
      toast('রিভিউ দিতে আগে লগইন করুন (প্রোফাইল থেকে)');
      return;
    }
    var rating = 5;
    final tc = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('আপনার রিভিউ'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 1; i <= 5; i++)
                IconButton(
                  onPressed: () => setS(() => rating = i),
                  icon: Icon(i <= rating ? Icons.star : Icons.star_border, color: const Color(0xFFE2A21A), size: 32),
                ),
            ]),
            TextField(controller: tc, maxLines: 3, maxLength: 500, decoration: InputDecoration(hintText: tr('পণ্য কেমন লাগলো? (ঐচ্ছিক)'))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('বাতিল')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('পাঠান')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      final saved = await Api.addReview(widget.pid, auth.uid, {
        'productId': widget.pid,
        'name': auth.name.isEmpty ? 'ক্রেতা' : auth.name,
        'rating': rating,
        'text': tc.text.trim(),
        'uid': auth.uid,
        'createdAt': DateTime.now(),
      }, t);
      toast(saved ? 'ধন্যবাদ! রিভিউ যোগ হয়েছে ✓' : 'আপনি এই পণ্যে আগেই রিভিউ দিয়েছেন');
      if (saved) _load();
    } catch (_) {
      toast('রিভিউ পাঠানো যায়নি, আবার চেষ্টা করুন');
    }
  }

  @override
  Widget build(BuildContext context) {
    final avg = list.isEmpty ? 0.0 : list.fold<num>(0, (a, r) => a + ((r['rating'] ?? 0) as num)) / list.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Divider(height: 36),
      Row(children: [
        const Text('রিভিউ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        const SizedBox(width: 10),
        if (list.isNotEmpty) ...[
          stars(avg),
          const SizedBox(width: 6),
          Text('${bn(avg.toStringAsFixed(1))} (${bn(list.length)})', style: const TextStyle(color: kMuted)),
        ],
      ]),
      const SizedBox(height: 8),
      if (loading)
        const Padding(padding: EdgeInsets.all(8), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
      else if (list.isEmpty)
        const Text('এখনও কোনো রিভিউ নেই। প্রথম রিভিউ আপনিই দিন!', style: TextStyle(color: kMuted)),
      for (final r in list.take(10))
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text((r['name'] ?? 'ক্রেতা').toString(), style: const TextStyle(fontWeight: FontWeight.bold))),
              stars((r['rating'] ?? 0) as num, size: 14),
            ]),
            if ((r['text'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(r['text'].toString(), style: const TextStyle(height: 1.4)),
            ],
          ]),
        ),
      const SizedBox(height: 4),
      OutlinedButton.icon(
        icon: const Icon(Icons.rate_review_outlined),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
        label: const Text('রিভিউ লিখুন'),
        onPressed: _write,
      ),
      const SizedBox(height: 20),
    ]);
  }
}

// ---------- কার্ট ----------
class OrderSummary extends StatelessWidget {
  const OrderSummary({super.key});

  Widget line(String a, String b, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(a, style: TextStyle(fontWeight: bold ? FontWeight.bold : null, fontSize: bold ? 17 : 14)),
          Text(b, style: TextStyle(fontWeight: bold ? FontWeight.bold : null, fontSize: bold ? 17 : 14)),
        ]),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: cart, builder: (context, _) => body());

  Widget body() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        line('সাবটোটাল', money(cart.subtotal)),
        if (cart.couponDiscount > 0) line('কুপন ছাড় (${cart.couponCode})', '− ${money(cart.couponDiscount)}'),
        if (cart.memberDiscount > 0) line('🏅 ${member.label} মেম্বার ছাড় (${bn(member.pct)}%)', '− ${money(cart.memberDiscount)}'),
        if (cart.outfitDiscount > 0) line('🧩 আউটফিট ছাড়', '− ${money(cart.outfitDiscount)}'),
        if (cart.bundleDiscount > 0) line('🎁 সেট অফার ছাড়', '− ${money(cart.bundleDiscount)}'),
        line('ডেলিভারি চার্জ', cart.delivery == 0 ? 'ফ্রি' : money(cart.delivery)),
        const Divider(),
        line('মোট', money(cart.total), bold: true),
      ]),
    );
  }
}

class CouponBox extends StatefulWidget {
  const CouponBox({super.key});
  @override
  State<CouponBox> createState() => _CouponBoxState();
}

class _CouponBoxState extends State<CouponBox> {
  final ctrl = TextEditingController();
  bool busy = false;

  void msg(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Future<void> apply() async {
    final code = ctrl.text.trim().toUpperCase();
    if (code.isEmpty) return;
    if (!Api.enabled) {
      msg('কুপন এখন চালু নেই');
      return;
    }
    setState(() => busy = true);
    try {
      final p = await Api.couponPercent(code);
      if (!mounted) return;
      if (p == null) {
        msg('কুপনটি সঠিক নয়');
      } else {
        cart.setCoupon(code, p);
        msg('কুপন প্রয়োগ হয়েছে: ${bn(p)}% ছাড় ✓');
      }
    } catch (_) {
      if (mounted) msg('ইন্টারনেট সমস্যা, আবার চেষ্টা করুন');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Expanded(
          child: TextField(
            controller: ctrl,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              hintText: tr('কুপন কোড'),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(90, 52)),
          onPressed: busy ? null : apply,
          child: busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('প্রয়োগ'),
        ),
      ]),
    );
  }
}

class CartPage extends StatelessWidget {
  const CartPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (cart.items.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('🛍️', style: TextStyle(fontSize: 72)),
          const SizedBox(height: 8),
          const Text('কার্ট খালি', style: TextStyle(color: kMuted)),
          const SizedBox(height: 16),
          SizedBox(
            width: 240,
            child: FilledButton(onPressed: () => tab.value = 0, child: const Text('কেনাকাটা শুরু করুন')),
          ),
        ]),
      );
    }
    return Column(children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Align(alignment: Alignment.centerLeft, child: Text('আপনার কার্ট', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          for (final i in cart.items)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                Container(
                  width: 64,
                  height: 64,
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: i.product.bg, borderRadius: BorderRadius.circular(12)),
                  child: productPic(i.product, 32),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.product.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text('সাইজ ${i.size} · ${i.color}', style: const TextStyle(color: kMuted, fontSize: 12)),
                    Text(money(i.product.price), style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
                  ]),
                ),
                Row(children: [
                  IconButton(onPressed: () => cart.change(i, -1), icon: const Icon(Icons.remove_circle_outline)),
                  Text(bn(i.qty)),
                  IconButton(onPressed: () => cart.change(i, 1), icon: const Icon(Icons.add_circle_outline)),
                ]),
              ]),
            ),
          const CouponBox(),
          const OrderSummary(),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CheckoutPage())),
          child: const Text('চেকআউটে যান'),
        ),
      ),
    ]);
  }
}

// ---------- চেকআউট ----------
class CheckoutPage extends StatefulWidget {
  const CheckoutPage({super.key});
  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  final form = GlobalKey<FormState>();
  final nameC = TextEditingController();
  final phoneC = TextEditingController();
  final addrC = TextEditingController();
  final trxC = TextEditingController();
  final payPhoneC = TextEditingController();
  String pay = 'ক্যাশ অন ডেলিভারি';
  bool sending = false;
  Map<String, dynamic> payInfo = {};
  int walletBal = 0;
  bool useWallet = false;

  int get walletUsed => useWallet ? (walletBal < cart.total ? walletBal : cart.total) : 0;
  bool get walletCovers => walletUsed > 0 && walletUsed >= cart.total;

  @override
  void initState() {
    super.initState();
    if (Api.enabled && auth.loggedIn) {
      auth.token().then((t) async {
        if (t == null) return;
        final b = await Api.walletBalance(auth.uid, t);
        if (mounted) setState(() => walletBal = b);
      }).catchError((_) {});
    }
    nameC.text = auth.name;
    phoneC.text = auth.phone;
    SavedAddress.load().then((a) {
      if (!mounted) return;
      if (nameC.text.isEmpty) nameC.text = a.name;
      if (phoneC.text.isEmpty) phoneC.text = a.phone;
      if (addrC.text.isEmpty) addrC.text = a.text;
    });
    if (Api.enabled) {
      Api.paymentInfo().then((m) {
        if (m != null && mounted) setState(() => payInfo = m);
      }).catchError((_) {});
    }
  }

  String numberOf(String m) => ((m == 'bKash' ? payInfo['bkash'] : payInfo['nagad']) ?? '').toString();
  bool get online => (pay == 'bKash' || pay == 'Nagad') && !walletCovers;

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    if (Api.enabled) {
      setState(() => sending = true);
      try {
        final token = auth.loggedIn ? await auth.token() : null;
        final order = <String, dynamic>{
          'customer': {
            'name': nameC.text.trim(),
            'phone': phoneC.text.trim(),
            'address': addrC.text.trim(),
            'area': cart.dhaka ? 'ঢাকার ভেতরে' : 'ঢাকার বাইরে',
            if ((await Birthday.load()).isNotEmpty) 'birthday': await Birthday.load(),
          },
          'items': [
            for (final i in cart.items)
              {
                'productId': i.product.id,
                'name': i.product.name,
                'size': i.size,
                'color': i.color,
                'qty': i.qty,
                'price': i.product.price,
                if (i.product.preorder) 'preorder': true,
              }
          ],
          'subtotal': cart.subtotal,
          'discount': cart.discount,
          'delivery': cart.delivery,
          'total': cart.total,
          'coupon': cart.couponCode,
          'payment': walletCovers ? 'ওয়ালেট' : (walletUsed > 0 ? '$pay + ওয়ালেট ${money(walletUsed)}' : pay),
          'status': 'নতুন',
          'createdAt': DateTime.now(),
        };
        if (online) {
          order['trxId'] = trxC.text.trim().toUpperCase();
          order['payPhone'] = payPhoneC.text.trim();
        }
        if (token != null) order['uid'] = auth.uid;
        if (walletUsed > 0 && token != null) {
          order['walletUsed'] = walletUsed;
          await Api.placeOrderWallet(order, auth.uid, walletUsed, walletBal, token);
        } else {
          await Api.placeOrder(order, token: token);
        }
        if (auth.loggedIn) auth.savePhone(phoneC.text.trim());
      } catch (_) {
        if (mounted) setState(() => sending = false);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('অর্ডার পাঠানো যায়নি, ইন্টারনেট দেখে আবার চেষ্টা করুন')));
        return;
      }
    }
    cart.clear();
    tab.value = 0;
    nav.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const DonePage()), (r) => false);
  }

  InputDecoration deco(String hint) => InputDecoration(
        hintText: tr(hint),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
    final methods = <String>[
      'ক্যাশ অন ডেলিভারি',
      if (numberOf('bKash').isNotEmpty) 'bKash',
      if (numberOf('Nagad').isNotEmpty) 'Nagad',
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('ডেলিভারির তথ্য')),
      body: Form(
        key: form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(controller: nameC, decoration: deco('আপনার নাম'), validator: (v) => (v ?? '').trim().isEmpty ? tr('নাম দিন') : null),
          const SizedBox(height: 10),
          TextFormField(
            controller: phoneC,
            decoration: deco('মোবাইল নম্বর (01XXXXXXXXX)'),
            keyboardType: TextInputType.phone,
            validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
          ),
          const SizedBox(height: 10),
          TextFormField(controller: addrC, decoration: deco('পূর্ণ ঠিকানা'), validator: (v) => (v ?? '').trim().isEmpty ? tr('ঠিকানা দিন') : null),
          const SizedBox(height: 20),
          const Text('ডেলিভারি এলাকা', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            ChoiceChip(
              label: Text('ঢাকার ভেতরে (${money(store.feeDhaka)})'),
              selected: cart.dhaka,
              onSelected: (_) => setState(() => cart.setDhaka(true)),
            ),
            ChoiceChip(
              label: Text('ঢাকার বাইরে (${money(store.feeOutside)})'),
              selected: !cart.dhaka,
              onSelected: (_) => setState(() => cart.setDhaka(false)),
            ),
          ]),
          if (store.freeAbove > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${money(store.freeAbove)} বা বেশি কিনলে ডেলিভারি ফ্রি', style: const TextStyle(color: kMuted, fontSize: 13)),
            ),
          const SizedBox(height: 20),
          if (walletBal > 0)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(color: const Color(0xFFFBF5E9), borderRadius: BorderRadius.circular(14)),
              child: SwitchListTile(
                value: useWallet,
                onChanged: (v) => setState(() => useWallet = v),
                title: Text('ওয়ালেট ব্যবহার করুন (ব্যালেন্স ${money(walletBal)})'),
                subtitle: useWallet
                    ? Text(walletCovers ? 'পুরো টাকা ওয়ালেট থেকে কাটা হবে' : '${money(walletUsed)} ওয়ালেট থেকে, বাকি ${money(cart.total - walletUsed)} নিচের পদ্ধতিতে')
                    : null,
              ),
            ),
          if (!walletCovers) ...[
            const Text('পেমেন্ট পদ্ধতি', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final m in methods)
                ChoiceChip(label: Text(m), selected: pay == m, onSelected: (_) => setState(() => pay = m)),
            ]),
          ],
          if (online) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFBF5E9), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$pay নম্বর: ${numberOf(pay)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 6),
                Text('এই নম্বরে ${money(cart.total - walletUsed)} "সেন্ড মানি" করুন। তারপর নিচে ট্রানজেকশন আইডি (TrxID) ও যে নম্বর থেকে পাঠিয়েছেন তা লিখুন।',
                    style: const TextStyle(color: kMuted, height: 1.5)),
              ]),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: trxC,
              decoration: deco('TrxID (যেমন: 9K7A1B2C3D)'),
              textCapitalization: TextCapitalization.characters,
              validator: (v) => RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক TrxID দিন'),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: payPhoneC,
              decoration: deco('যে নম্বর থেকে টাকা পাঠিয়েছেন'),
              keyboardType: TextInputType.phone,
              validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
            ),
          ],
          const SizedBox(height: 20),
          const OrderSummary(),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: sending ? null : submit,
            child: sending
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Text('অর্ডার নিশ্চিত করুন'),
          ),
        ]),
      ),
    );
  }
}

class DonePage extends StatelessWidget {
  const DonePage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Text('🎉', style: TextStyle(fontSize: 72)),
            const SizedBox(height: 12),
            const Text('অর্ডার সফল হয়েছে!', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(
                Api.enabled
                    ? 'ধন্যবাদ! আপনার অর্ডারটি পেয়েছি, শীঘ্রই যোগাযোগ করা হবে।'
                    : 'ধন্যবাদ! আপনার অর্ডারটি শীঘ্রই পাঠানো হবে।\n(এটি ডেমো, আসল অর্ডার হয়নি)',
                textAlign: TextAlign.center,
                style: const TextStyle(color: kMuted, height: 1.6)),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const Shell()), (r) => false),
              child: const Text('আরও কেনাকাটা করুন'),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------- প্রোফাইল ----------
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('প্রোফাইল', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            const CircleAvatar(radius: 28, backgroundColor: Color(0xFFFBDCE8), child: Text('🙂', style: TextStyle(fontSize: 28))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(auth.loggedIn ? (auth.name.isEmpty ? 'আমার অ্যাকাউন্ট' : auth.name) : 'অতিথি ব্যবহারকারী',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(auth.loggedIn ? auth.contact : 'লগইন করলে নিজের অর্ডার দেখতে পারবেন',
                    style: const TextStyle(color: kMuted, fontSize: 12)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        if (!auth.loggedIn)
          FilledButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthPage())),
            child: const Text('লগইন / নতুন অ্যাকাউন্ট'),
          ),
        if (auth.loggedIn)
          Card(
            color: Colors.white,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              title: const Text('📦 আমার অর্ডার'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyOrdersPage())),
            ),
          ),
        for (final e in <List<Object>>[
          ['💰 আমার ওয়ালেট', const WalletPage()],
          ['🏢 কর্পোরেট / বাল্ক অর্ডার', const CorporatePage()],
          ['📱 মোবাইল রিচার্জ', const RechargePage()],
          ['🎁 পয়েন্ট, রেফার ও জন্মদিন', const LoyaltyPage()],
          ['❤️ পছন্দের তালিকা', const WishlistPage()],
          ['📍 ঠিকানা', const AddressPage()],
          ['🔔 নোটিফিকেশন', const NotificationsPage()],
          ['📲 অ্যাপ ডাউনলোড QR কোড', const ShareAppPage()],
          ['💬 সাহায্য ও সাপোর্ট', const SupportPage()],
        ])
          Card(
            color: Colors.white,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              title: Text(e[0] as String),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => e[1] as Widget)),
            ),
          ),
        Card(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(children: [
              const Expanded(child: m.Text('🌐 ভাষা / Language')),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'bn', label: m.Text('বাংলা')),
                  ButtonSegment(value: 'en', label: m.Text('English')),
                ],
                selected: {lang.value},
                onSelectionChanged: (v) => setLang(v.first),
              ),
            ]),
          ),
        ),
        if (auth.loggedIn)
          OutlinedButton(onPressed: () => auth.logout(), child: const Text('লগআউট')),
      ]),
    );
  }
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final form = GlobalKey<FormState>();
  final nameC = TextEditingController();
  final phoneC = TextEditingController();
  final emailC = TextEditingController();
  final idC = TextEditingController();
  final passC = TextEditingController();
  bool signup = false;
  bool byPhone = true;
  bool busy = false;
  String error = '';

  InputDecoration deco(String hint) => InputDecoration(
        hintText: tr(hint),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    final nav = Navigator.of(context);
    setState(() {
      busy = true;
      error = '';
    });
    try {
      if (signup) {
        await auth.register(nameC.text, phoneC.text, byPhone ? '' : emailC.text, passC.text);
      } else {
        await auth.login(idC.text, passC.text);
      }
      nav.pop();
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'কিছু একটা সমস্যা হয়েছে, আবার চেষ্টা করুন');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> forgot() async {
    final c = TextEditingController(text: idC.text);
    final messenger = ScaffoldMessenger.of(context);
    await showDialog<void>(
      context: context,
      builder: (dc) {
        String msg = '';
        bool loading = false;
        return StatefulBuilder(builder: (dc, setD) {
          return AlertDialog(
            title: const Text('পাসওয়ার্ড ভুলে গেছেন?'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('ইমেইল বা ফোন নম্বর দিন।', style: TextStyle(color: kMuted)),
              const SizedBox(height: 10),
              TextField(controller: c, decoration: deco('ইমেইল বা ফোন নম্বর')),
              if (msg.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 10), child: Text(msg, style: const TextStyle(height: 1.5))),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dc), child: const Text('বন্ধ')),
              FilledButton(
                onPressed: loading
                    ? null
                    : () async {
                        final mail = AuthState.toEmail(c.text);
                        if (mail == null) {
                          setD(() => msg = 'সঠিক ইমেইল বা ফোন নম্বর দিন');
                          return;
                        }
                        if (mail.endsWith(AuthState.phoneDomain)) {
                          setD(() => msg =
                              'ফোন নম্বরের অ্যাকাউন্টের পাসওয়ার্ড অ্যাপ থেকে রিসেট করা যায় না। প্রোফাইল → সাহায্য ও সাপোর্টে আমাদের জানান, আমরা অ্যাকাউন্ট ঠিক করে দেব।');
                          return;
                        }
                        setD(() {
                          loading = true;
                          msg = '';
                        });
                        try {
                          await auth.sendReset(mail);
                          setD(() => msg = 'রিসেটের লিংক ইমেইলে পাঠানো হয়েছে। ইনবক্স বা স্প্যাম ফোল্ডার দেখুন।');
                        } on AuthException catch (e) {
                          setD(() => msg = e.message);
                        } catch (_) {
                          setD(() => msg = 'পাঠানো যায়নি, আবার চেষ্টা করুন');
                        }
                        setD(() => loading = false);
                      },
                child: const Text('লিংক পাঠান'),
              ),
            ],
          );
        });
      },
    );
    messenger.hideCurrentSnackBar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(signup ? 'নতুন অ্যাকাউন্ট' : 'লগইন')),
      body: Form(
        key: form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (signup) ...[
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('ফোন নম্বর দিয়ে'), selected: byPhone, onSelected: (_) => setState(() => byPhone = true)),
              ChoiceChip(label: const Text('ইমেইল দিয়ে'), selected: !byPhone, onSelected: (_) => setState(() => byPhone = false)),
            ]),
            const SizedBox(height: 12),
            TextFormField(controller: nameC, decoration: deco('আপনার নাম'), validator: (v) => (v ?? '').trim().isEmpty ? tr('নাম দিন') : null),
            const SizedBox(height: 10),
            TextFormField(
              controller: phoneC,
              decoration: deco('মোবাইল নম্বর (01XXXXXXXXX)'),
              keyboardType: TextInputType.phone,
              validator: (v) => AuthState.normPhone(v ?? '') != null ? null : tr('সঠিক মোবাইল নম্বর দিন'),
            ),
            if (!byPhone) ...[
              const SizedBox(height: 10),
              TextFormField(
                controller: emailC,
                decoration: deco('ইমেইল'),
                keyboardType: TextInputType.emailAddress,
                validator: (v) => (v ?? '').contains('@') ? null : tr('সঠিক ইমেইল দিন'),
              ),
            ],
          ] else
            TextFormField(
              controller: idC,
              decoration: deco('ইমেইল বা ফোন নম্বর'),
              keyboardType: TextInputType.emailAddress,
              validator: (v) => AuthState.toEmail(v ?? '') != null ? null : tr('সঠিক ইমেইল বা ফোন নম্বর দিন'),
            ),
          const SizedBox(height: 10),
          TextFormField(
            controller: passC,
            decoration: deco('পাসওয়ার্ড (কমপক্ষে ৬ অক্ষর)'),
            obscureText: true,
            validator: (v) => (v ?? '').length >= 6 ? null : tr('কমপক্ষে ৬ অক্ষরের পাসওয়ার্ড দিন'),
          ),
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(error, style: const TextStyle(color: Color(0xFFB3261E))),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : submit,
            child: busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : Text(signup ? 'অ্যাকাউন্ট খুলুন' : 'লগইন করুন'),
          ),
          if (!signup) TextButton(onPressed: forgot, child: const Text('পাসওয়ার্ড ভুলে গেছেন?')),
          TextButton(
            onPressed: () => setState(() {
              signup = !signup;
              error = '';
            }),
            child: Text(signup ? 'আগে থেকেই অ্যাকাউন্ট আছে? লগইন করুন' : 'নতুন? অ্যাকাউন্ট খুলুন'),
          ),
        ]),
      ),
    );
  }
}

class MyOrdersPage extends StatefulWidget {
  const MyOrdersPage({super.key});
  @override
  State<MyOrdersPage> createState() => _MyOrdersPageState();
}

class _MyOrdersPageState extends State<MyOrdersPage> {
  late Future<List<Map<String, dynamic>>> future = load();
  Map<String, Map<String, dynamic>> rets = {};

  Future<List<Map<String, dynamic>>> load() async {
    final t = await auth.token();
    if (t == null) throw Exception('no token');
    try {
      rets = await Api.myReturns(auth.uid, t);
    } catch (_) {}
    return Api.myOrders(auth.uid, t);
  }

  Future<void> askReturn(Map<String, dynamic> o) async {
    String type = 'ফেরত';
    final reasonC = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('ফেরত / বদলের আবেদন'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              for (final t in ['ফেরত', 'বদল'])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(label: Text(t), selected: type == t, onSelected: (_) => set(() => type = t)),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: reasonC,
              maxLines: 3,
              maxLength: 400,
              decoration: InputDecoration(hintText: tr('কারণ লিখুন (যেমন: সাইজ ছোট হয়েছে)'), border: const OutlineInputBorder()),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('বাতিল')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('পাঠান')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final reason = reasonC.text.trim();
    if (reason.isEmpty) {
      toastMsg('কারণ লিখুন');
      return;
    }
    try {
      final t = await auth.token();
      if (t == null) throw Exception('no token');
      final c = (o['customer'] as Map?) ?? {};
      final done = await Api.addReturn(o['id'].toString(), {
        'orderId': o['id'].toString(),
        'uid': auth.uid,
        'type': type,
        'reason': reason,
        'name': '${c['name'] ?? auth.name}',
        'phone': '${c['phone'] ?? ''}',
        'status': 'নতুন',
        'createdAt': DateTime.now(),
      }, t);
      toastMsg(done ? 'আবেদন পাঠানো হয়েছে ✓ আমরা যোগাযোগ করব' : 'এই অর্ডারে আগেই আবেদন করা হয়েছে');
      if (done) {
        Api.tg('↩️ $type আবেদন!\n👤 ${c['name'] ?? ''}\n📞 ${c['phone'] ?? ''}\nঅর্ডার: ${o['id']}\nকারণ: $reason');
      }
      setState(() => future = load());
    } catch (_) {
      toastMsg('পাঠানো যায়নি, আবার চেষ্টা করুন');
    }
  }

  void toastMsg(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  String dateOf(dynamic v) {
    final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
    return d == null ? '' : '${bn(d.day)}/${bn(d.month)}/${bn(d.year)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('আমার অর্ডার')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('অর্ডার আনা যায়নি', style: TextStyle(color: kMuted)),
                TextButton(onPressed: () => setState(() => future = load()), child: const Text('আবার চেষ্টা করুন')),
              ]),
            );
          }
          final list = snap.data ?? [];
          if (list.isEmpty) return const Center(child: Text('এখনও কোনো অর্ডার নেই', style: TextStyle(color: kMuted)));
          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final o in list)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text(dateOf(o['createdAt']), style: const TextStyle(color: kMuted)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(color: const Color(0xFFFBF5E9), borderRadius: BorderRadius.circular(10)),
                      child: Text('${o['status'] ?? ''}', style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  for (final i in ((o['items'] as List?) ?? []))
                    Text('${i['name']} (${i['size']}, ${i['color']}) × ${bn(i['qty'] ?? 0)}'),
                  const SizedBox(height: 8),
                  Text('মোট ${money(((o['total'] ?? 0) as num).toInt())} · ${o['payment'] ?? ''}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: kGold)),
                  if ((o['trackingId'] ?? '').toString().isNotEmpty || (o['courier'] ?? '').toString().isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: const Color(0xFFFBF5E9), borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        Expanded(
                          child: Text('🚚 ${o['courier'] ?? ''}${(o['trackingId'] ?? '').toString().isNotEmpty ? '\nট্র্যাকিং নম্বর: ${o['trackingId']}' : ''}',
                              style: const TextStyle(height: 1.4)),
                        ),
                        if ((o['trackingId'] ?? '').toString().isNotEmpty)
                          TextButton(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: o['trackingId'].toString()));
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(const SnackBar(content: Text('নম্বর কপি হয়েছে')));
                            },
                            child: const Text('কপি'),
                          ),
                      ]),
                    ),
                  if (o['trxId'] != null)
                    Text(o['paid'] == true ? '✅ পেমেন্ট যাচাই হয়েছে' : '⏳ পেমেন্ট যাচাই চলছে',
                        style: const TextStyle(color: kMuted, fontSize: 13)),
                  if (rets[o['id']] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('↩️ ${rets[o['id']]!['type']} আবেদন: ${rets[o['id']]!['status']}',
                          style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
                    )
                  else if (o['status'] == 'ডেলিভারড')
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => askReturn(o),
                        icon: const Icon(Icons.assignment_return_outlined, size: 18),
                        label: const Text('ফেরত / বদলের আবেদন'),
                      ),
                    ),
                ]),
              ),
          ]);
        },
      ),
    );
  }
}


// ---------- পছন্দের তালিকা ----------
class Wishlist extends ChangeNotifier {
  final Set<String> ids = {};

  Future<void> restore() async {
    try {
      final sp = await SharedPreferences.getInstance();
      ids.addAll(sp.getStringList('sb_wish') ?? []);
    } catch (_) {}
  }

  bool has(String id) => ids.contains(id);

  Future<void> toggle(String id) async {
    if (!ids.remove(id)) ids.add(id);
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('sb_wish', ids.toList());
    } catch (_) {}
  }
}

final wish = Wishlist();

class HeartButton extends StatelessWidget {
  final String id;
  const HeartButton(this.id, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: wish,
        builder: (context, _) => IconButton(
          visualDensity: VisualDensity.compact,
          style: IconButton.styleFrom(backgroundColor: Colors.white70),
          icon: Icon(wish.has(id) ? Icons.favorite : Icons.favorite_border,
              color: wish.has(id) ? const Color(0xFFD32F2F) : kMuted, size: 22),
          onPressed: () => wish.toggle(id),
        ),
      );
}

class WishlistPage extends StatelessWidget {
  const WishlistPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('পছন্দের তালিকা')),
      body: ListenableBuilder(
        listenable: Listenable.merge([wish, store]),
        builder: (context, _) {
          final list = store.items.where((p) => wish.has(p.id)).toList();
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('এখনও কিছু পছন্দ করেননি।\nপণ্যের ছবির কোণায় ❤ চাপলে এখানে জমা হবে।',
                    textAlign: TextAlign.center, style: TextStyle(color: kMuted, height: 1.6)),
              ),
            );
          }
          return GridView.count(
            padding: const EdgeInsets.all(16),
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.78,
            children: [for (final p in list) ProductCard(p)],
          );
        },
      ),
    );
  }
}

// ---------- সেভ করা ঠিকানা ----------
class SavedAddress {
  final String name, phone, text;
  const SavedAddress(this.name, this.phone, this.text);

  static Future<SavedAddress> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return SavedAddress(sp.getString('sb_a_name') ?? '', sp.getString('sb_a_phone') ?? '', sp.getString('sb_a_text') ?? '');
    } catch (_) {
      return const SavedAddress('', '', '');
    }
  }

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('sb_a_name', name);
    await sp.setString('sb_a_phone', phone);
    await sp.setString('sb_a_text', text);
  }
}

class AddressPage extends StatefulWidget {
  const AddressPage({super.key});
  @override
  State<AddressPage> createState() => _AddressPageState();
}

class _AddressPageState extends State<AddressPage> {
  final nameC = TextEditingController();
  final phoneC = TextEditingController();
  final textC = TextEditingController();

  @override
  void initState() {
    super.initState();
    SavedAddress.load().then((a) {
      if (!mounted) return;
      nameC.text = a.name.isEmpty ? auth.name : a.name;
      phoneC.text = a.phone.isEmpty ? auth.phone : a.phone;
      textC.text = a.text;
    });
  }

  InputDecoration deco(String hint) => InputDecoration(
        hintText: tr(hint),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  Future<void> save() async {
    final m = ScaffoldMessenger.of(context);
    if (!RegExp(r'^01\d{9}$').hasMatch(phoneC.text.trim()) || textC.text.trim().isEmpty || nameC.text.trim().isEmpty) {
      m
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('নাম, সঠিক মোবাইল নম্বর ও ঠিকানা দিন')));
      return;
    }
    await SavedAddress(nameC.text.trim(), phoneC.text.trim(), textC.text.trim()).save();
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('ঠিকানা সেভ হয়েছে ✓ — অর্ডারের সময় নিজে থেকে বসবে')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('আমার ঠিকানা')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: nameC, decoration: deco('নাম')),
        const SizedBox(height: 10),
        TextField(controller: phoneC, decoration: deco('মোবাইল নম্বর (01XXXXXXXXX)'), keyboardType: TextInputType.phone),
        const SizedBox(height: 10),
        TextField(controller: textC, decoration: deco('পূর্ণ ঠিকানা'), maxLines: 3),
        const SizedBox(height: 16),
        FilledButton(onPressed: save, child: const Text('সেভ করুন')),
      ]),
    );
  }
}

// ---------- নোটিফিকেশন ----------
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  Future<List<Map<String, dynamic>>>? orders;

  @override
  void initState() {
    super.initState();
    if (auth.loggedIn && Api.enabled) orders = load();
  }

  Future<List<Map<String, dynamic>>> load() async {
    final t = await auth.token();
    if (t == null) return [];
    return Api.myOrders(auth.uid, t);
  }

  String msg(String st) {
    switch (st) {
      case 'প্যাকিং':
        return 'আপনার অর্ডারটি প্যাকিং হচ্ছে।';
      case 'শিপড':
        return 'আপনার অর্ডারটি পাঠানো হয়েছে।';
      case 'ডেলিভারড':
        return 'আপনার অর্ডারটি পৌঁছে গেছে। ধন্যবাদ!';
      case 'বাতিল':
        return 'আপনার অর্ডারটি বাতিল হয়েছে।';
      default:
        return 'আপনার অর্ডারটি আমরা পেয়েছি, শীঘ্রই কনফার্ম করা হবে।';
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget card(String title, String body) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(body, style: const TextStyle(color: kMuted, height: 1.5)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('নোটিফিকেশন')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (store.bannerTitle.isNotEmpty) card('🎁 ${store.bannerTitle}', store.bannerSub),
        if (!auth.loggedIn)
          card('অর্ডারের খবর', 'লগইন করে অর্ডার দিলে এখানে অর্ডারের অবস্থার খবর দেখতে পাবেন।')
        else
          FutureBuilder<List<Map<String, dynamic>>>(
            future: orders,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
              }
              final list = snap.data ?? [];
              if (list.isEmpty) return card('অর্ডারের খবর', 'এখনও কোনো অর্ডার নেই।');
              return Column(children: [
                for (final o in list)
                  card('📦 ${o['status'] ?? ''} — ${money(((o['total'] ?? 0) as num).toInt())}', msg('${o['status'] ?? ''}')),
              ]);
            },
          ),
      ]),
    );
  }
}

// ---------- অ্যাপ ডাউনলোড QR ----------
const kApkUrl = 'https://shafin132.github.io/sb-style-beyond/download/';

class ShareAppPage extends StatelessWidget {
  const ShareAppPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('অ্যাপ ডাউনলোড QR কোড')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('বন্ধু বা ক্রেতাকে এই QR কোড স্ক্যান করতে বলুন, তাহলে SB Style Beyond অ্যাপ নামবে।',
            textAlign: TextAlign.center, style: TextStyle(color: kMuted, height: 1.5)),
        const SizedBox(height: 18),
        Center(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: QrImageView(data: kApkUrl, size: 230, backgroundColor: Colors.white),
          ),
        ),
        const SizedBox(height: 10),
        const Text('শুধু অ্যান্ড্রয়েড ফোনের জন্য', textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 13)),
        const SizedBox(height: 18),
        FilledButton.icon(
          icon: const Icon(Icons.share),
          label: const Text('ডাউনলোড লিংক শেয়ার করুন'),
          onPressed: () => Share.share('SB Style Beyond অ্যাপ ডাউনলোড করুন: $kApkUrl'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          label: const Text('লিংক কপি করুন'),
          onPressed: () {
            Clipboard.setData(const ClipboardData(text: kApkUrl));
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(const SnackBar(content: Text('লিংক কপি হয়েছে ✓')));
          },
        ),
      ]),
    );
  }
}

// ---------- সাহায্য ও সাপোর্ট ----------
class SupportPage extends StatefulWidget {
  const SupportPage({super.key});
  @override
  State<SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends State<SupportPage> {
  Map<String, dynamic> info = {};

  @override
  void initState() {
    super.initState();
    if (Api.enabled) {
      Api.support().then((m) {
        if (m != null && mounted) setState(() => info = m);
      }).catchError((_) {});
    }
  }

  Widget row(String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: kMuted, fontSize: 13)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ]),
        ),
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(const SnackBar(content: Text('কপি হয়েছে')));
          },
          child: const Text('কপি'),
        ),
      ]),
    );
  }

  Widget faq(String q, String a) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(q, style: const TextStyle(fontWeight: FontWeight.w600)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(a, style: const TextStyle(color: kMuted, height: 1.6))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final note = (info['note'] ?? '').toString();
    final free = store.freeAbove > 0 ? ' ${money(store.freeAbove)} বা বেশি কিনলে ডেলিভারি ফ্রি।' : '';
    return Scaffold(
      appBar: AppBar(title: const Text('সাহায্য ও সাপোর্ট')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        row('ফোন', (info['phone'] ?? '').toString()),
        row('হোয়াটসঅ্যাপ', (info['whatsapp'] ?? '').toString()),
        row('সময়', (info['hours'] ?? '').toString()),
        if (note.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFFFBF5E9), borderRadius: BorderRadius.circular(16)),
            child: Text(note, style: const TextStyle(height: 1.6)),
          ),
        const SizedBox(height: 6),
        const Text('সাধারণ প্রশ্ন', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 8),
        faq('ডেলিভারি চার্জ কত?', 'ঢাকার ভেতরে ${money(store.feeDhaka)}, ঢাকার বাইরে ${money(store.feeOutside)}।$free'),
        faq('কীভাবে টাকা দেব?', 'ক্যাশ অন ডেলিভারি, অথবা বিকাশ/নগদে আগে পাঠিয়ে TrxID দিয়ে অর্ডার করতে পারবেন।'),
        faq('অর্ডারের অবস্থা কোথায় দেখব?', 'লগইন করে প্রোফাইল → আমার অর্ডার-এ দেখতে পাবেন।'),
      ]),
    );
  }
}


// ---------- রিসেলার ----------
Future<void> shareProduct(BuildContext context, Product p, List<String> imgs, String text) async {
  final m = ScaffoldMessenger.of(context);
  try {
    final files = <XFile>[];
    if (!kIsWeb) {
      for (var i = 0; i < imgs.length; i++) {
        final src = imgs[i];
        if (!src.startsWith('data:')) continue;
        final f = File('${Directory.systemTemp.path}/sb_${p.id}_$i.jpg');
        await f.writeAsBytes(base64Decode(src.substring(src.indexOf(',') + 1)));
        files.add(XFile(f.path, mimeType: 'image/jpeg'));
      }
    }
    if (files.isEmpty) {
      await Clipboard.setData(ClipboardData(text: text));
      m
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('বিবরণ কপি হয়েছে')));
    } else {
      await Share.shareXFiles(files, text: text);
    }
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('বিবরণ কপি হয়েছে')));
  }
}

InputDecoration _deco(String hint) => InputDecoration(
      hintText: tr(hint),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    );

class ResellerPage extends StatefulWidget {
  const ResellerPage({super.key});
  @override
  State<ResellerPage> createState() => _ResellerPageState();
}

class _ResellerPageState extends State<ResellerPage> {
  bool loading = true;
  String error = '';
  Map<String, dynamic>? me;
  Map<String, int> wholesale = {};

  @override
  void initState() {
    super.initState();
    if (auth.loggedIn) {
      load();
    } else {
      loading = false;
    }
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      me = await Api.reseller(auth.uid, t);
      if (me != null && me!['status'] == 'approved') wholesale = await Api.wholesale(t);
    } catch (_) {
      error = 'তথ্য আনা যায়নি, ইন্টারনেট দেখে আবার চেষ্টা করুন';
    }
    if (mounted) setState(() => loading = false);
  }

  Widget note(String emoji, String title, String body) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(emoji, style: const TextStyle(fontSize: 56)),
            const SizedBox(height: 10),
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(body, style: const TextStyle(color: kMuted, height: 1.6), textAlign: TextAlign.center),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (!auth.loggedIn) {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        note('🔐', 'আগে লগইন করুন', 'রিসেলার অ্যাকাউন্ট খুলতে প্রথমে নিজের অ্যাকাউন্টে লগইন করতে হবে।'),
        FilledButton(
          onPressed: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthPage()));
            if (auth.loggedIn && mounted) load();
          },
          child: const Text('লগইন / নতুন অ্যাকাউন্ট'),
        ),
      ]);
    } else if (loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (error.isNotEmpty) {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        note('📡', 'সমস্যা হয়েছে', error),
        TextButton(onPressed: load, child: const Text('আবার চেষ্টা করুন')),
      ]);
    } else if (me == null) {
      body = ResellerApply(onDone: load);
    } else if (me!['status'] == 'approved') {
      body = ResellerHome(wholesale);
    } else if (me!['status'] == 'rejected') {
      body = note('😕', 'আবেদন গ্রহণ করা যায়নি', 'বিস্তারিত জানতে সাহায্য ও সাপোর্ট পাতায় যোগাযোগ করুন।');
    } else {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        note('⏳', 'আবেদন যাচাই চলছে', 'আপনার ফি আমরা মিলিয়ে দেখছি। অনুমোদন হলেই এখানে সব পণ্য ও রিসেলার দাম দেখতে পাবেন।'),
        TextButton(onPressed: load, child: const Text('আবার দেখুন')),
      ]);
    }
    return Scaffold(appBar: AppBar(title: const Text('রিসেলার অ্যাকাউন্ট')), body: body);
  }
}

class ResellerApply extends StatefulWidget {
  final VoidCallback onDone;
  const ResellerApply({super.key, required this.onDone});
  @override
  State<ResellerApply> createState() => _ResellerApplyState();
}

class _ResellerApplyState extends State<ResellerApply> {
  final form = GlobalKey<FormState>();
  final nameC = TextEditingController();
  final phoneC = TextEditingController();
  final trxC = TextEditingController();
  final payPhoneC = TextEditingController();
  int fee = 500;
  Map<String, dynamic> payInfo = {};
  String pay = '';
  bool sending = false;
  String error = '';

  @override
  void initState() {
    super.initState();
    nameC.text = auth.name;
    phoneC.text = auth.phone;
    Api.resellerSettings().then((m) {
      final f = m?['fee'];
      if (mounted && f is num && f >= 0) setState(() => fee = f.toInt());
    }).catchError((_) {});
    Api.paymentInfo().then((m) {
      if (m != null && mounted) {
        setState(() {
          payInfo = m;
          final methods = this.methods;
          if (methods.isNotEmpty) pay = methods.first;
        });
      }
    }).catchError((_) {});
  }

  String numberOf(String m) => ((m == 'bKash' ? payInfo['bkash'] : payInfo['nagad']) ?? '').toString();
  List<String> get methods => [
        if (numberOf('bKash').isNotEmpty) 'bKash',
        if (numberOf('Nagad').isNotEmpty) 'Nagad',
      ];

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      sending = true;
      error = '';
    });
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      if (fee > 0) {
        final fresh = await Api.claimTrx(trxC.text.trim().toUpperCase(), auth.uid, t);
        if (!fresh) {
          if (mounted) {
            setState(() {
              sending = false;
              error = 'এই TrxID আগে ব্যবহার করা হয়েছে। সঠিক TrxID দিন।';
            });
          }
          return;
        }
      }
      await Api.applyReseller(auth.uid, {
        'uid': auth.uid,
        'name': nameC.text.trim(),
        'phone': phoneC.text.trim(),
        'email': auth.email,
        if (fee > 0) 'payment': pay,
        if (fee > 0) 'trxId': trxC.text.trim().toUpperCase(),
        if (fee > 0) 'payPhone': payPhoneC.text.trim(),
        'fee': fee,
        'status': 'approved',
        'createdAt': DateTime.now(),
      }, t);
      if (fee > 0) {
        Api.tg('🛍️ নতুন রিসেলার চালু হয়েছে!\n👤 ${nameC.text.trim()}\n📞 ${phoneC.text.trim()}\n$pay TrxID: ${trxC.text.trim().toUpperCase()}\nপ্রেরকের নম্বর: ${payPhoneC.text.trim()}\n(অ্যাডমিনে গিয়ে টাকা পেয়েছেন কিনা যাচাই করুন)');
      } else {
        Api.tg('🛍️ নতুন রিসেলার (ফ্রি)!\n👤 ${nameC.text.trim()}\n📞 ${phoneC.text.trim()}');
      }
      widget.onDone();
    } catch (_) {
      if (mounted) {
        setState(() {
          sending = false;
          error = 'আবেদন পাঠানো যায়নি, আবার চেষ্টা করুন';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: form,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF1E1B18), Color(0xFF3A2C14)]),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('🛍️ রিসেলার হোন', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 22)),
            const SizedBox(height: 6),
            const Text('পুঁজি ছাড়াই নিজের ব্যবসা শুরু করুন। আমরা দিই পণ্য ও ডেলিভারি, লাভ আপনার।',
                style: TextStyle(color: Color(0xFFE9D7B0), height: 1.5)),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: const Color(0xFFD9A94B), borderRadius: BorderRadius.circular(20)),
              child: Text(fee == 0 ? '🎉 এখন সম্পূর্ণ ফ্রি!' : 'একবারের ফি মাত্র ${money(fee)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E1B18))),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final e in const [
            ['1', 'আবেদন', 'ফি পাঠিয়ে ফর্ম পূরণ'],
            ['2', 'সঙ্গে সঙ্গে চালু', 'Submit করলেই অ্যাকাউন্ট সক্রিয়'],
            ['3', 'বিক্রি শুরু', 'নিজের দামে বিক্রি'],
          ])
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                child: Column(children: [
                  CircleAvatar(radius: 13, backgroundColor: kGold, child: Text(e[0], style: const TextStyle(color: Colors.white, fontSize: 13))),
                  const SizedBox(height: 6),
                  Text(e[1], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  Text(e[2], textAlign: TextAlign.center, style: const TextStyle(color: kMuted, fontSize: 11.5, height: 1.3)),
                ]),
              ),
            ),
        ]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFFBF5E9), borderRadius: BorderRadius.circular(16)),
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('✅ কেন রিসেলার হবেন', style: TextStyle(fontWeight: FontWeight.bold)),
            SizedBox(height: 8),
            Text(
              '📸 সব পণ্যের ছবি ও বিবরণ পাবেন, ফেসবুকে বা যেখানে খুশি বিক্রি করুন\n'
              '💰 প্রতিটা পণ্যের আলাদা রিসেলার দাম, নিজের ইচ্ছামতো দামে বেচুন, লাভ আপনার\n'
              '🚚 প্যাকিং ও ডেলিভারি আমরা করব\n'
              '📊 নিজের বিক্রি ও লাভ অ্যাপেই দেখুন',
              style: TextStyle(height: 1.8),
            ),
          ]),
        ),
        const SizedBox(height: 18),
        const Text('আপনার তথ্য', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 8),
        TextFormField(controller: nameC, decoration: _deco('আপনার নাম'), validator: (v) => (v ?? '').trim().isEmpty ? tr('নাম দিন') : null),
        const SizedBox(height: 10),
        TextFormField(
          controller: phoneC,
          decoration: _deco('মোবাইল নম্বর (01XXXXXXXXX)'),
          keyboardType: TextInputType.phone,
          validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
        ),
        const SizedBox(height: 16),
        if (fee == 0) ...[
          if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error, style: const TextStyle(color: Color(0xFFB3261E)))),
          FilledButton(
            onPressed: sending ? null : submit,
            child: sending
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Text('বিনা ফিতে রিসেলার হোন'),
          ),
        ] else if (methods.isEmpty)
          const Text('ফি নেওয়ার নম্বর এখনো দেওয়া হয়নি। একটু পরে আবার চেষ্টা করুন বা সাপোর্টে যোগাযোগ করুন।', style: TextStyle(color: kMuted))
        else ...[
          const Text('ফি পাঠান', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final m in methods) ChoiceChip(label: Text(m), selected: pay == m, onSelected: (_) => setState(() => pay = m)),
          ]),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Text('$pay নম্বর: ${numberOf(pay)}\nএই নম্বরে ${money(fee)} "সেন্ড মানি" করুন। তারপর নিচে TrxID ও যে নম্বর থেকে পাঠিয়েছেন তা লিখুন।',
                style: const TextStyle(height: 1.6)),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: trxC,
            decoration: _deco('TrxID'),
            textCapitalization: TextCapitalization.characters,
            validator: (v) => RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক TrxID দিন'),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: payPhoneC,
            decoration: _deco('যে নম্বর থেকে টাকা পাঠিয়েছেন'),
            keyboardType: TextInputType.phone,
            validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
          ),
          if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error, style: const TextStyle(color: Color(0xFFB3261E)))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: sending ? null : submit,
            child: sending
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Text('Submit'),
          ),
        ],
        const SizedBox(height: 18),
        const Text('❓ সাধারণ প্রশ্ন', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 6),
        for (final q in [
          ['ফি লাগে কি?', fee == 0 ? 'এখন কোনো ফি নেই, সম্পূর্ণ ফ্রি। এই সুযোগ কতদিন থাকবে নিশ্চিত নয়।' : 'এটা একবারের রেজিস্ট্রেশন ফি, ফেরত হয় না। এরপর কোনো মাসিক খরচ নেই।'],
          ['কখন চালু হবে?', 'Submit করার সঙ্গে সঙ্গেই অ্যাকাউন্ট চালু হয়ে যায়। আমরা পরে পেমেন্ট মিলিয়ে দেখি, ভুল বা ভুয়া হলে বন্ধ করে দেওয়া হয়।'],
          ['টাকা কীভাবে পাব?', 'ডেলিভারড অর্ডারের লাভ আমরা আপনাকে পরিশোধ করব, হিসাব অ্যাপে দেখতে পাবেন।'],
        ])
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text(q[0], style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(q[1], style: const TextStyle(color: kMuted, height: 1.5))],
            ),
          ),
        TextButton.icon(
          onPressed: () async {
            final sp = await Api.support().catchError((_) => null);
            final n = '${sp?['whatsapp'] ?? ''}'.trim().isNotEmpty ? '${sp?['whatsapp']}' : '${sp?['phone'] ?? ''}';
            if (n.isEmpty) return;
            launchUrl(Uri.parse('https://wa.me/${waNumber(n)}?text=${Uri.encodeComponent('রিসেলার হওয়ার ব্যাপারে জানতে চাই')}'),
                mode: LaunchMode.externalApplication);
          },
          icon: const Icon(Icons.chat),
          label: const Text('প্রশ্ন আছে? WhatsApp-এ জিজ্ঞেস করুন'),
        ),
      ]),
    );
  }
}

class ResellerHome extends StatelessWidget {
  final Map<String, int> wholesale;
  const ResellerHome(this.wholesale, {super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(children: [
        const TabBar(tabs: [Tab(text: 'পণ্য'), Tab(text: 'আমার বিক্রি'), Tab(text: 'টাকা তোলা')]),
        Expanded(
          child: TabBarView(children: [
            ResellerProducts(wholesale),
            const ResellerOrders(),
            const ResellerWithdraw(),
          ]),
        ),
      ]),
    );
  }
}

/// রিসেলারের লাভের হিসাব: আয় − আগের পরিশোধ − পরিশোধিত তোলা − আটকে থাকা তোলা
Map<String, int> resellerBalance(List<Map<String, dynamic>> orders, List<Map<String, dynamic>> wds) {
  int earned = 0, legacyPaid = 0, wdPaid = 0, reserved = 0;
  for (final o in orders) {
    if (o['reseller'] == null || o['status'] != 'ডেলিভারড') continue;
    final pr = ((o['profit'] ?? 0) as num).toInt();
    earned += pr;
    if (o['profitPaid'] == true) legacyPaid += pr;
  }
  for (final w in wds) {
    final a = ((w['amount'] ?? 0) as num).toInt();
    final st = w['status'];
    if (st == 'paid') {
      wdPaid += a;
    } else if (st == 'pending' || st == 'approved' || st == 'processing') {
      reserved += a;
    }
  }
  final avail = earned - legacyPaid - wdPaid - reserved;
  return {'earned': earned, 'paid': legacyPaid + wdPaid, 'reserved': reserved, 'available': avail < 0 ? 0 : avail};
}

const _wdLabels = {
  'pending': 'অপেক্ষমাণ',
  'approved': 'অনুমোদিত',
  'processing': 'প্রসেসিং',
  'paid': 'পরিশোধিত',
  'rejected': 'বাতিল (অ্যাডমিন)',
  'cancelled': 'বাতিল (আপনি)',
};

class ResellerWithdraw extends StatefulWidget {
  const ResellerWithdraw({super.key});
  @override
  State<ResellerWithdraw> createState() => _ResellerWithdrawState();
}

class _ResellerWithdrawState extends State<ResellerWithdraw> {
  List<Map<String, dynamic>> orders = [], wds = [];
  bool loaded = false, failed = false, sending = false;
  String method = 'bKash', error = '';
  final amtC = TextEditingController(), accC = TextEditingController();
  final form = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    accC.text = auth.phone;
    load();
  }

  @override
  void dispose() {
    amtC.dispose();
    accC.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      orders = await Api.myOrders(auth.uid, t);
      wds = await Api.myResellerWds(auth.uid, t);
      failed = false;
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() => loaded = true);
  }

  Future<void> submit() async {
    if (sending || !form.currentState!.validate()) return;
    final amt = int.parse(amtC.text.trim());
    final acc = accC.text.trim();
    setState(() {
      sending = true;
      error = '';
    });
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      // পাঠানোর ঠিক আগে নতুন করে হিসাব — যাতে একই টাকা দুইবার না যায়
      orders = await Api.myOrders(auth.uid, t);
      wds = await Api.myResellerWds(auth.uid, t);
      final b = resellerBalance(orders, wds);
      if (amt > b['available']!) {
        setState(() => error = 'তোলার যোগ্য ব্যালেন্স এখন ${money(b['available']!)}');
        return;
      }
      final dup = wds.any((w) =>
          w['status'] == 'pending' && w['amount'] == amt && w['account'] == acc && DateTime.now().difference(DateTime.tryParse('${w['createdAt']}') ?? DateTime(2000)).inMinutes < 5);
      if (dup) {
        setState(() => error = 'একই রিকোয়েস্ট আগেই দেওয়া হয়েছে');
        return;
      }
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('নিশ্চিত করুন'),
          content: Text('${money(amt)} টাকা $method: $acc নম্বরে/অ্যাকাউন্টে তোলার রিকোয়েস্ট দেবেন? রিকোয়েস্ট দিলে এই টাকা আটকে থাকবে।'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('হ্যাঁ, দিন')),
          ],
        ),
      );
      if (ok != true) return;
      await Api.addResellerWd({
        'uid': auth.uid,
        'name': auth.name,
        'phone': auth.phone,
        'amount': amt,
        'method': method,
        'account': acc,
        'status': 'pending',
        'createdAt': DateTime.now(),
      }, auth.uid, t);
      amtC.clear();
      await load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('রিকোয়েস্ট পাঠানো হয়েছে ✓')));
    } catch (_) {
      if (mounted) setState(() => error = 'রিকোয়েস্ট যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> cancel(Map<String, dynamic> w) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('রিকোয়েস্ট বাতিল করবেন?'),
        content: const Text('বাতিল করলে টাকা আবার আপনার তোলার যোগ্য ব্যালেন্সে ফিরে আসবে।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('বাতিল করুন')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      await Api.cancelResellerWd('${w['id']}', auth.uid, ((w['amount'] ?? 0) as num).toInt(), t);
      await load();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('বাতিল হয়নি। আবার চেষ্টা করুন।')));
    }
  }

  Widget _stat(String label, String value, {Color color = kGold}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: kMuted, fontSize: 13)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19, color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Center(child: CircularProgressIndicator());
    if (failed && wds.isEmpty && orders.isEmpty) {
      return Center(
          child: TextButton(
              onPressed: () {
                setState(() => loaded = false);
                load();
              },
              child: const Text('আবার চেষ্টা করুন')));
    }
    final b = resellerBalance(orders, wds);
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: _stat('তোলার যোগ্য', money(b['available']!), color: Colors.green.shade700)),
          const SizedBox(width: 10),
          Expanded(child: _stat('আটকে আছে', money(b['reserved']!))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _stat('মোট পরিশোধ পেয়েছেন', money(b['paid']!))),
          const SizedBox(width: 10),
          Expanded(child: _stat('মোট অর্জিত লাভ', money(b['earned']!))),
        ]),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
          child: Form(
            key: form,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('💰 টাকা তোলার রিকোয়েস্ট', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 4),
              const Text('সর্বনিম্ন ৳১০০। আমরা যাচাই করে আপনার দেওয়া নম্বরে/অ্যাকাউন্টে টাকা পাঠাব।', style: TextStyle(color: kMuted, fontSize: 12.5, height: 1.5)),
              const SizedBox(height: 10),
              TextFormField(
                controller: amtC,
                decoration: _deco('কত টাকা (সর্বনিম্ন ৳১০০)'),
                keyboardType: TextInputType.number,
                validator: (v) {
                  final n = int.tryParse((v ?? '').trim());
                  if (n == null || n < 100) return tr('সর্বনিম্ন ১০০ টাকা দিন');
                  return null;
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: method,
                decoration: _deco('মাধ্যম'),
                items: const [
                  DropdownMenuItem(value: 'bKash', child: Text('bKash')),
                  DropdownMenuItem(value: 'Nagad', child: Text('Nagad')),
                  DropdownMenuItem(value: 'Bank', child: Text('Bank Transfer')),
                ],
                onChanged: (v) => setState(() => method = v ?? 'bKash'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: accC,
                decoration: _deco(method == 'Bank' ? 'ব্যাংকের নাম, অ্যাকাউন্ট নম্বর ও নাম' : 'বিকাশ/নগদ নম্বর'),
                keyboardType: method == 'Bank' ? TextInputType.text : TextInputType.phone,
                maxLines: method == 'Bank' ? 3 : 1,
                validator: (v) {
                  final x = (v ?? '').trim();
                  if (method == 'Bank') return x.length >= 8 && x.length <= 200 ? null : tr('ব্যাংকের বিস্তারিত দিন');
                  return RegExp(r'^01\d{9}$').hasMatch(x) ? null : tr('১১ ডিজিটের সঠিক নম্বর দিন');
                },
              ),
              if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error, style: const TextStyle(color: Color(0xFFB3261E)))),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: sending ? null : submit,
                child: sending
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : const Text('রিকোয়েস্ট পাঠান'),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        const Text('তোলার ইতিহাস', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 8),
        if (wds.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Center(child: Text('এখনও কোনো রিকোয়েস্ট নেই', style: TextStyle(color: kMuted)))),
        for (final w in wds)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(money(((w['amount'] ?? 0) as num).toInt()), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text(_wdLabels['${w['status']}'] ?? '${w['status']}',
                    style: TextStyle(fontWeight: FontWeight.bold, color: w['status'] == 'paid' ? Colors.green : (w['status'] == 'rejected' || w['status'] == 'cancelled') ? Colors.red : kGold)),
              ]),
              const SizedBox(height: 4),
              Text('${w['method']}: ${w['account']}', style: const TextStyle(color: kMuted, fontSize: 13)),
              if (w['trxId'] != null && '${w['trxId']}'.isNotEmpty) Text('ট্রানজেকশন আইডি: ${w['trxId']}', style: const TextStyle(fontSize: 13)),
              if (w['note'] != null && '${w['note']}'.isNotEmpty) Text('অ্যাডমিনের নোট: ${w['note']}', style: const TextStyle(fontSize: 13, color: kMuted)),
              if (w['status'] == 'pending')
                Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => cancel(w), child: const Text('বাতিল করুন'))),
            ]),
          ),
      ]),
    );
  }
}

class ResellerProducts extends StatelessWidget {
  final Map<String, int> wholesale;
  const ResellerProducts(this.wholesale, {super.key});

  @override
  Widget build(BuildContext context) {
    final list = store.items.where((p) => wholesale.containsKey(p.id)).toList();
    if (list.isEmpty) {
      return const Center(child: Text('এখনও রিসেলার পণ্য যোগ হয়নি', style: TextStyle(color: kMuted)));
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (final p in list)
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ResellerProductPage(p, wholesale[p.id]!))),
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Container(
                width: 72,
                height: 72,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(12)),
                child: productPic(p, 32),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('রিসেলার দাম ${money(wholesale[p.id]!)}', style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
                  Text('সাধারণ দাম ${money(p.price)}', style: const TextStyle(color: kMuted, fontSize: 13)),
                ]),
              ),
              const Icon(Icons.chevron_right),
            ]),
          ),
        ),
    ]);
  }
}

class ResellerOrders extends StatefulWidget {
  const ResellerOrders({super.key});
  @override
  State<ResellerOrders> createState() => _ResellerOrdersState();
}

class _ResellerOrdersState extends State<ResellerOrders> {
  late Future<List<Map<String, dynamic>>> future = load();

  Future<List<Map<String, dynamic>>> load() async {
    final t = await auth.token();
    if (t == null) throw Exception('login');
    final all = await Api.myOrders(auth.uid, t);
    return all.where((o) => o['reseller'] != null).toList();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) {
          return Center(child: TextButton(onPressed: () => setState(() => future = load()), child: const Text('আবার চেষ্টা করুন')));
        }
        final list = snap.data ?? [];
        int earned = 0, pending = 0;
        for (final o in list) {
          final pr = ((o['profit'] ?? 0) as num).toInt();
          if (o['status'] == 'ডেলিভারড') {
            earned += pr;
          } else if (o['status'] != 'বাতিল') {
            pending += pr;
          }
        }
        return RefreshIndicator(
          onRefresh: () async => setState(() => future = load()),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: _stat('অর্জিত লাভ', money(earned))),
              const SizedBox(width: 10),
              Expanded(child: _stat('অপেক্ষমাণ লাভ', money(pending))),
            ]),
            const SizedBox(height: 12),
            if (list.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('এখনও কোনো বিক্রি নেই', style: TextStyle(color: kMuted)))),
            for (final o in list)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text('${(o['customer'] as Map?)?['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text('${o['status'] ?? ''}', style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
                  ]),
                  const SizedBox(height: 6),
                  for (final i in ((o['items'] as List?) ?? [])) Text('${i['name']} (${i['size']}, ${i['color']}) × ${bn(i['qty'] ?? 0)}'),
                  const SizedBox(height: 6),
                  Text('ক্রেতা দেবে ${money(((o['total'] ?? 0) as num).toInt())} · আপনার লাভ ${money(((o['profit'] ?? 0) as num).toInt())}',
                      style: const TextStyle(color: kMuted, fontSize: 13)),
                ]),
              ),
          ]),
        );
      },
    );
  }

  Widget _stat(String label, String value) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: kMuted, fontSize: 13)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: kGold)),
        ]),
      );
}

class ResellerProductPage extends StatefulWidget {
  final Product p;
  final int wholesale;
  const ResellerProductPage(this.p, this.wholesale, {super.key});
  @override
  State<ResellerProductPage> createState() => _ResellerProductPageState();
}

class _ResellerProductPageState extends State<ResellerProductPage> {
  final form = GlobalKey<FormState>();
  final sellC = TextEditingController();
  final nameC = TextEditingController();
  final phoneC = TextEditingController();
  final addrC = TextEditingController();
  String? size;
  String? color;
  int qty = 1;
  bool dhaka = true;
  bool sending = false;
  List<String> imgs = [];

  @override
  void initState() {
    super.initState();
    final p = widget.p;
    sellC.text = '${p.price}';
    if (p.image.isNotEmpty) imgs = [p.image];
    Api.product(p.id).then((m) {
      if (m == null || !mounted) return;
      final l = ((m['images'] as List?) ?? []).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      if (l.isNotEmpty) setState(() => imgs = l);
    }).catchError((_) {});
  }

  int get sell => int.tryParse(sellC.text.trim()) ?? 0;
  int get sub => sell * qty;
  int get delivery {
    if (store.freeAbove > 0 && sub >= store.freeAbove) return 0;
    return dhaka ? store.feeDhaka : store.feeOutside;
  }

  int get profit => (sell - widget.wholesale) * qty;

  void toast(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    if (size == null || color == null) {
      toast('সাইজ ও রং বেছে নিন');
      return;
    }
    final cap = widget.p.stock[size!];
    if (cap != null && qty > cap) {
      toast('এই সাইজের স্টকে আছে মাত্র ${bn(cap)} পিস');
      return;
    }
    setState(() => sending = true);
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      final p = widget.p;
      await Api.placeOrder({
        'customer': {
          'name': nameC.text.trim(),
          'phone': phoneC.text.trim(),
          'address': addrC.text.trim(),
          'area': dhaka ? 'ঢাকার ভেতরে' : 'ঢাকার বাইরে',
        },
        'items': [
          {'productId': p.id, 'name': p.name, 'size': size!, 'color': color!, 'qty': qty, 'price': sell}
        ],
        'subtotal': sub,
        'discount': 0,
        'delivery': delivery,
        'total': sub + delivery,
        'coupon': '',
        'payment': 'ক্যাশ অন ডেলিভারি',
        'status': 'নতুন',
        'createdAt': DateTime.now(),
        'uid': auth.uid,
        'reseller': {'uid': auth.uid, 'name': auth.name, 'phone': auth.phone},
        'profit': profit,
        'wholesaleTotal': widget.wholesale * qty,
      }, token: t);
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('অর্ডার পাঠানো হয়েছে ✓ — "আমার বিক্রি" ট্যাবে দেখুন')));
    } catch (_) {
      if (mounted) setState(() => sending = false);
      toast('অর্ডার পাঠানো যায়নি, আবার চেষ্টা করুন');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    return Scaffold(
      appBar: AppBar(title: Text(p.name)),
      body: Form(
        key: form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          SizedBox(
            height: 200,
            child: imgs.length > 1
                ? ListView(scrollDirection: Axis.horizontal, children: [
                    for (final src in imgs)
                      Container(
                        width: 200,
                        margin: const EdgeInsets.only(right: 8),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(16)),
                        child: picSrc(src, p.emoji, 70, BoxFit.cover),
                      ),
                  ])
                : Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(16)),
                    child: picSrc(imgs.isEmpty ? '' : imgs.first, p.emoji, 80, BoxFit.contain),
                  ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => shareProduct(context, p, imgs, '${p.name}\nদাম: ${money(sell)}\n${p.desc}'),
            icon: const Icon(Icons.share),
            label: const Text('ছবি ও বিবরণ শেয়ার করুন'),
          ),
          const SizedBox(height: 12),
          Text('রিসেলার দাম ${money(widget.wholesale)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: kGold)),
          Text('সাধারণ দাম ${money(p.price)}', style: const TextStyle(color: kMuted)),
          const SizedBox(height: 6),
          Text(p.desc, style: const TextStyle(color: kMuted, height: 1.5)),
          const Divider(height: 28),
          const Text('অর্ডার তুলুন', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 10),
          const Text('সাইজ', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final s in p.sizeList)
              ChoiceChip(
                label: Text((p.stock[s] ?? 1) <= 0 ? '$s (শেষ)' : s),
                selected: size == s,
                showCheckmark: false,
                onSelected: (p.stock[s] ?? 1) <= 0 ? null : (_) => setState(() => size = s),
              ),
          ]),
          const SizedBox(height: 10),
          Text('রং${color == null ? '' : ': $color'}', style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Wrap(spacing: 12, children: [
            for (final e in p.colorMap.entries)
              GestureDetector(
                onTap: () => setState(() => color = e.key),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: e.value,
                    shape: BoxShape.circle,
                    border: Border.all(color: color == e.key ? kGold : Colors.black26, width: color == e.key ? 3 : 1),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            const Text('পরিমাণ', style: TextStyle(fontWeight: FontWeight.bold)),
            const Spacer(),
            IconButton(onPressed: qty > 1 ? () => setState(() => qty--) : null, icon: const Icon(Icons.remove_circle_outline)),
            Text(bn(qty), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            IconButton(onPressed: () => setState(() => qty++), icon: const Icon(Icons.add_circle_outline)),
          ]),
          const SizedBox(height: 6),
          TextFormField(
            controller: sellC,
            decoration: _deco('আপনার বিক্রির দাম (প্রতি পিস)'),
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            validator: (v) {
              final n = int.tryParse((v ?? '').trim()) ?? 0;
              return n >= widget.wholesale ? null : 'রিসেলার দামের (${money(widget.wholesale)}) কম হতে পারবে না';
            },
          ),
          const SizedBox(height: 16),
          const Text('ক্রেতার তথ্য', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextFormField(controller: nameC, decoration: _deco('ক্রেতার নাম'), validator: (v) => (v ?? '').trim().isEmpty ? tr('নাম দিন') : null),
          const SizedBox(height: 10),
          TextFormField(
            controller: phoneC,
            decoration: _deco('ক্রেতার মোবাইল (01XXXXXXXXX)'),
            keyboardType: TextInputType.phone,
            validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
          ),
          const SizedBox(height: 10),
          TextFormField(controller: addrC, decoration: _deco('ক্রেতার পূর্ণ ঠিকানা'), validator: (v) => (v ?? '').trim().isEmpty ? tr('ঠিকানা দিন') : null),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            ChoiceChip(label: Text('ঢাকার ভেতরে (${money(store.feeDhaka)})'), selected: dhaka, onSelected: (_) => setState(() => dhaka = true)),
            ChoiceChip(label: Text('ঢাকার বাইরে (${money(store.feeOutside)})'), selected: !dhaka, onSelected: (_) => setState(() => dhaka = false)),
          ]),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFFFBF5E9), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              _line('পণ্যের দাম', money(sub)),
              _line('ডেলিভারি', delivery == 0 ? 'ফ্রি' : money(delivery)),
              _line('ক্রেতা দেবে (ক্যাশ অন ডেলিভারি)', money(sub + delivery), bold: true),
              const Divider(),
              _line('আপনার লাভ', money(profit), bold: true),
            ]),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: sending ? null : submit,
            child: sending
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Text('অর্ডার পাঠান'),
          ),
        ]),
      ),
    );
  }

  Widget _line(String a, String b, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(child: Text(a, style: TextStyle(fontWeight: bold ? FontWeight.bold : null))),
          Text(b, style: TextStyle(fontWeight: bold ? FontWeight.bold : null)),
        ]),
      );
}


// ---------- জন্মদিন ----------
class Birthday {
  static const _k = 'sb_bday'; // MM-DD
  static Future<String> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return sp.getString(_k) ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> save(String v) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_k, v);
  }

  static bool isToday(String v) {
    final n = DateTime.now();
    return v == '${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }
}

// ---------- পয়েন্ট, রেফার, জন্মদিন ----------
class LoyaltyPage extends StatefulWidget {
  const LoyaltyPage({super.key});
  @override
  State<LoyaltyPage> createState() => _LoyaltyPageState();
}

class _LoyaltyPageState extends State<LoyaltyPage> {
  bool loading = true;
  int spent = 0, orders = 0;
  Map<String, dynamic> cfg = {};
  String bday = '', wa = '';

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    bday = await Birthday.load();
    try {
      cfg = (await Api.loyalty()) ?? {};
      final sp = await Api.support();
      wa = '${sp?['whatsapp'] ?? ''}'.trim().isNotEmpty ? '${sp?['whatsapp']}' : '${sp?['phone'] ?? ''}';
    } catch (_) {}
    try {
      final t = await auth.token();
      if (t != null) {
        final list = await Api.myOrders(auth.uid, t);
        for (final o in list.where((o) => o['status'] == 'ডেলিভারড')) {
          spent += ((o['total'] ?? 0) as num).toInt();
          orders++;
        }
      }
    } catch (_) {}
    if (mounted) setState(() => loading = false);
  }

  int get points => spent ~/ 100;
  String get tier => points >= 500 ? '🥇 গোল্ড' : points >= 200 ? '🥈 সিলভার' : '🥉 ব্রোঞ্জ';

  Future<void> pickBirthday() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(2000, 1, 1),
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
      helpText: tr('আপনার জন্মতারিখ'),
    );
    if (d == null) return;
    final v = '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    await Birthday.save(v);
    if (mounted) setState(() => bday = v);
  }

  Widget box(List<Widget> c) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c),
      );

  @override
  Widget build(BuildContext context) {
    final ref = (cfg['refCoupon'] ?? '').toString().trim();
    final bc = (cfg['bdayCoupon'] ?? '').toString().trim();
    final minRedeem = int.tryParse('${cfg['minRedeem'] ?? 100}') ?? 100;
    return Scaffold(
      appBar: AppBar(title: const Text('পয়েন্ট, রেফার ও জন্মদিন')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (bc.isNotEmpty && Birthday.isToday(bday))
                box([
                  const Text('🎂 শুভ জন্মদিন!', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  const Text('আজ আপনার জন্য বিশেষ কুপন:'),
                  const SizedBox(height: 6),
                  SelectableText(bc, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: kGold)),
                  const Text('চেকআউটে কুপন কোডের ঘরে বসান।', style: TextStyle(color: kMuted)),
                ]),
              box([
                Text('$tier সদস্য', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text('${bn(points)} পয়েন্ট', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: kGold)),
                Text('ডেলিভারড ${bn(orders)}টি অর্ডার · মোট কেনা ${money(spent)}\n(প্রতি ৳১০০ কেনায় ১ পয়েন্ট)',
                    style: const TextStyle(color: kMuted, height: 1.4)),
                const SizedBox(height: 8),
                Text('ব্রোঞ্জ → ২০০ পয়েন্টে সিলভার → ৫০০ পয়েন্টে গোল্ড', style: const TextStyle(color: kMuted, fontSize: 13)),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(12)),
                  child: Text('🥈 সিলভার: ${member.perks(1)}\n🥇 গোল্ড: ${member.perks(2)}', style: const TextStyle(height: 1.6, fontSize: 13)),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: points < minRedeem || wa.isEmpty
                      ? null
                      : () {
                          final msg = 'আসসালামু আলাইকুম, আমি ${auth.name} (${auth.phone}). আমার $points পয়েন্ট আছে, কুপনে রূপান্তর করতে চাই।';
                          launchUrl(Uri.parse('https://wa.me/${waNumber(wa)}?text=${Uri.encodeComponent(msg)}'),
                              mode: LaunchMode.externalApplication);
                        },
                  child: Text(points < minRedeem ? '${bn(minRedeem)} পয়েন্ট হলে কুপন নেওয়া যাবে' : 'পয়েন্ট দিয়ে কুপন চান (WhatsApp)'),
                ),
              ]),
              if (ref.isNotEmpty)
                box([
                  const Text('👥 বন্ধুকে রেফার করুন', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text('বন্ধুকে এই কুপন কোডটি দিন: $ref', style: const TextStyle(height: 1.4)),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () => Share.share('SB Style Beyond-এ কেনাকাটায় ছাড় পেতে কুপন কোড $ref ব্যবহার করুন। অ্যাপ: $kApkUrl'),
                    icon: const Icon(Icons.share),
                    label: const Text('শেয়ার করুন'),
                  ),
                ]),
              box([
                const Text('🎂 জন্মদিনের কুপন', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(bday.isEmpty ? 'জন্মতারিখ দিন, জন্মদিনে বিশেষ কুপন পাবেন।' : 'আপনার জন্মদিন: ${bn(int.parse(bday.substring(3)))}/${bn(int.parse(bday.substring(0, 2)))}',
                    style: const TextStyle(height: 1.4)),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: pickBirthday, child: Text(bday.isEmpty ? 'জন্মতারিখ দিন' : 'বদলান')),
              ]),
            ]),
    );
  }
}


// ---------- ফেসবুক লাইভ স্ট্রিপ ----------
class LiveStrip extends StatefulWidget {
  const LiveStrip({super.key});
  @override
  State<LiveStrip> createState() => _LiveStripState();
}

class _LiveStripState extends State<LiveStrip> {
  Map<String, dynamic>? d;

  @override
  void initState() {
    super.initState();
    Api.live().then((m) {
      if (mounted) setState(() => d = m);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final m = d;
    if (m == null || m['on'] != true) return const SizedBox.shrink();
    final link = '${m['link'] ?? ''}'.trim();
    final title = '${m['title'] ?? ''}'.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: link.isEmpty ? null : () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: const Color(0xFFC62828), borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            const Icon(Icons.circle, color: Colors.white, size: 12),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title.isEmpty ? 'লাইভ চলছে! এখনই দেখুন' : title,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
            if (link.isNotEmpty) const Text('দেখুন ›', style: TextStyle(color: Colors.white)),
          ]),
        ),
      ),
    );
  }
}


// ---------- মোবাইল রিচার্জ (হাতে করা হয়) ----------
const kOpColor = {
  'Grameenphone': Color(0xFF1B9AD6),
  'Robi': Color(0xFFE2231A),
  'Banglalink': Color(0xFFF58220),
  'Airtel': Color(0xFFD7263D),
  'Teletalk': Color(0xFF3FA535),
};

class RechargePage extends StatefulWidget {
  const RechargePage({super.key});
  @override
  State<RechargePage> createState() => _RechargePageState();
}

class _RechargePageState extends State<RechargePage> {
  final form = GlobalKey<FormState>();
  final numC = TextEditingController();
  final amtC = TextEditingController();
  final trxC = TextEditingController();
  final payPhoneC = TextEditingController();
  String op = 'Grameenphone';
  String kind = 'প্রিপেইড';
  String mode = 'recharge'; // recharge | pack
  String pay = '';
  Map<String, dynamic>? pack;
  Map<String, dynamic> payInfo = {}, cfg = {};
  List<Map<String, dynamic>> hist = [], packs = [];
  List<String> saved = []; // "op|number"
  bool sending = false, loaded = false;
  String error = '';
  static const ops = ['Grameenphone', 'Robi', 'Banglalink', 'Airtel', 'Teletalk'];

  String numberOf(String m) => ((m == 'bKash' ? payInfo['bkash'] : payInfo['nagad']) ?? '').toString();
  List<String> get methods => [if (numberOf('bKash').isNotEmpty) 'bKash', if (numberOf('Nagad').isNotEmpty) 'Nagad'];
  double get feePct => double.tryParse('${cfg['feePct'] ?? 0}') ?? 0;
  int get amount => mode == 'pack' ? (int.tryParse('${pack?['price'] ?? 0}') ?? 0) : (int.tryParse(amtC.text.trim()) ?? 0);
  int get total => amount + (amount * feePct / 100).ceil();

  @override
  void initState() {
    super.initState();
    amtC.addListener(() => setState(() {}));
    init();
  }

  Future<void> init() async {
    try {
      payInfo = (await Api.paymentInfo()) ?? {};
      if (methods.isNotEmpty) pay = methods.first;
    } catch (_) {}
    try {
      cfg = (await Api.rechargeCfg()) ?? {};
    } catch (_) {}
    try {
      final pk = await Api.rechargePacks();
      packs = ((pk?['items'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {}
    try {
      final sp = await SharedPreferences.getInstance();
      saved = sp.getStringList('sb_rnums') ?? [];
    } catch (_) {}
    await loadHist();
    if (mounted) setState(() => loaded = true);
  }

  Future<void> loadHist() async {
    try {
      final t = await auth.token();
      if (t != null) hist = await Api.myRecharges(auth.uid, t);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> saveNums() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('sb_rnums', saved);
    } catch (_) {}
  }

  Future<void> submit() async {
    if (mode == 'pack' && pack == null) {
      setState(() => error = 'একটা প্যাক বাছুন');
      return;
    }
    if (!form.currentState!.validate()) return;
    setState(() {
      sending = true;
      error = '';
    });
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      final trx = trxC.text.trim().toUpperCase();
      final fresh = await Api.claimTrx(trx, auth.uid, t);
      if (!fresh) {
        setState(() {
          sending = false;
          error = 'এই TrxID আগে ব্যবহার করা হয়েছে। সঠিক TrxID দিন।';
        });
        return;
      }
      final amt = amount, tot = total, num = numC.text.trim();
      await Api.addRecharge({
        'uid': auth.uid,
        'name': auth.name,
        'operator': op,
        'kind': kind,
        'number': num,
        'amount': amt,
        'total': tot,
        'pack': mode == 'pack' ? '${pack!['title']}' : '',
        'payment': pay,
        'trxId': trx,
        'payPhone': payPhoneC.text.trim(),
        'status': 'নতুন',
        'createdAt': DateTime.now(),
      }, t);
      Api.tg('📱 ${mode == 'pack' ? 'ইন্টারনেট প্যাক' : 'রিচার্জ'} অনুরোধ!\n$op ($kind)\nনম্বর: $num\n${mode == 'pack' ? 'প্যাক: ${pack!['title']}\n' : ''}রিচার্জ: ৳$amt · ক্রেতা পাঠিয়েছে: ৳$tot\n$pay TrxID: $trx\nপ্রেরক: ${payPhoneC.text.trim()}');
      final key = '$op|$num';
      saved.remove(key);
      saved.insert(0, key);
      if (saved.length > 6) saved = saved.sublist(0, 6);
      saveNums();
      numC.clear();
      amtC.clear();
      trxC.clear();
      payPhoneC.clear();
      if (mounted) {
        setState(() {
          sending = false;
          pack = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('অনুরোধ পাঠানো হয়েছে ✓ শীঘ্রই হয়ে যাবে')));
      }
      loadHist();
    } catch (_) {
      if (mounted) {
        setState(() {
          sending = false;
          error = 'পাঠানো যায়নি, আবার চেষ্টা করুন';
        });
      }
    }
  }

  Widget opCard(String o) {
    final c = kOpColor[o] ?? kGold;
    final sel = op == o;
    return GestureDetector(
      onTap: () => setState(() {
        op = o;
        pack = null;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: sel ? c : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c, width: 1.6),
        ),
        child: Text(o, style: TextStyle(fontWeight: FontWeight.bold, color: sel ? Colors.white : c)),
      ),
    );
  }

  Widget sectionTitle(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      );

  @override
  Widget build(BuildContext context) {
    final closed = cfg['on'] == false;
    final note = '${cfg['note'] ?? ''}';
    final myPacks = packs.where((p) => p['op'] == op).toList();
    final mySaved = saved.where((e) => e.startsWith('$op|')).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('মোবাইল রিচার্জ')),
      body: !loaded
          ? const Center(child: CircularProgressIndicator())
          : !auth.loggedIn
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('রিচার্জ করতে আগে প্রোফাইল থেকে লগইন করুন।', textAlign: TextAlign.center)))
              : Form(
                  key: form,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF1E1B18), Color(0xFF3A2C14)]),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('📱 মোবাইল রিচার্জ ও ইন্টারনেট প্যাক', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
                        const SizedBox(height: 6),
                        Text(
                          closed
                              ? '⛔ সেবা এখন সাময়িক বন্ধ।${note.isNotEmpty ? '\n$note' : ''}'
                              : 'বিকাশ/নগদে টাকা পাঠান, TrxID দিন, আমরা হাতে করে দেব (সাধারণত ১৫–৩০ মিনিট)।${note.isNotEmpty ? '\n$note' : ''}',
                          style: const TextStyle(color: Color(0xFFE9D7B0), height: 1.5),
                        ),
                      ]),
                    ),
                    if (!closed) ...[
                      sectionTitle('অপারেটর'),
                      Wrap(spacing: 8, runSpacing: 8, children: [for (final o in ops) opCard(o)]),
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, children: [
                        for (final k in ['প্রিপেইড', 'পোস্টপেইড']) ChoiceChip(label: Text(k), selected: kind == k, onSelected: (_) => setState(() => kind = k)),
                      ]),
                      sectionTitle('নম্বর'),
                      if (mySaved.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Wrap(spacing: 8, runSpacing: 4, children: [
                            for (final e in mySaved)
                              InputChip(
                                avatar: const Icon(Icons.bookmark, size: 16),
                                label: Text(e.split('|')[1]),
                                onPressed: () => setState(() => numC.text = e.split('|')[1]),
                                onDeleted: () {
                                  setState(() => saved.remove(e));
                                  saveNums();
                                },
                              ),
                          ]),
                        ),
                      TextFormField(
                        controller: numC,
                        decoration: _deco('যে নম্বরে হবে (01XXXXXXXXX)'),
                        keyboardType: TextInputType.phone,
                        validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
                      ),
                      const SizedBox(height: 14),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'recharge', label: Text('রিচার্জ'), icon: Icon(Icons.phone_android)),
                          ButtonSegment(value: 'pack', label: Text('ইন্টারনেট প্যাক'), icon: Icon(Icons.wifi)),
                        ],
                        selected: {mode},
                        onSelectionChanged: (v) => setState(() {
                          mode = v.first;
                          pack = null;
                          error = '';
                        }),
                      ),
                      if (mode == 'recharge') ...[
                        sectionTitle('পরিমাণ'),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final a in [20, 50, 100, 200, 500])
                            ActionChip(label: Text('৳${bn(a)}'), onPressed: () => setState(() => amtC.text = '$a')),
                        ]),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: amtC,
                          decoration: _deco('অথবা নিজে লিখুন (৳১০ – ৳৩০০০)'),
                          keyboardType: TextInputType.number,
                          validator: (v) {
                            if (mode != 'recharge') return null;
                            final n = int.tryParse((v ?? '').trim());
                            return n != null && n >= 10 && n <= 3000 ? null : '১০ থেকে ৩০০০ টাকার মধ্যে দিন';
                          },
                        ),
                      ] else ...[
                        sectionTitle('$op-এর প্যাক'),
                        if (myPacks.isEmpty)
                          const Text('এই অপারেটরের প্যাক এখনো যোগ করা হয়নি।', style: TextStyle(color: kMuted))
                        else
                          for (final pk in myPacks)
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: identical(pack, pk) ? kGold : Colors.transparent, width: 2),
                              ),
                              child: ListTile(
                                title: Text('${pk['title']}'),
                                trailing: Text(money(int.tryParse('${pk['price']}') ?? 0), style: const TextStyle(fontWeight: FontWeight.bold, color: kGold)),
                                onTap: () => setState(() => pack = pk),
                              ),
                            ),
                      ],
                      if (amount > 0 && feePct > 0)
                        Container(
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: const Color(0xFFFBF5E9), borderRadius: BorderRadius.circular(12)),
                          child: Text('রিচার্জ ${money(amount)} + সার্ভিস চার্জ ${money(total - amount)}', style: const TextStyle(height: 1.5)),
                        ),
                      sectionTitle('টাকা পাঠান'),
                      if (methods.isEmpty)
                        const Text('পেমেন্ট নম্বর এখনো দেওয়া হয়নি। পরে চেষ্টা করুন।', style: TextStyle(color: kMuted))
                      else ...[
                        Wrap(spacing: 8, children: [
                          for (final m in methods) ChoiceChip(label: Text(m), selected: pay == m, onSelected: (_) => setState(() => pay = m)),
                        ]),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                          child: Text(
                              '$pay নম্বর: ${numberOf(pay)}\nএই নম্বরে ${amount > 0 ? '${money(total)} ' : 'মোট টাকা '}"সেন্ড মানি" করুন, তারপর নিচে TrxID দিন।',
                              style: const TextStyle(height: 1.6)),
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: trxC,
                          decoration: _deco('TrxID'),
                          textCapitalization: TextCapitalization.characters,
                          validator: (v) => RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক TrxID দিন'),
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: payPhoneC,
                          decoration: _deco('যে নম্বর থেকে টাকা পাঠিয়েছেন'),
                          keyboardType: TextInputType.phone,
                          validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
                        ),
                        if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error, style: const TextStyle(color: Color(0xFFB3261E)))),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: sending ? null : submit,
                          child: sending
                              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                              : const Text('Submit'),
                        ),
                      ],
                    ],
                    if (hist.isNotEmpty) ...[
                      sectionTitle('আমার অনুরোধ'),
                      for (final h in hist)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                          child: Row(children: [
                            Expanded(
                                child: Text('${h['operator']} · ${h['number']}\n${'${h['pack'] ?? ''}'.isNotEmpty ? '${h['pack']} · ' : ''}৳${h['amount']}',
                                    style: const TextStyle(height: 1.5))),
                            Text('${h['status']}',
                                style: TextStyle(fontWeight: FontWeight.bold, color: h['status'] == 'সম্পন্ন' ? Colors.green : h['status'] == 'বাতিল' ? Colors.red : kGold)),
                          ]),
                        ),
                    ],
                  ]),
                ),
    );
  }
}


// ---------- ডিজাইন ভোট ----------
class PollSection extends StatefulWidget {
  const PollSection({super.key});
  @override
  State<PollSection> createState() => _PollSectionState();
}

class _PollSectionState extends State<PollSection> {
  List<Map<String, dynamic>> polls = [];

  @override
  void initState() {
    super.initState();
    Api.polls().then((l) {
      if (mounted) setState(() => polls = l.take(2).toList());
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (polls.isEmpty) return const SizedBox.shrink();
    return Column(children: [for (final p in polls) PollCard(key: ValueKey(p['id']), poll: p)]);
  }
}

class PollCard extends StatefulWidget {
  final Map<String, dynamic> poll;
  const PollCard({super.key, required this.poll});
  @override
  State<PollCard> createState() => _PollCardState();
}

class _PollCardState extends State<PollCard> {
  int? mine;
  List<int>? tally;
  bool busy = false;

  List<Map<String, dynamic>> get opts =>
      ((widget.poll['options'] as List?) ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  String get pid => widget.poll['id'].toString();

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    try {
      if (auth.loggedIn) mine = await Api.myVote(pid, auth.uid);
      if (mine != null) tally = await Api.pollTally(pid, opts.length);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> vote(int i) async {
    if (busy) return;
    if (!auth.loggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ভোট দিতে প্রোফাইল থেকে লগইন করুন')));
      return;
    }
    setState(() => busy = true);
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      await Api.castVote(pid, auth.uid, i, t);
      mine = await Api.myVote(pid, auth.uid) ?? i;
      tally = await Api.pollTally(pid, opts.length);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ভোট দেওয়া যায়নি, আবার চেষ্টা করুন')));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final o = opts;
    if (o.length < 2) return const SizedBox.shrink();
    final done = mine != null && tally != null;
    final sum = done ? tally!.fold<int>(0, (a, b) => a + b) : 0;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('🗳️ আপনার পছন্দ জানান', style: TextStyle(color: kGold, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text('${widget.poll['question'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 4),
        const Text('সবচেয়ে বেশি ভোট পাওয়া ডিজাইন উৎপাদনের জন্য বিবেচনা করা হবে।', style: TextStyle(color: kMuted, fontSize: 12.5)),
        const SizedBox(height: 10),
        SizedBox(
          height: 170,
          child: Row(children: [
            for (var i = 0; i < o.length; i++)
              Expanded(
                child: GestureDetector(
                  onTap: done ? null : () => vote(i),
                  child: Container(
                    margin: EdgeInsets.only(right: i == o.length - 1 ? 0 : 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F2EA),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: mine == i ? kGold : Colors.transparent, width: 2.5),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      Expanded(child: picSrc('${o[i]['image'] ?? ''}', '👕', 40, BoxFit.cover)),
                      Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(
                          done ? '${o[i]['label']}\n${sum == 0 ? 0 : (tally![i] * 100 / sum).round()}% · ${bn(tally![i])} ভোট' : '${o[i]['label']}',
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(done ? '✓ আপনার ভোট দেওয়া হয়েছে। ধন্যবাদ!' : (busy ? 'ভোট দেওয়া হচ্ছে...' : 'ছবিতে চাপ দিয়ে ভোট দিন'),
            style: TextStyle(color: done ? Colors.green : kMuted, fontSize: 13)),
      ]),
    );
  }
}


// ---------- ওয়ালেট (শুধু এই দোকানে কেনার ব্যালেন্স) ----------
class WalletPage extends StatefulWidget {
  const WalletPage({super.key});
  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  final form = GlobalKey<FormState>();
  final amtC = TextEditingController();
  final trxC = TextEditingController();
  final payPhoneC = TextEditingController();
  String pay = '';
  Map<String, dynamic> payInfo = {};
  List<Map<String, dynamic>> hist = [], wds = [];
  int balance = 0, coins = 0;
  bool loaded = false, sending = false, wdSending = false;
  String error = '', wdError = '';
  final wdAmtC = TextEditingController();
  final wdNumC = TextEditingController();
  final wdForm = GlobalKey<FormState>();
  String wdMethod = 'bKash';
  String pid = '';
  bool wdOn = false, trSending = false, trOn = true;
  String trError = '';
  List<Map<String, dynamic>> trs = [];
  final trIdC = TextEditingController();
  final trAmtC = TextEditingController();
  final trForm = GlobalKey<FormState>();

  String numberOf(String m) => ((m == 'bKash' ? payInfo['bkash'] : payInfo['nagad']) ?? '').toString();
  List<String> get methods => [if (numberOf('bKash').isNotEmpty) 'bKash', if (numberOf('Nagad').isNotEmpty) 'Nagad'];
  int get pendingWd => wds.where((w) => w['status'] == 'নতুন').fold<int>(0, (a, w) => a + ((w['amount'] ?? 0) as int));

  @override
  void initState() {
    super.initState();
    wdNumC.text = auth.phone;
    init();
  }

  Future<void> init() async {
    try {
      payInfo = (await Api.paymentInfo()) ?? {};
      if (methods.isNotEmpty) pay = methods.first;
    } catch (_) {}
    await load();
    if (mounted) setState(() => loaded = true);
  }

  Future<void> load() async {
    try {
      final t = await auth.token();
      if (t != null) {
        final wi = await Api.walletInfo(auth.uid, t);
        balance = wi[0];
        coins = wi[1];
        hist = await Api.myTopups(auth.uid, t);
        wds = await Api.myWithdrawals(auth.uid, t);
        pid = (await Api.ensurePid(auth.uid, auth.name, t)) ?? pid;
        trs = await Api.myTransfers(auth.uid, t);
        final wc = await Api.walletCfg();
        wdOn = wc?['withdrawOn'] == true;
        trOn = wc?['transferOn'] != false;
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  String fmtPid(String p) => p.length == 9 ? '${p.substring(0, 3)} ${p.substring(3, 6)} ${p.substring(6)}' : p;

  Future<void> doTransfer() async {
    if (!trForm.currentState!.validate()) return;
    final id = trIdC.text.replaceAll(RegExp(r'\s'), '');
    final amt = int.parse(trAmtC.text.trim());
    if (id == pid) {
      setState(() => trError = 'নিজের আইডিতে পাঠানো যাবে না');
      return;
    }
    if (amt > balance) {
      setState(() => trError = 'ব্যালেন্সে এত টাকা নেই');
      return;
    }
    setState(() {
      trSending = true;
      trError = '';
    });
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      final to = await Api.lookupPid(id, t);
      if (to == null) {
        setState(() {
          trSending = false;
          trError = 'এই আইডি পাওয়া যায়নি';
        });
        return;
      }
      final toName = '${to['name'] ?? ''}';
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('টাকা পাঠাবেন?'),
          content: Text('প্রাপক: ${toName.isEmpty ? id : toName}\nআইডি: ${fmtPid(id)}\nপরিমাণ: ${money(amt)}'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('বাতিল')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('পাঠান')),
          ],
        ),
      );
      if (ok != true) {
        setState(() => trSending = false);
        return;
      }
      await Api.transfer(
          from: auth.uid, fromName: auth.name, fromPid: pid, to: '${to['uid']}', toName: toName, toPid: id, amount: amt, token: t);
      trIdC.clear();
      trAmtC.clear();
      if (mounted) {
        setState(() => trSending = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${money(amt)} পাঠানো হয়েছে ✓')));
      }
      load();
    } catch (_) {
      if (mounted) {
        setState(() {
          trSending = false;
          trError = 'পাঠানো যায়নি, আবার চেষ্টা করুন';
        });
      }
    }
  }

  Future<void> submitWd() async {
    if (!wdForm.currentState!.validate()) return;
    final amt = int.parse(wdAmtC.text.trim());
    if (amt + pendingWd > balance) {
      setState(() => wdError = 'ব্যালেন্সের বেশি তোলা যাবে না (অপেক্ষমাণ আবেদন ${money(pendingWd)} ধরে)');
      return;
    }
    setState(() {
      wdSending = true;
      wdError = '';
    });
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      await Api.addWithdraw({
        'uid': auth.uid,
        'name': auth.name,
        'amount': amt,
        'method': wdMethod,
        'number': wdNumC.text.trim(),
        'status': 'নতুন',
        'createdAt': DateTime.now(),
      }, t);
      Api.tg('🏧 ওয়ালেট থেকে টাকা তোলার আবেদন!\n👤 ${auth.name}\nপরিমাণ: ৳$amt\n$wdMethod: ${wdNumC.text.trim()}');
      wdAmtC.clear();
      if (mounted) {
        setState(() => wdSending = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('আবেদন পাঠানো হয়েছে ✓ যাচাই করে পাঠানো হবে')));
      }
      load();
    } catch (_) {
      if (mounted) {
        setState(() {
          wdSending = false;
          wdError = 'পাঠানো যায়নি, আবার চেষ্টা করুন';
        });
      }
    }
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      sending = true;
      error = '';
    });
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      final trx = trxC.text.trim().toUpperCase();
      if (!await Api.claimTrx(trx, auth.uid, t)) {
        setState(() {
          sending = false;
          error = 'এই TrxID আগে ব্যবহার করা হয়েছে। সঠিক TrxID দিন।';
        });
        return;
      }
      final amt = int.parse(amtC.text.trim());
      await Api.addTopup({
        'uid': auth.uid,
        'name': auth.name,
        'amount': amt,
        'payment': pay,
        'trxId': trx,
        'payPhone': payPhoneC.text.trim(),
        'status': 'নতুন',
        'createdAt': DateTime.now(),
      }, t);
      Api.tg('💰 ওয়ালেটে টাকা জমার অনুরোধ!\n👤 ${auth.name}\nপরিমাণ: ৳$amt\n$pay TrxID: $trx\nপ্রেরক: ${payPhoneC.text.trim()}');
      amtC.clear();
      trxC.clear();
      payPhoneC.clear();
      if (mounted) {
        setState(() => sending = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('অনুরোধ পাঠানো হয়েছে ✓ যাচাই হলেই ব্যালেন্সে যোগ হবে')));
      }
      load();
    } catch (_) {
      if (mounted) {
        setState(() {
          sending = false;
          error = 'পাঠানো যায়নি, আবার চেষ্টা করুন';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('আমার ওয়ালেট')),
      body: !loaded
          ? const Center(child: CircularProgressIndicator())
          : !auth.loggedIn
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('ওয়ালেট ব্যবহার করতে আগে প্রোফাইল থেকে লগইন করুন।', textAlign: TextAlign.center)))
              : Form(
                  key: form,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF1E1B18), Color(0xFF3A2C14)]),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('ওয়ালেট ব্যালেন্স', style: TextStyle(color: Color(0xFFE9D7B0))),
                        const SizedBox(height: 4),
                        Text(money(balance), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 32)),
                        const SizedBox(height: 8),
                        const Text('এই ব্যালেন্স SB Style Beyond-এ কেনাকাটায় খরচ করা যাবে, অথবা আইডি দিয়ে অন্য অ্যাকাউন্টে পাঠানো যাবে।',
                            style: TextStyle(color: Color(0xFFE9D7B0), fontSize: 12.5, height: 1.5)),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(18)),
                      child: Row(children: [
                        const Text('🪙', style: TextStyle(fontSize: 30)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Text('কয়েন ব্যালেন্স', style: TextStyle(color: Color(0xFF8A6A12))),
                            Text('${bn(coins)} কয়েন', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 24, color: Color(0xFF8A6A12))),
                            const Text('কয়েন-চিহ্নিত পণ্য কিনলে অর্ডার ডেলিভারড হলে কয়েন জমা হয়।', style: TextStyle(fontSize: 12, color: kMuted, height: 1.4)),
                          ]),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Text('আমার ওয়ালেট আইডি', style: TextStyle(color: kMuted, fontSize: 12)),
                            Text(pid.isEmpty ? '...' : fmtPid(pid), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22, letterSpacing: 1.5, color: kGold)),
                          ]),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy),
                          onPressed: pid.isEmpty
                              ? null
                              : () {
                                  Clipboard.setData(ClipboardData(text: pid));
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('কপি হয়েছে')));
                                },
                        ),
                      ]),
                    ),
                    if (trOn) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                      child: Form(
                        key: trForm,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('💸 আইডি দিয়ে টাকা পাঠান', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          const SizedBox(height: 4),
                          const Text('যাকে পাঠাবেন তার ৯ ডিজিটের ওয়ালেট আইডি দিন। পাঠানোর পর ফেরত আনা যায় না।',
                              style: TextStyle(color: kMuted, fontSize: 12.5, height: 1.5)),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: trIdC,
                            decoration: _deco('প্রাপকের ৯ ডিজিটের আইডি'),
                            keyboardType: TextInputType.number,
                            validator: (v) => RegExp(r'^[1-9]\d{8}$').hasMatch((v ?? '').replaceAll(RegExp(r'\s'), '')) ? null : tr('৯ ডিজিটের সঠিক আইডি দিন'),
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: trAmtC,
                            decoration: _deco('কত টাকা (৳১০ – ৳৫০০০)'),
                            keyboardType: TextInputType.number,
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              return n != null && n >= 10 && n <= 5000 ? null : tr('১০ থেকে ৫০০০ টাকার মধ্যে দিন');
                            },
                          ),
                          if (trError.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(trError, style: const TextStyle(color: Color(0xFFB3261E)))),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: trSending || pid.isEmpty ? null : doTransfer,
                            child: trSending
                                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                                : const Text('টাকা পাঠান'),
                          ),
                        ]),
                      ),
                    ),
                    ],
                    if (trs.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const Text('পাঠানো ও পাওয়া', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      const SizedBox(height: 8),
                      for (final h in trs.take(15))
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                          child: Row(children: [
                            Expanded(
                              child: Text(
                                  h['from'] == auth.uid ? 'পাঠিয়েছেন: ${h['toName'] ?? ''}\nআইডি ${h['toPid']}' : 'পেয়েছেন: ${h['fromName'] ?? ''}\nআইডি ${h['fromPid']}',
                                  style: const TextStyle(height: 1.5)),
                            ),
                            Text('${h['from'] == auth.uid ? '-' : '+'}${money((h['amount'] ?? 0) as int)}',
                                style: TextStyle(fontWeight: FontWeight.bold, color: h['from'] == auth.uid ? Colors.red : Colors.green)),
                          ]),
                        ),
                    ],
                    const SizedBox(height: 18),
                    const Text('ওয়ালেটে টাকা যোগ করুন', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final a in [200, 500, 1000, 2000]) ActionChip(label: Text('৳${bn(a)}'), onPressed: () => setState(() => amtC.text = '$a')),
                    ]),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: amtC,
                      decoration: _deco('পরিমাণ (৳৫০ – ৳২০,০০০)'),
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      validator: (v) {
                        final n = int.tryParse((v ?? '').trim());
                        return n != null && n >= 50 && n <= 20000 ? null : '৫০ থেকে ২০,০০০ টাকার মধ্যে দিন';
                      },
                    ),
                    const SizedBox(height: 14),
                    if (methods.isEmpty)
                      const Text('পেমেন্ট নম্বর এখনো দেওয়া হয়নি। পরে চেষ্টা করুন।', style: TextStyle(color: kMuted))
                    else ...[
                      Wrap(spacing: 8, children: [
                        for (final m in methods) ChoiceChip(label: Text(m), selected: pay == m, onSelected: (_) => setState(() => pay = m)),
                      ]),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                        child: Text('$pay নম্বর: ${numberOf(pay)}\nএই নম্বরে ${int.tryParse(amtC.text) != null ? '৳${amtC.text} ' : 'টাকা '}"সেন্ড মানি" করুন, তারপর নিচে TrxID দিন। যাচাই হলে ব্যালেন্সে যোগ হবে।',
                            style: const TextStyle(height: 1.6)),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: trxC,
                        decoration: _deco('TrxID'),
                        textCapitalization: TextCapitalization.characters,
                        validator: (v) => RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক TrxID দিন'),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: payPhoneC,
                        decoration: _deco('যে নম্বর থেকে টাকা পাঠিয়েছেন'),
                        keyboardType: TextInputType.phone,
                        validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
                      ),
                      if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error, style: const TextStyle(color: Color(0xFFB3261E)))),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: sending ? null : submit,
                        child: sending
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                            : const Text('Submit'),
                      ),
                    ],
                    const SizedBox(height: 22),
                    if (!wdOn)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                        child: const Text('🏧 বিকাশ/নগদে টাকা তোলার সুবিধা শীঘ্রই চালু হবে।', style: TextStyle(color: kMuted, height: 1.5)),
                      )
                    else
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                      child: Form(
                        key: wdForm,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('🏧 টাকা তোলার আবেদন', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          const SizedBox(height: 4),
                          Text('ব্যালেন্স থেকে বিকাশ/নগদে তুলতে পারবেন (সর্বনিম্ন ৳১০০)। আমরা যাচাই করে সাধারণত ২৪ ঘণ্টার মধ্যে পাঠাব।${pendingWd > 0 ? '\nঅপেক্ষমাণ আবেদন: ${money(pendingWd)}' : ''}',
                              style: const TextStyle(color: kMuted, fontSize: 12.5, height: 1.5)),
                          const SizedBox(height: 10),
                          Wrap(spacing: 8, children: [
                            for (final m in ['bKash', 'Nagad']) ChoiceChip(label: Text(m), selected: wdMethod == m, onSelected: (_) => setState(() => wdMethod = m)),
                          ]),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: wdNumC,
                            decoration: _deco('যে $wdMethod নম্বরে টাকা পাবেন'),
                            keyboardType: TextInputType.phone,
                            validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: wdAmtC,
                            decoration: _deco('কত টাকা তুলবেন'),
                            keyboardType: TextInputType.number,
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              return n != null && n >= 100 && n <= 20000 ? null : '১০০ থেকে ২০,০০০ টাকার মধ্যে দিন';
                            },
                          ),
                          if (wdError.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(wdError, style: const TextStyle(color: Color(0xFFB3261E)))),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: wdSending || balance < 100 ? null : submitWd,
                            child: wdSending
                                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                                : Text(balance < 100 ? 'ব্যালেন্স ৳১০০-এর কম' : 'আবেদন পাঠান'),
                          ),
                        ]),
                      ),
                    ),
                    if (wds.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text('তোলার আবেদন', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      const SizedBox(height: 8),
                      for (final h in wds)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                          child: Row(children: [
                            Expanded(child: Text('৳${h['amount']} · ${h['method']}\n${h['number']}', style: const TextStyle(height: 1.5))),
                            Text('${h['status']}',
                                style: TextStyle(fontWeight: FontWeight.bold, color: h['status'] == 'সম্পন্ন' ? Colors.green : h['status'] == 'বাতিল' ? Colors.red : kGold)),
                          ]),
                        ),
                    ],
                    if (hist.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      const Text('জমার অনুরোধ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      const SizedBox(height: 8),
                      for (final h in hist)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                          child: Row(children: [
                            Expanded(child: Text('৳${h['amount']} · ${h['payment']}\nTrxID: ${h['trxId']}', style: const TextStyle(height: 1.5))),
                            Text('${h['status']}',
                                style: TextStyle(fontWeight: FontWeight.bold, color: h['status'] == 'সম্পন্ন' ? Colors.green : h['status'] == 'বাতিল' ? Colors.red : kGold)),
                          ]),
                        ),
                    ],
                  ]),
                ),
    );
  }
}


/// হোমে ওয়ালেট ব্যালেন্স: বিকাশের মতো চাপ দিলে ব্যালেন্স দেখায়, কিছুক্ষণ পর আবার লুকায়
class WalletPeek extends StatefulWidget {
  const WalletPeek({super.key});
  @override
  State<WalletPeek> createState() => _WalletPeekState();
}

class _WalletPeekState extends State<WalletPeek> {
  int? bal, coin;
  bool busy = false;
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> peek() async {
    if (busy) return;
    if (bal != null) {
      timer?.cancel();
      setState(() {
        bal = null;
        coin = null;
      });
      return;
    }
    if (!auth.loggedIn) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthPage()));
      return;
    }
    setState(() => busy = true);
    int? v, c;
    try {
      final t = await auth.token();
      if (t != null) {
        final w = await Api.walletInfo(auth.uid, t);
        v = w[0];
        c = w[1];
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      busy = false;
      bal = v;
      coin = c;
    });
    if (v == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('তথ্য আনা যায়নি, ইন্টারনেট দেখে আবার চেষ্টা করুন')));
      return;
    }
    timer?.cancel();
    timer = Timer(const Duration(seconds: 8), () {
      if (mounted) {
        setState(() {
          bal = null;
          coin = null;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: peek,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: kGold.withOpacity(0.4))),
              child: Row(children: [
                const Text('💰', style: TextStyle(fontSize: 20)),
                const SizedBox(width: 10),
                Expanded(
                  child: busy
                      ? const Align(alignment: Alignment.centerLeft, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                      : Text(bal == null ? 'ওয়ালেট ও কয়েন ব্যালেন্স দেখতে চাপুন' : 'ব্যালেন্স: ${money(bal!)}  ·  🪙 ${bn(coin ?? 0)} কয়েন',
                          style: TextStyle(fontWeight: FontWeight.bold, color: bal == null ? kMuted : kGold)),
                ),
                Icon(bal == null ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20, color: kMuted),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WalletPage())),
          child: const Text('+ টাকা'),
        ),
      ]),
    );
  }
}


/// উচ্চতা ও ওজন থেকে সাইজ বলে দেয়; বেছে নিলে সেই সাইজ ফেরত দেয়
Future<String?> showSizeFinder(BuildContext context, List<String> avail) async {
  String saved = '';
  try {
    saved = (await SharedPreferences.getInstance()).getString('sb_body') ?? '';
  } catch (_) {}
  final parts = saved.split('|');
  final hC = TextEditingController(text: parts.length == 3 ? parts[0] : '');
  final wC = TextEditingController(text: parts.length == 3 ? parts[1] : '');
  var fit = parts.length == 3 ? parts[2] : 'ঠিক';
  String? result, note;
  if (!context.mounted) return null;
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('📏 আপনার সাইজ খুঁজুন', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          const SizedBox(height: 4),
          const Text('উচ্চতা ও ওজন দিন, আমরা সাইজ বলে দেব। এটা আনুমানিক, ঢিলা বা টাইট পছন্দ অনুযায়ী বদলাতে পারে।',
              style: TextStyle(color: kMuted, fontSize: 12.5, height: 1.5)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(controller: hC, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('উচ্চতা (সেমি)'), hintText: '170', border: const OutlineInputBorder())),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(controller: wC, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('ওজন (কেজি)'), hintText: '65', border: const OutlineInputBorder())),
            ),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            for (final f in ['টাইট', 'ঠিক', 'ঢিলা']) ChoiceChip(label: Text(f), selected: fit == f, onSelected: (_) => setS(() => fit = f)),
          ]),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () async {
              final h = int.tryParse(hC.text.trim()), w = int.tryParse(wC.text.trim());
              if (h == null || w == null || h < 100 || h > 220 || w < 20 || w > 200) {
                setS(() {
                  result = null;
                  note = 'সঠিক উচ্চতা (১০০–২২০ সেমি) ও ওজন (২০–২০০ কেজি) দিন';
                });
                return;
              }
              var i = w < 50 ? 0 : w < 63 ? 1 : w < 76 ? 2 : w < 89 ? 3 : 4;
              if (h >= 178) i++;
              if (h < 158) i--;
              if (fit == 'ঢিলা') i++;
              if (fit == 'টাইট') i--;
              i = i.clamp(0, allSizes.length - 1);
              String? pick;
              for (var d = 0; d < allSizes.length && pick == null; d++) {
                for (final j in [i + d, i - d]) {
                  if (j >= 0 && j < allSizes.length && avail.contains(allSizes[j])) {
                    pick = allSizes[j];
                    break;
                  }
                }
              }
              try {
                (await SharedPreferences.getInstance()).setString('sb_body', '$h|$w|$fit');
              } catch (_) {}
              setS(() {
                result = pick;
                note = pick == null ? 'এখন কোনো সাইজ স্টকে নেই' : (pick == allSizes[i] ? null : 'আপনার সাইজ ${allSizes[i]}, কিন্তু স্টকে নেই। সবচেয়ে কাছের সাইজ দেখানো হলো।');
              });
            },
            child: const Text('সাইজ দেখুন'),
          ),
          if (note != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(note!, style: const TextStyle(color: Color(0xFFB3261E)))),
          if (result != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(14)),
              child: Text('আপনার জন্য সাইজ: $result', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: Color(0xFF8A6A12))),
            ),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: () => Navigator.pop(c, result), child: Text('সাইজ $result বেছে নিন')),
          ],
        ]),
      ),
    ),
  );
}


// ---------- সেট অফার ----------
class BundleSection extends StatelessWidget {
  const BundleSection({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final list = <Widget>[];
          for (final b in store.bundles) {
            final ps = <Product>[];
            for (final id in ((b['ids'] as List?) ?? [])) {
              final m = store.items.where((x) => x.id == id.toString());
              if (m.isNotEmpty) ps.add(m.first);
            }
            final pct = ((b['percent'] ?? 0) as num).toInt();
            if (ps.length < 2 || pct <= 0) continue;
            final sum = ps.fold<int>(0, (a, p) => a + p.price);
            final now = sum - sum * pct ~/ 100;
            list.add(InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BundlePage(b['title']?.toString() ?? 'সেট অফার', ps, pct))),
              child: Container(
                width: 230,
                margin: const EdgeInsets.only(right: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: kGold.withOpacity(0.5))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    for (final p in ps.take(4))
                      Container(
                        width: 44,
                        height: 44,
                        margin: const EdgeInsets.only(right: 6),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(10)),
                        alignment: Alignment.center,
                        child: productPic(p, 22),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  Text('${b['title'] ?? 'সেট অফার'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Row(children: [
                    Text(money(now), style: const TextStyle(fontWeight: FontWeight.bold, color: kGold, fontSize: 16)),
                    const SizedBox(width: 6),
                    Text(money(sum), style: const TextStyle(color: kMuted, decoration: TextDecoration.lineThrough)),
                  ]),
                  Text('সেটে ${bn(pct)}% ছাড়', style: const TextStyle(color: Color(0xFF2E7D32), fontSize: 12.5, fontWeight: FontWeight.bold)),
                ]),
              ),
            ));
          }
          if (list.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 0, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('🎁 সেট অফার', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 8),
              SizedBox(height: 150, child: ListView(scrollDirection: Axis.horizontal, children: list)),
            ]),
          );
        },
      );
}

class BundlePage extends StatefulWidget {
  final String title;
  final List<Product> ps;
  final int pct;
  const BundlePage(this.title, this.ps, this.pct, {super.key});
  @override
  State<BundlePage> createState() => _BundlePageState();
}

class _BundlePageState extends State<BundlePage> {
  late final Map<String, String?> size = {for (final p in widget.ps) p.id: _firstSize(p)};
  late final Map<String, String?> color = {for (final p in widget.ps) p.id: p.colorMap.keys.isEmpty ? null : p.colorMap.keys.first};

  String? _firstSize(Product p) {
    for (final z in p.sizeList) {
      if ((p.stock[z] ?? 1) > 0) return z;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final sum = widget.ps.fold<int>(0, (a, p) => a + p.price);
    final save = sum * widget.pct ~/ 100;
    final ready = widget.ps.every((p) => size[p.id] != null && color[p.id] != null);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        for (final p in widget.ps)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 56,
                  height: 56,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(12)),
                  alignment: Alignment.center,
                  child: productPic(p, 28),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold))),
                Text(money(p.price), style: const TextStyle(fontWeight: FontWeight.bold, color: kGold)),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                for (final z in p.sizeList)
                  ChoiceChip(
                    label: Text((p.stock[z] ?? 1) <= 0 ? '$z (শেষ)' : z),
                    selected: size[p.id] == z,
                    showCheckmark: false,
                    onSelected: (p.stock[z] ?? 1) <= 0 ? null : (_) => setState(() => size[p.id] = z),
                  ),
              ]),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final c in p.colorMap.keys) ChoiceChip(label: Text(c), selected: color[p.id] == c, onSelected: (_) => setState(() => color[p.id] = c)),
              ]),
            ]),
          ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(14)),
          child: Text('মোট ${money(sum)} → সেট অফারে ${money(sum - save)} (সাশ্রয় ${money(save)})',
              textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF8A6A12))),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: !ready
              ? null
              : () {
                  for (final p in widget.ps) {
                    cart.add(p, size[p.id]!, color[p.id]!);
                  }
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('সেটটি কার্টে যোগ হয়েছে ✓ ছাড় কার্টে দেখাবে')));
                  Navigator.pop(context);
                  tab.value = 1;
                },
          child: Text(ready ? 'সেটটি কার্টে যোগ করুন' : 'কিছু পণ্য স্টকে নেই'),
        ),
      ]),
    );
  }
}


// ---------- স্টাইল গ্যালারি ----------
class GallerySection extends StatefulWidget {
  const GallerySection({super.key});
  @override
  State<GallerySection> createState() => _GallerySectionState();
}

class _GallerySectionState extends State<GallerySection> {
  List<Map<String, dynamic>> items = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      items = await Api.gallery();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  void view(Map<String, dynamic> g) {
    final prod = store.items.where((x) => x.id == '${g['productId']}');
    showDialog(
      context: context,
      builder: (c) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: AspectRatio(aspectRatio: 1, child: picSrc('${g['image'] ?? ''}', '📸', 40, BoxFit.cover))),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${g['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
              if ('${g['caption'] ?? ''}'.isNotEmpty) Text('${g['caption']}', style: const TextStyle(color: kMuted, height: 1.4)),
              if (prod.isNotEmpty)
                TextButton(
                  onPressed: () {
                    Navigator.pop(c);
                    Navigator.push(context, MaterialPageRoute(builder: (_) => ProductPage(prod.first)));
                  },
                  child: Text('👕 ${prod.first.name} দেখুন'),
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 0, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('📸 কাস্টমার স্টাইল গ্যালারি', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
          TextButton(
            onPressed: () async {
              if (!auth.loggedIn) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ছবি দিতে আগে লগইন করুন (প্রোফাইল থেকে)')));
                return;
              }
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const GalleryPostPage()));
            },
            child: const Text('+ আপনার ছবি'),
          ),
        ]),
        if (items.isEmpty)
          const Padding(padding: EdgeInsets.only(bottom: 6, right: 16), child: Text('প্রথম ছবিটি আপনিই দিন! অনুমোদনের পর এখানে দেখাবে।', style: TextStyle(color: kMuted, fontSize: 13)))
        else
          SizedBox(
            height: 130,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final g in items)
                GestureDetector(
                  onTap: () => view(g),
                  child: Container(
                    width: 110,
                    margin: const EdgeInsets.only(right: 8),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                    child: picSrc('${g['image'] ?? ''}', '📸', 30, BoxFit.cover),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }
}

class GalleryPostPage extends StatefulWidget {
  const GalleryPostPage({super.key});
  @override
  State<GalleryPostPage> createState() => _GalleryPostPageState();
}

class _GalleryPostPageState extends State<GalleryPostPage> {
  String image = '';
  String? pid;
  final capC = TextEditingController();
  bool busy = false;
  String err = '';

  Future<void> pick() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 900, maxHeight: 900, imageQuality: 65);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      final data = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      if (data.length > 380000) {
        setState(() => err = 'ছবিটা অনেক বড়, ছোট ছবি দিন');
        return;
      }
      setState(() {
        image = data;
        err = '';
      });
    } catch (_) {
      setState(() => err = 'ছবি নেওয়া যায়নি, আবার চেষ্টা করুন');
    }
  }

  Future<void> send() async {
    if (image.isEmpty) {
      setState(() => err = 'আগে একটা ছবি বাছুন');
      return;
    }
    setState(() {
      busy = true;
      err = '';
    });
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      final prod = store.items.where((x) => x.id == pid);
      await Api.addGallery({
        'uid': auth.uid,
        'name': auth.name.isEmpty ? 'ক্রেতা' : auth.name,
        'productId': pid ?? '',
        'productName': prod.isEmpty ? '' : prod.first.name,
        'caption': capC.text.trim(),
        'image': image,
        'approved': false,
        'createdAt': DateTime.now(),
      }, t);
      Api.tg('📸 নতুন গ্যালারি ছবি অনুমোদনের অপেক্ষায়!\n👤 ${auth.name}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ছবি পাঠানো হয়েছে ✓ অনুমোদনের পর দেখাবে')));
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          err = 'পাঠানো যায়নি, আবার চেষ্টা করুন';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('আপনার স্টাইল ছবি দিন')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('আমাদের পোশাক পরা আপনার ছবি দিন। আমরা দেখে অনুমোদন দিলে সবার জন্য গ্যালারিতে দেখাবে।', style: TextStyle(color: kMuted, height: 1.5)),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: pick,
          child: Container(
            height: 240,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: kGold.withOpacity(0.4))),
            alignment: Alignment.center,
            child: image.isEmpty ? const Text('📷 ছবি বাছতে চাপুন', style: TextStyle(color: kMuted)) : picSrc(image, '📸', 40, BoxFit.cover),
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: pid,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('কোন পণ্য? (ঐচ্ছিক)'), border: const OutlineInputBorder()),
          items: [for (final p in store.items) DropdownMenuItem(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => pid = v),
        ),
        const SizedBox(height: 10),
        TextField(controller: capC, maxLength: 150, decoration: InputDecoration(labelText: tr('ছোট একটা লেখা (ঐচ্ছিক)'), border: const OutlineInputBorder())),
        if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(err, style: const TextStyle(color: Color(0xFFB3261E)))),
        FilledButton(
          onPressed: busy ? null : send,
          child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('ছবি পাঠান'),
        ),
      ]),
    );
  }
}


/// ছবিগুলো আঙুল দিয়ে ডানে-বামে টেনে ঘুরিয়ে দেখার ৩৬০° ভিউ
class View360Page extends StatefulWidget {
  final Product p;
  final List<String> imgs;
  const View360Page(this.p, this.imgs, {super.key});
  @override
  State<View360Page> createState() => _View360PageState();
}

class _View360PageState extends State<View360Page> {
  double pos = 0;

  @override
  Widget build(BuildContext context) {
    final n = widget.imgs.length;
    final idx = ((pos.floor() % n) + n) % n;
    return Scaffold(
      appBar: AppBar(title: Text(widget.p.name)),
      body: GestureDetector(
        onHorizontalDragUpdate: (d) => setState(() => pos -= d.delta.dx / 25),
        child: Container(
          color: Colors.white,
          child: Column(children: [
            Expanded(child: picSrc(widget.imgs[idx], widget.p.emoji, 110, BoxFit.contain)),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('👆 আঙুল দিয়ে ডানে-বামে টেনে ঘোরান', style: TextStyle(color: kMuted)),
            ),
          ]),
        ),
      ),
    );
  }
}


// ---------- আউটফিট বিল্ডার ----------
class OutfitEntry extends StatelessWidget {
  const OutfitEntry({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          if (store.outfit['on'] == false) return const SizedBox.shrink();
          int g(String k, int d) => ((store.outfit[k] ?? d) as num).toInt();
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OutfitPage())),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF1B1409), Color(0xFF3A2C14)]), borderRadius: BorderRadius.circular(16)),
                child: Row(children: [
                  const Text('🧩', style: TextStyle(fontSize: 30)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('নিজের আউটফিট বানান', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                      Text('২টিতে ${bn(g('p2', 5))}% · ৩টিতে ${bn(g('p3', 10))}% · ৪টিতে ${bn(g('p4', 15))}% ছাড়', style: const TextStyle(color: Color(0xFFE9D7B0), fontSize: 12.5)),
                    ]),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.white),
                ]),
              ),
            ),
          );
        },
      );
}

class OutfitPage extends StatefulWidget {
  const OutfitPage({super.key});
  @override
  State<OutfitPage> createState() => _OutfitPageState();
}

class _OutfitPageState extends State<OutfitPage> {
  final Set<String> sel = {};
  final Map<String, String?> size = {}, color = {};

  String? _firstSize(Product p) {
    for (final z in p.sizeList) {
      if ((p.stock[z] ?? 1) > 0) return z;
    }
    return null;
  }

  int pctFor(int n) {
    int g(String k, int d) => ((store.outfit[k] ?? d) as num).toInt();
    return n >= 4 ? g('p4', 15) : n == 3 ? g('p3', 10) : n == 2 ? g('p2', 5) : 0;
  }

  @override
  Widget build(BuildContext context) {
    final items = store.items;
    final chosen = items.where((p) => sel.contains(p.id)).toList();
    final sum = chosen.fold<int>(0, (a, p) => a + p.price);
    final pct = pctFor(chosen.length);
    final save = sum * pct ~/ 100;
    final ready = chosen.length >= 2 && chosen.every((p) => size[p.id] != null && color[p.id] != null);
    return Scaffold(
      appBar: AppBar(title: const Text('নিজের আউটফিট বানান')),
      body: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.all(12), children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('পছন্দের পণ্যগুলো বেছে নিন, যত বেশি বাছবেন তত বেশি ছাড়।', style: TextStyle(color: kMuted, height: 1.5)),
            ),
            for (final p in items)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: sel.contains(p.id) ? kGold : Colors.transparent, width: 1.5),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  InkWell(
                    onTap: () => setState(() {
                      if (sel.contains(p.id)) {
                        sel.remove(p.id);
                      } else if (sel.length < 6) {
                        sel.add(p.id);
                        size[p.id] ??= _firstSize(p);
                        color[p.id] ??= p.colorMap.keys.isEmpty ? null : p.colorMap.keys.first;
                      }
                    }),
                    child: Row(children: [
                      Container(
                        width: 54,
                        height: 54,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(10)),
                        alignment: Alignment.center,
                        child: productPic(p, 26),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold))),
                      Text(money(p.price), style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
                      Checkbox(value: sel.contains(p.id), onChanged: null),
                    ]),
                  ),
                  if (sel.contains(p.id)) ...[
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, children: [
                      for (final z in p.sizeList)
                        ChoiceChip(
                          label: Text((p.stock[z] ?? 1) <= 0 ? '$z (শেষ)' : z),
                          selected: size[p.id] == z,
                          showCheckmark: false,
                          onSelected: (p.stock[z] ?? 1) <= 0 ? null : (_) => setState(() => size[p.id] = z),
                        ),
                    ]),
                    Wrap(spacing: 6, children: [
                      for (final c in p.colorMap.keys) ChoiceChip(label: Text(c), selected: color[p.id] == c, onSelected: (_) => setState(() => color[p.id] = c)),
                    ]),
                  ],
                ]),
              ),
          ]),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 8)]),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                chosen.length < 2 ? 'কমপক্ষে ২টি পণ্য বাছুন' : '${bn(chosen.length)}টি পণ্য · ${money(sum)} → ${money(sum - save)} (${bn(pct)}% ছাড়, সাশ্রয় ${money(save)})',
                style: const TextStyle(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: !ready
                    ? null
                    : () {
                        for (final p in chosen) {
                          cart.add(p, size[p.id]!, color[p.id]!, true);
                        }
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('আউটফিট কার্টে যোগ হয়েছে ✓ ছাড় কার্টে দেখাবে')));
                        Navigator.pop(context);
                        tab.value = 1;
                      },
                child: const Text('আউটফিট কার্টে যোগ করুন'),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}


// ---------- কর্পোরেট / বাল্ক অর্ডার ----------
class CorporatePage extends StatefulWidget {
  const CorporatePage({super.key});
  @override
  State<CorporatePage> createState() => _CorporatePageState();
}

class _CorporatePageState extends State<CorporatePage> {
  final form = GlobalKey<FormState>();
  final orgC = TextEditingController(), personC = TextEditingController(), phoneC = TextEditingController();
  final qtyC = TextEditingController(), noteC = TextEditingController();
  String kind = 'কোম্পানি/অফিস';
  String? pid;
  bool busy = false, loading = true;
  String err = '';
  List<Map<String, dynamic>> mine = [];

  @override
  void initState() {
    super.initState();
    personC.text = auth.name;
    phoneC.text = auth.phone;
    load();
  }

  Future<void> load() async {
    try {
      final t = await auth.token();
      if (t != null) mine = await Api.myCorporate(auth.uid, t);
    } catch (_) {}
    if (mounted) setState(() => loading = false);
  }

  Future<void> send() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      err = '';
    });
    try {
      final t = await auth.token();
      if (t == null) throw Exception('login');
      final prod = store.items.where((x) => x.id == pid);
      await Api.addCorporate({
        'uid': auth.uid,
        'kind': kind,
        'org': orgC.text.trim(),
        'person': personC.text.trim(),
        'phone': phoneC.text.trim(),
        'productId': pid ?? '',
        'productName': prod.isEmpty ? '' : prod.first.name,
        'qty': int.parse(qtyC.text.trim()),
        'note': noteC.text.trim(),
        'status': 'নতুন',
        'quote': '',
        'createdAt': DateTime.now(),
      }, t);
      Api.tg('🏢 নতুন কর্পোরেট/বাল্ক অর্ডারের অনুরোধ!\n${orgC.text.trim()} · ${qtyC.text.trim()} পিস\n📞 ${phoneC.text.trim()}');
      orgC.clear();
      qtyC.clear();
      noteC.clear();
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('অনুরোধ পাঠানো হয়েছে ✓ আমরা দাম জানিয়ে যোগাযোগ করব')));
      }
      load();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          err = 'পাঠানো যায়নি, আবার চেষ্টা করুন';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!auth.loggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('কর্পোরেট / বাল্ক অর্ডার')),
        body: const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('অনুরোধ পাঠাতে আগে প্রোফাইল থেকে লগইন করুন।', textAlign: TextAlign.center))),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('কর্পোরেট / বাল্ক অর্ডার')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(14)),
          child: const Text('অফিস, স্কুল, ক্লাব বা দোকানের জন্য বেশি পরিমাণে পোশাক দরকার? তথ্য দিন, আমরা বিশেষ দাম জানিয়ে যোগাযোগ করব।', style: TextStyle(height: 1.5)),
        ),
        const SizedBox(height: 14),
        Form(
          key: form,
          child: Column(children: [
            DropdownButtonFormField<String>(
              value: kind,
              decoration: InputDecoration(labelText: tr('কে অর্ডার করছেন?'), border: const OutlineInputBorder()),
              items: [for (final k in ['কোম্পানি/অফিস', 'স্কুল/কলেজ', 'ক্লাব/সংগঠন', 'দোকান/রিসেলার', 'অন্যান্য']) DropdownMenuItem(value: k, child: Text(k))],
              onChanged: (v) => setState(() => kind = v ?? kind),
            ),
            const SizedBox(height: 10),
            TextFormField(controller: orgC, decoration: _deco('প্রতিষ্ঠানের নাম'), validator: (v) => (v ?? '').trim().length >= 2 ? null : tr('নাম দিন')),
            const SizedBox(height: 10),
            TextFormField(controller: personC, decoration: _deco('যোগাযোগকারীর নাম'), validator: (v) => (v ?? '').trim().length >= 2 ? null : tr('নাম দিন')),
            const SizedBox(height: 10),
            TextFormField(
              controller: phoneC,
              keyboardType: TextInputType.phone,
              decoration: _deco('মোবাইল নম্বর (01XXXXXXXXX)'),
              validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : tr('সঠিক মোবাইল নম্বর দিন'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: pid,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('কোন পণ্য? (ঐচ্ছিক)'), border: const OutlineInputBorder()),
              items: [for (final p in store.items) DropdownMenuItem(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => pid = v),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: qtyC,
              keyboardType: TextInputType.number,
              decoration: _deco('মোট কত পিস লাগবে'),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return n != null && n >= 5 && n <= 100000 ? null : tr('কমপক্ষে ৫ পিস দিন');
              },
            ),
            const SizedBox(height: 10),
            TextFormField(controller: noteC, maxLines: 3, maxLength: 400, decoration: _deco('বিস্তারিত (সাইজ, রং, লোগো, কবে লাগবে...)')),
            if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(err, style: const TextStyle(color: Color(0xFFB3261E)))),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy ? null : send,
                child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('অনুরোধ পাঠান'),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 20),
        if (loading)
          const Center(child: CircularProgressIndicator())
        else if (mine.isNotEmpty) ...[
          const Text('আমার অনুরোধ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          for (final m in mine)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${m['org']} · ${bn(m['qty'] ?? 0)} পিস', style: const TextStyle(fontWeight: FontWeight.bold)),
                if ('${m['productName'] ?? ''}'.isNotEmpty) Text('${m['productName']}', style: const TextStyle(color: kMuted)),
                const SizedBox(height: 4),
                Text('অবস্থা: ${m['status']}', style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
                if ('${m['quote'] ?? ''}'.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(10)),
                    child: Text('💬 আমাদের উত্তর: ${m['quote']}', style: const TextStyle(height: 1.5)),
                  ),
              ]),
            ),
        ],
      ]),
    );
  }
}


// ---------- সার্ভিস হোম (ওয়ালেট, রিচার্জ ও অন্যান্য ফিচার) ----------
class ServicesPage extends StatefulWidget {
  const ServicesPage({super.key});
  @override
  State<ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends State<ServicesPage> {
  int? bal, coin;
  bool busy = false, more = false;
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> peek() async {
    if (busy) return;
    if (bal != null) {
      timer?.cancel();
      setState(() {
        bal = null;
        coin = null;
      });
      return;
    }
    if (!auth.loggedIn) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const AuthPage()));
      return;
    }
    setState(() => busy = true);
    int? v, c;
    try {
      final t = await auth.token();
      if (t != null) {
        final w = await Api.walletInfo(auth.uid, t);
        v = w[0];
        c = w[1];
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      busy = false;
      bal = v;
      coin = c;
    });
    if (v == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('তথ্য আনা যায়নি, ইন্টারনেট দেখে আবার চেষ্টা করুন')));
      return;
    }
    timer?.cancel();
    timer = Timer(const Duration(seconds: 8), () {
      if (mounted) {
        setState(() {
          bal = null;
          coin = null;
        });
      }
    });
  }

  void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    final items = <List<Object>>[
      ['সেন্ড মানি', Icons.send_rounded, const Color(0xFFD81B60), () => open(const WalletPage())],
      ['মোবাইল রিচার্জ', Icons.phone_android, const Color(0xFF2E7D32), () => open(const RechargePage())],
      ['অ্যাড মানি', Icons.add_card, const Color(0xFF1565C0), () => open(const WalletPage())],
      ['ক্যাশ আউট', Icons.payments_outlined, const Color(0xFF00897B), () => open(const WalletPage())],
      ['শপিং', Icons.shopping_bag_outlined, const Color(0xFFEF6C00), () => tab.value = 0],
      ['আমার অর্ডার', Icons.inventory_2_outlined, const Color(0xFF6D4C41), () => open(const MyOrdersPage())],
      ['কয়েন ও পয়েন্ট', Icons.stars_rounded, const Color(0xFFF9A825), () => open(const LoyaltyPage())],
      ['রিসেলার', Icons.storefront_outlined, const Color(0xFF7B1FA2), () => tab.value = 2],
      ['আউটফিট বানান', Icons.checkroom, const Color(0xFFAD1457), () => open(const OutfitPage())],
      ['কর্পোরেট অর্ডার', Icons.business_center_outlined, const Color(0xFF455A64), () => open(const CorporatePage())],
      ['পছন্দের তালিকা', Icons.favorite_border, const Color(0xFFE53935), () => open(const WishlistPage())],
      ['ঠিকানা', Icons.place_outlined, const Color(0xFF0277BD), () => open(const AddressPage())],
      ['নোটিফিকেশন', Icons.notifications_none, const Color(0xFFF57C00), () => open(const NotificationsPage())],
      ['অ্যাপ শেয়ার', Icons.qr_code_2, const Color(0xFF37474F), () => open(const ShareAppPage())],
      ['সাপোর্ট', Icons.support_agent, const Color(0xFF00838F), () => open(const SupportPage())],
      ['প্রোফাইল', Icons.person_outline, const Color(0xFF5D4037), () => tab.value = 4],
    ];
    final shown = more ? items : items.take(8).toList();
    return ListView(padding: EdgeInsets.zero, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 40),
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1B1409), Color(0xFF5A4318)])),
        child: Row(children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: kGold,
            child: Text(auth.loggedIn && auth.name.isNotEmpty ? auth.name.characters.first.toUpperCase() : 'SB', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 22)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(auth.loggedIn ? auth.name : 'অতিথি ব্যবহারকারী', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: peek,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Text('৳ ', style: TextStyle(color: kGold, fontWeight: FontWeight.bold, fontSize: 16)),
                    if (busy)
                      const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    else
                      Flexible(
                        child: Text(bal == null ? 'ব্যালেন্স দেখুন' : '${money(bal!)}  ·  🪙 ${bn(coin ?? 0)}',
                            overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
      Transform.translate(
        offset: const Offset(0, -24),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
          decoration: const BoxDecoration(color: Color(0xFFF7F2EA), borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
          child: Column(children: [
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 0.82,
              children: [
                for (final it in shown)
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: it[3] as VoidCallback,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(color: (it[2] as Color).withOpacity(0.12), shape: BoxShape.circle),
                        child: Icon(it[1] as IconData, color: it[2] as Color, size: 28),
                      ),
                      const SizedBox(height: 6),
                      Text(it[0] as String, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.2)),
                    ]),
                  ),
              ],
            ),
            TextButton.icon(
              onPressed: () => setState(() => more = !more),
              icon: Icon(more ? Icons.expand_less : Icons.expand_more),
              label: Text(more ? 'কম দেখুন' : 'আরো দেখুন'),
            ),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: BannerCarousel()),
            const SizedBox(height: 14),
            Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(left: 10), child: const Text('কুইক ফিচারসমূহ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)))),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(children: [
                for (final q in <List<Object>>[
                  ['🧩 আউটফিট বানান', const OutfitPage()],
                  ['🏢 কর্পোরেট অর্ডার', const CorporatePage()],
                ])
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => open(q[1] as Widget),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                        child: Text(q[0] as String, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 20),
          ]),
        ),
      ),
    ]);
  }
}
