import 'package:flutter/material.dart';

void main() => runApp(const SbApp());

const kInk = Color(0xFF1D1B1A);
const kGold = Color(0xFF9A6B1A);
const kLogoGold = Color(0xFFE2B45A);
const kBg = Color(0xFFF4F1EE);
const kMuted = Color(0xFF7A7470);

// ---------- নমুনা ডেটা (পরে Firebase থেকে আসবে) ----------
class Product {
  final int id;
  final String name, cat, emoji, desc;
  final int price;
  final Color bg;
  const Product(this.id, this.name, this.cat, this.price, this.emoji, this.bg, this.desc);
}

const products = <Product>[
  Product(1, 'কটন পাঞ্জাবি', 'পুরুষ', 1850, '👘', Color(0xFFFDE8D7), 'আরামদায়ক খাঁটি সুতি কাপড়ের পাঞ্জাবি। ঈদ ও উৎসবের জন্য আদর্শ।'),
  Product(2, 'ডেনিম জ্যাকেট', 'পুরুষ', 2900, '🧥', Color(0xFFDBE7F5), 'টেকসই ডেনিমের স্টাইলিশ জ্যাকেট, শীতের সকালের জন্য পারফেক্ট।'),
  Product(3, 'জামদানি শাড়ি', 'নারী', 6500, '🥻', Color(0xFFFBDCE8), 'হাতে বোনা ঐতিহ্যবাহী জামদানি, নকশা করা পাড়সহ।'),
  Product(4, 'কুর্তি সেট', 'নারী', 2200, '👗', Color(0xFFE6DEFA), 'হালকা কাপড়ের তিন পিসের কুর্তি সেট, প্রতিদিনের পরার জন্য।'),
  Product(5, 'কিডস টি-শার্ট', 'শিশু', 650, '👕', Color(0xFFD9F2E3), 'নরম কটন, ত্বকের জন্য নিরাপদ। রঙিন প্রিন্টে শিশুদের প্রিয়।'),
  Product(6, 'স্কুল ড্রেস সেট', 'শিশু', 1400, '🎽', Color(0xFFFFF1C4), 'শার্ট ও প্যান্ট সেট, মজবুত সেলাই ও ফেইড-প্রুফ রং।'),
  Product(7, 'পোলো শার্ট', 'পুরুষ', 990, '👔', Color(0xFFE0EAEA), 'প্রিমিয়াম পিকে কটনের ক্লাসিক পোলো শার্ট।'),
  Product(8, 'উইন্টার হুডি', 'নারী', 1750, '🧣', Color(0xFFF4D9D0), 'ভেতরে ফ্লিস, শীতে গরম ও আরামদায়ক।'),
];

const categories = ['সব', 'পুরুষ', 'নারী', 'শিশু'];
const sizes = ['S', 'M', 'L', 'XL'];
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

  int get count => items.fold(0, (a, i) => a + i.qty);
  int get subtotal => items.fold(0, (a, i) => a + i.qty * i.product.price);
  int get delivery => subtotal >= 3000 || items.isEmpty ? 0 : 80;
  int get total => subtotal + delivery;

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

  void change(CartItem item, int d) {
    item.qty += d;
    if (item.qty < 1) items.remove(item);
    notifyListeners();
  }

  void clear() {
    items.clear();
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
  Widget build(BuildContext context) {
    final list = products.where((p) => (cat == 'সব' || p.cat == cat) && p.name.contains(q)).toList();
    return CustomScrollView(slivers: [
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
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('শীতের সেল! ২০% ছাড়', style: TextStyle(color: kLogoGold, fontSize: 22, fontWeight: FontWeight.bold)),
            SizedBox(height: 4),
            Text('প্রথম অর্ডারে কোড: WINTER20', style: TextStyle(color: Colors.white)),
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
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: Text('কোনো পণ্য পাওয়া যায়নি 😕', style: TextStyle(color: kMuted))),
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
            child: Container(
              decoration: BoxDecoration(color: p.bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(16))),
              alignment: Alignment.center,
              child: Text(p.emoji, style: const TextStyle(fontSize: 56)),
            ),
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

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    return Scaffold(
      appBar: AppBar(),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          height: 260,
          decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(22)),
          alignment: Alignment.center,
          child: Text(p.emoji, style: const TextStyle(fontSize: 110)),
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
          for (final s in sizes)
            ChoiceChip(
              label: Text(s),
              selected: size == s,
              showCheckmark: false,
              onSelected: (_) => setState(() => size = s),
            ),
        ]),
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
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(const SnackBar(content: Text('সাইজ ও রং বেছে নিন')));
              return;
            }
            cart.add(p, size!, color!);
            Navigator.pop(context);
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(const SnackBar(content: Text('কার্টে যোগ হয়েছে ✓')));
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
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        line('সাবটোটাল', money(cart.subtotal)),
        line('ডেলিভারি চার্জ', cart.delivery == 0 ? 'ফ্রি' : money(cart.delivery)),
        const Divider(),
        line('মোট', money(cart.total), bold: true),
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
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: i.product.bg, borderRadius: BorderRadius.circular(12)),
                  child: Text(i.product.emoji, style: const TextStyle(fontSize: 32)),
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
  String pay = 'bKash';

  InputDecoration deco(String hint) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ডেলিভারির তথ্য')),
      body: Form(
        key: form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(decoration: deco('আপনার নাম'), validator: (v) => (v ?? '').trim().isEmpty ? 'নাম দিন' : null),
          const SizedBox(height: 10),
          TextFormField(
            decoration: deco('মোবাইল নম্বর (01XXXXXXXXX)'),
            keyboardType: TextInputType.phone,
            validator: (v) => RegExp(r'^01\d{9}$').hasMatch((v ?? '').trim()) ? null : 'সঠিক মোবাইল নম্বর দিন',
          ),
          const SizedBox(height: 10),
          TextFormField(decoration: deco('পূর্ণ ঠিকানা'), validator: (v) => (v ?? '').trim().isEmpty ? 'ঠিকানা দিন' : null),
          const SizedBox(height: 20),
          const Text('পেমেন্ট পদ্ধতি', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            for (final m in ['bKash', 'Nagad', 'ক্যাশ অন ডেলিভারি'])
              ChoiceChip(label: Text(m), selected: pay == m, onSelected: (_) => setState(() => pay = m)),
          ]),
          const SizedBox(height: 20),
          const OrderSummary(),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              cart.clear();
              tab.value = 0;
              Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const DonePage()), (r) => false);
            },
            child: const Text('অর্ডার নিশ্চিত করুন'),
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
            const Text('ধন্যবাদ! আপনার অর্ডারটি শীঘ্রই পাঠানো হবে।\n(এটি ডেমো, আসল অর্ডার হয়নি)',
                textAlign: TextAlign.center, style: TextStyle(color: kMuted, height: 1.6)),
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
    const items = ['📦 আমার অর্ডার', '❤️ পছন্দের তালিকা', '📍 ঠিকানা', '🔔 নোটিফিকেশন', '💬 সাহায্য ও সাপোর্ট'];
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('প্রোফাইল', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: const Row(children: [
          CircleAvatar(radius: 28, backgroundColor: Color(0xFFFBDCE8), child: Text('🙂', style: TextStyle(fontSize: 28))),
          SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('অতিথি ব্যবহারকারী', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('লগইন করুন বা নতুন অ্যাকাউন্ট খুলুন', style: TextStyle(color: kMuted, fontSize: 12)),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      for (final t in items)
        Card(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ListTile(
            title: Text(t),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(const SnackBar(content: Text('শীঘ্রই আসছে'))),
          ),
        ),
    ]);
  }
}
