import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/pages/venue_locations_page.dart';

class VenueMenuPage extends StatelessWidget {
  const VenueMenuPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (AppConfig.useSupabase) return const _RemoteVenueMenuPage();
    return Scaffold(
      appBar: AppBar(
        title: const Text('منوی میزبان'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              const Text(
                'آیتم‌های فعال در مرحله رزرو به کاربر نمایش داده می‌شوند و سفارش به همان رویداد و شرکت‌کننده متصل خواهد شد.',
                style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _add(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('افزودن آیتم منو'),
              ),
              const SizedBox(height: 16),
              ...appState.venueMenu.map(
                (item) => Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF20263B),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFF2A314A),
                        child: Icon(
                          Icons.restaurant_menu_rounded,
                          color: PatoghTheme.orange,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              '${item.category} • ${item.description}',
                              style: const TextStyle(
                                color: Color(0xFFADB6CA),
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${item.price}\nتومان',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: PatoghTheme.orange,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final title = TextEditingController();
    final category = TextEditingController(text: 'پذیرایی');
    final price = TextEditingController();
    final description = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('آیتم جدید'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'نام آیتم'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: category,
                decoration: const InputDecoration(labelText: 'دسته منو'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: price,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'قیمت'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: description,
                decoration: const InputDecoration(labelText: 'توضیح'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () async {
              final parsed = int.tryParse(price.text.trim());
              if (title.text.trim().isEmpty || parsed == null) return;
              await appState.addMenuItem(
                title: title.text.trim(),
                category: category.text.trim(),
                price: parsed,
                description: description.text.trim(),
              );
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    title.dispose();
    category.dispose();
    price.dispose();
    description.dispose();
  }
}


class _RemoteVenueMenuPage extends StatefulWidget {
  const _RemoteVenueMenuPage();

  @override
  State<_RemoteVenueMenuPage> createState() => _RemoteVenueMenuPageState();
}

class _RemoteVenueMenuPageState extends State<_RemoteVenueMenuPage> {
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _venues = [];
  String? _selectedVenueId;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() { _loading = true; _error = null; });
    try {
      final locations = await PlatformServices.fetchMyVenueLocationsV15();
      final venues = locations.where((v) => v['is_active'] == true && v['approved'] == true).toList();
      String? selected = _selectedVenueId;
      if (selected == null || !venues.any((v) => '${v['id']}' == selected)) {
        final primary = venues.where((v) => v['is_primary'] == true).toList();
        selected = primary.isNotEmpty ? '${primary.first['id']}' : (venues.length == 1 ? '${venues.first['id']}' : null);
      }
      List<Map<String, dynamic>> items = [];
      List<Map<String, dynamic>> orders = [];
      if (selected != null) {
        final values = await Future.wait([
          PlatformServices.fetchMyVenueMenuV15(selected),
          PlatformServices.fetchMyVenueOrdersV15(selected),
        ]);
        items = values[0] as List<Map<String, dynamic>>;
        orders = values[1] as List<Map<String, dynamic>>;
      }
      if (!mounted) return;
      setState(() {
        _venues = venues;
        _selectedVenueId = selected;
        _items = items;
        _orders = orders;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _loading = false; });
    }
  }

  bool get _selectedVenueSupportsMenu {
    final rows = _venues.where((v) => '${v['id']}' == _selectedVenueId).toList();
    return rows.isNotEmpty && ((rows.first['capabilities'] as Map?)?['food_menu'] == true);
  }

  Future<void> _edit([Map<String, dynamic>? item]) async {
    final title = TextEditingController(text: '${item?['title'] ?? ''}');
    final description = TextEditingController(text: '${item?['description'] ?? ''}');
    final price = TextEditingController(text: '${item?['price'] ?? ''}');
    final stock = TextEditingController(text: '${item?['stock_limit'] ?? ''}');
    final prep = TextEditingController(text: '${item?['preparation_minutes'] ?? ''}');
    var active = item?['active'] != false;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
        title: Text(item == null ? 'آیتم جدید منو' : 'ویرایش آیتم منو'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان')),
          TextField(controller: description, maxLines: 2, decoration: const InputDecoration(labelText: 'توضیحات')),
          TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قیمت (تومان)')),
          TextField(controller: stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'موجودی (اختیاری)')),
          TextField(controller: prep, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'زمان آماده‌سازی به دقیقه')),
          SwitchListTile(value: active, onChanged: (v) => setLocal(() => active = v), title: const Text('فعال برای پیش‌سفارش')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ذخیره')),
        ],
      )),
    );
    if (result == true) {
      final parsedPrice = int.tryParse(price.text.trim());
      final parsedStock = stock.text.trim().isEmpty ? null : int.tryParse(stock.text.trim());
      final parsedPrep = prep.text.trim().isEmpty ? null : int.tryParse(prep.text.trim());
      try {
        if (title.text.trim().length < 2 || parsedPrice == null ||
            (stock.text.trim().isNotEmpty && parsedStock == null) ||
            (prep.text.trim().isNotEmpty && parsedPrep == null)) {
          throw StateError('عنوان، قیمت، موجودی و زمان آماده‌سازی را بررسی کن.');
        }
        final venueId = _selectedVenueId;
        if (venueId == null) throw StateError('ابتدا مکان دارای قابلیت منو را انتخاب کن.');
        await PlatformServices.saveMyVenueMenuItemV15(
          venueId: venueId,
          itemId: item?['id']?.toString(),
          title: title.text.trim(),
          description: description.text.trim(),
          price: parsedPrice,
          active: active,
          stockLimit: parsedStock,
          preparationMinutes: parsedPrep,
        );
        await _reload();
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
    title.dispose(); description.dispose(); price.dispose(); stock.dispose(); prep.dispose();
  }

  Future<void> _setOrderStatus(String id, String status) async {
    try {
      await PlatformServices.updateMyVenueOrderStatusV14(orderId: id, status: status);
      await _reload();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('منو و پیش‌سفارش میزبان')),
      floatingActionButton: _selectedVenueId == null || !_selectedVenueSupportsMenu ? null : FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('آیتم منو'),
      ),
      body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
              mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: _reload, child: const Text('تلاش دوباره')),
              ])))
          : RefreshIndicator(onRefresh: _reload, child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
              children: [
                const Text('مدیریت منو فقط برای مکان‌هایی فعال است که قابلیت «منو و پیش‌سفارش غذا» دارند؛ سایر میزبان‌ها این بخش را لازم ندارند.',
                  style: TextStyle(color: Colors.white70, height: 1.6)),
                const SizedBox(height: 12),
                if (_venues.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text('هنوز مکان فعالی ثبت نشده است.'),
                    OutlinedButton.icon(onPressed: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VenueLocationsPage()));
                      await _reload();
                    }, icon: const Icon(Icons.settings), label: const Text('مدیریت مکان‌ها')),
                  ],
                ))),
                if (_venues.isNotEmpty) DropdownButtonFormField<String>(
                  initialValue: _selectedVenueId,
                  decoration: const InputDecoration(labelText: 'مکان موردنظر'),
                  items: _venues.map((v) => DropdownMenuItem(value: '${v['id']}', child: Text('${v['name']} • ${v['city']}'))).toList(),
                  onChanged: (value) async { if (value != null) { setState(() => _selectedVenueId = value); await _reload(); } },
                ),
                if (_selectedVenueId != null && !_selectedVenueSupportsMenu)
                  const Padding(padding: EdgeInsets.only(top: 8), child: Text('این مکان قابلیت منو ندارد؛ مدیریت سفارش‌های ثبت‌شده همچنان در پایین در دسترس است. برای افزودن منو، قابلیت آن را در تنظیمات مکان فعال کن.',
                    style: TextStyle(color: const Color(0xFFEEDCA6), height: 1.5))),
                if (_selectedVenueSupportsMenu) ...[
                const SizedBox(height: 12),
                Text('آیتم‌های منو (${_items.length})', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                if (_items.isEmpty) const Text('هنوز آیتمی ثبت نشده است.'),
                ..._items.map((item) => Card(child: ListTile(
                  title: Text('${item['title'] ?? ''}'),
                  subtitle: Text('${item['price'] ?? 0} تومان • ${item['active'] == true ? 'فعال' : 'غیرفعال'}'),
                  trailing: IconButton(icon: const Icon(Icons.edit), onPressed: () => _edit(item)),
                ))),
                ],
                const Divider(height: 28),
                Text('پیش‌سفارش‌های رویدادها (${_orders.length})',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                if (_orders.isEmpty) const Text('پیش‌سفارشی ثبت نشده است.'),
                ..._orders.map((order) {
                  final status = '${order['status']}';
                  final items = (order['items'] as List? ?? const []).map((e) =>
                    '${(e as Map)['title']} × ${(e)['quantity']}').join('، ');
                  return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('${order['venue_name'] ?? 'مکان'} • رویداد: ${order['event_id']} • ${order['total_amount']} تومان',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(items),
                      Text('وضعیت: $status | پرداخت: ${order['payment_status']} • روش: ${order['payment_method']}'),
                      if (order['payment_status'] == 'unpaid' && status == 'pending')
                        TextButton(
                          onPressed: () => _setOrderStatus('${order['id']}', 'cancelled'),
                          child: const Text('لغو پیش‌سفارش'),
                        ),
                      if (order['payment_status'] == 'unpaid' && order['payment_method'] == 'cash_at_venue')
                        TextButton(
                          onPressed: () async {
                            try {
                              await PlatformServices.confirmMyVenueOrderCashPaymentV14('${order['id']}');
                              await _reload();
                            } catch (e) {
                              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
                            }
                          },
                          child: const Text('تأیید دریافت وجه نقد در محل'),
                        ),
                      if (order['payment_status'] == 'paid' && (status == 'pending' || status == 'preparing'))
                        Wrap(spacing: 8, children: [
                          if (status == 'pending') TextButton(onPressed: () => _setOrderStatus('${order['id']}', 'preparing'), child: const Text('شروع آماده‌سازی')),
                          if (status == 'preparing') TextButton(onPressed: () => _setOrderStatus('${order['id']}', 'ready'), child: const Text('آماده شد')),
                          if (status == 'ready') TextButton(onPressed: () => _setOrderStatus('${order['id']}', 'delivered'), child: const Text('تحویل شد')),
                        ]),
                    ],
                  )));
                }),
                const SizedBox(height: 10),
                const Text('روش پرداخت این نسخه: پرداخت نقدی در محل و تأیید دریافت وجه توسط میزبان. پرداخت آنلاین منو تا زمان اضافه‌شدن purpose اختصاصی به درگاه پرداخت غیرفعال است.',
                  style: TextStyle(color: const Color(0xFFEEDCA6), height: 1.6)),
              ],
            )),
    );
  }
}
