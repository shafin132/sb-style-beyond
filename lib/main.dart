import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'auth.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await auth.restore();
  await wish.restore();
  store.load();
  runApp(const SbApp());
  WidgetsBinding.instance.addPostFrameCallback((_) => checkUpdate());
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
  const Product(this.id, this.name, this.cat, this.price, this.emoji, this.bg, this.desc,
      [this.image = '', this.stock = const {}]);

  /// স্টক দেওয়া থাকলে শুধু সেই সাইজগুলো, না থাকলে সব সাইজ
  List<String> get sizeList => stock.isEmpty ? sizes : allSizes.where(stock.containsKey).toList();

  factory Product.fromMap(Map<String, dynamic> m) => Product(
        m['id'] as String,
        (m['name'] ?? '') as String,
        (m['cat'] ?? 'পুরুষ') as String,
        ((m['price'] ?? 0) as num).toInt(),
        (m['emoji'] ?? '👕') as String,
        parseColor(m['bg']),
        (m['desc'] ?? '') as String,
        (m['image'] ?? '') as String,
        stockOf(m['stock']),
      );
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
  bool loading = false;
  bool failed = false;
  int feeDhaka = 80, feeOutside = 80, freeAbove = 3000;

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
      final b = await Api.banner();
      if (b != null) {
        bannerTitle = (b['title'] ?? '') as String;
        bannerSub = (b['subtitle'] ?? '') as String;
      }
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
  int qty;
  CartItem(this.product, this.size, this.color, this.qty);
}

class Cart extends ChangeNotifier {
  final List<CartItem> items = [];
  String couponCode = '';
  int couponPercent = 0;

  int get count => items.fold(0, (a, i) => a + i.qty);
  int get subtotal => items.fold(0, (a, i) => a + i.qty * i.product.price);
  int get discount => subtotal * couponPercent ~/ 100;
  bool dhaka = true;
  int get delivery {
    if (items.isEmpty) return 0;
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

  void add(Product p, String size, String color) {
    for (final i in items) {
      if (i.product.id == p.id && i.size == size && i.color == color) {
        i.qty++;
        notifyListeners();
        return;
      }
    }
    items.add(CartItem(p, size, color, 1));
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
    return MaterialApp(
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
        const pages = [HomePage(), CartPage(), ProfilePage()];
        return Scaffold(
          body: SafeArea(child: pages[tab.value]),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab.value,
            onDestinationSelected: (i) => tab.value = i,
            destinations: [
              const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'হোম'),
              NavigationDestination(
                icon: Badge(label: Text(bn(cart.count)), isLabelVisible: cart.count > 0, child: const Icon(Icons.shopping_cart_outlined)),
                selectedIcon: const Icon(Icons.shopping_cart),
                label: 'কার্ট',
              ),
              const NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'প্রোফাইল'),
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

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (c, _) => RefreshIndicator(onRefresh: store.load, color: kGold, child: _content(c)),
      );

  Widget _content(BuildContext context) {
    final list = store.items.where((p) => (cat == 'সব' || p.cat == cat) && p.name.contains(q)).toList();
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
          child: TextField(
            onChanged: (v) => setState(() => q = v.trim()),
            decoration: InputDecoration(
              hintText: 'পোশাক খুঁজুন...',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(colors: [kInk, Color(0xFF4A3B24)]),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(store.bannerTitle, style: const TextStyle(color: kLogoGold, fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(store.bannerSub, style: const TextStyle(color: Colors.white)),
          ]),
        ),
      ),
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
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text(money(p.price), style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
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
      appBar: AppBar(actions: [HeartButton(p.id), const SizedBox(width: 8)]),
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
        const SizedBox(height: 16),
        Text(p.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(money(p.price), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: kGold)),
        const SizedBox(height: 8),
        Text(p.desc, style: const TextStyle(color: kMuted, height: 1.5)),
        const SizedBox(height: 16),
        const Text('সাইজ', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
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
          for (final e in colorOptions.entries)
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
          child: const Text('কার্টে যোগ করুন'),
        ),
      ]),
    );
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
        if (cart.discount > 0) line('কুপন ছাড় (${cart.couponCode})', '− ${money(cart.discount)}'),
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
              hintText: 'কুপন কোড',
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

  @override
  void initState() {
    super.initState();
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
  bool get online => pay == 'bKash' || pay == 'Nagad';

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
              }
          ],
          'subtotal': cart.subtotal,
          'discount': cart.discount,
          'delivery': cart.delivery,
          'total': cart.total,
          'coupon': cart.couponCode,
          'payment': pay,
          'status': 'নতুন',
          'createdAt': DateTime.now(),
        };
        if (online) {
          order['trxId'] = trxC.text.trim().toUpperCase();
          order['payPhone'] = payPhoneC.text.trim();
        }
        if (token != null) order['uid'] = auth.uid;
        await Api.placeOrder(order, token: token);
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
        hintText: hint,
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
          TextFormField(controller: nameC, decoration: deco('আপনার নাম'), validator: (v) => (v ?? '').trim().isEmpty ? 'নাম দিন' : null),
          const SizedBox(height: 10),
          TextFormField(
            controller: phoneC,
            decoration: deco('মোবাইল নম্বর (01XXXXXXXXX)'),
            keyboardType: TextInputType.phone,
            validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : 'সঠিক মোবাইল নম্বর দিন',
          ),
          const SizedBox(height: 10),
          TextFormField(controller: addrC, decoration: deco('পূর্ণ ঠিকানা'), validator: (v) => (v ?? '').trim().isEmpty ? 'ঠিকানা দিন' : null),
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
          const Text('পেমেন্ট পদ্ধতি', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final m in methods)
              ChoiceChip(label: Text(m), selected: pay == m, onSelected: (_) => setState(() => pay = m)),
          ]),
          if (online) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFBF5E9), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$pay নম্বর: ${numberOf(pay)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 6),
                Text('এই নম্বরে ${money(cart.total)} "সেন্ড মানি" করুন। তারপর নিচে ট্রানজেকশন আইডি (TrxID) ও যে নম্বর থেকে পাঠিয়েছেন তা লিখুন।',
                    style: const TextStyle(color: kMuted, height: 1.5)),
              ]),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: trxC,
              decoration: deco('TrxID (যেমন: 9K7A1B2C3D)'),
              textCapitalization: TextCapitalization.characters,
              validator: (v) => RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch((v ?? '').trim()) ? null : 'সঠিক TrxID দিন',
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: payPhoneC,
              decoration: deco('যে নম্বর থেকে টাকা পাঠিয়েছেন'),
              keyboardType: TextInputType.phone,
              validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : 'সঠিক মোবাইল নম্বর দিন',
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
                Text(auth.loggedIn ? auth.email : 'লগইন করলে নিজের অর্ডার দেখতে পারবেন',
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
          ['❤️ পছন্দের তালিকা', const WishlistPage()],
          ['📍 ঠিকানা', const AddressPage()],
          ['🔔 নোটিফিকেশন', const NotificationsPage()],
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
  final passC = TextEditingController();
  bool signup = false;
  bool busy = false;
  String error = '';

  InputDecoration deco(String hint) => InputDecoration(
        hintText: hint,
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
        await auth.register(nameC.text, phoneC.text, emailC.text, passC.text);
      } else {
        await auth.login(emailC.text, passC.text);
      }
      nav.pop();
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'কিছু একটা সমস্যা হয়েছে, আবার চেষ্টা করুন');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(signup ? 'নতুন অ্যাকাউন্ট' : 'লগইন')),
      body: Form(
        key: form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (signup) ...[
            TextFormField(controller: nameC, decoration: deco('আপনার নাম'), validator: (v) => (v ?? '').trim().isEmpty ? 'নাম দিন' : null),
            const SizedBox(height: 10),
            TextFormField(
              controller: phoneC,
              decoration: deco('মোবাইল নম্বর (01XXXXXXXXX)'),
              keyboardType: TextInputType.phone,
              validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : 'সঠিক মোবাইল নম্বর দিন',
            ),
            const SizedBox(height: 10),
          ],
          TextFormField(
            controller: emailC,
            decoration: deco('ইমেইল'),
            keyboardType: TextInputType.emailAddress,
            validator: (v) => (v ?? '').contains('@') ? null : 'সঠিক ইমেইল দিন',
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: passC,
            decoration: deco('পাসওয়ার্ড (কমপক্ষে ৬ অক্ষর)'),
            obscureText: true,
            validator: (v) => (v ?? '').length >= 6 ? null : 'কমপক্ষে ৬ অক্ষরের পাসওয়ার্ড দিন',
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

  Future<List<Map<String, dynamic>>> load() async {
    final t = await auth.token();
    if (t == null) throw Exception('no token');
    return Api.myOrders(auth.uid, t);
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
                  if (o['trxId'] != null)
                    Text(o['paid'] == true ? '✅ পেমেন্ট যাচাই হয়েছে' : '⏳ পেমেন্ট যাচাই চলছে',
                        style: const TextStyle(color: kMuted, fontSize: 13)),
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
        hintText: hint,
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
