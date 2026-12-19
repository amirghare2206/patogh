import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminEntitiesPage extends StatefulWidget {
  const AdminEntitiesPage({super.key});

  @override
  State<AdminEntitiesPage> createState() => _AdminEntitiesPageState();
}

class _AdminEntitiesPageState extends State<AdminEntitiesPage> {
  late Future<List<Map<String, dynamic>>> _entities;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _entities = PlatformServices.fetchAdminProfessionalEntitiesV14();
  }

  void _search(String value) {
    setState(() {
      _query = value;
      _entities = PlatformServices.fetchAdminProfessionalEntitiesV14(search: value);
    });
  }

  String _roleLabel(String role) => switch (role) {
        'venue' => 'میزبان',
        'coordinator' => 'هماهنگ‌کننده / لیدر',
        'organizer' => 'برگزارکننده',
        _ => role,
      };

  String _statusLabel(String status) => switch (status) {
        'active' => 'فعال',
        'pending' => 'در انتظار تأیید',
        'suspended' => 'تعلیق‌شده',
        'rejected' => 'ردشده',
        _ => status,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('نقش‌های حرفه‌ای'),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
            child: TextField(
              onChanged: _search,
              decoration: const InputDecoration(
                hintText: 'جست‌وجوی نام کسب‌وکار یا فرد',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _entities,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return _message('فهرست نقش‌های حرفه‌ای در دسترس نیست', 'اتصال سرور یا مجوز ادمین را بررسی کن.');
                }
                final entities = snapshot.data ?? const <Map<String, dynamic>>[];
                if (entities.isEmpty) {
                  return _message('موردی پیدا نشد', _query.isEmpty ? 'هنوز پروفایل حرفه‌ای ثبت نشده است.' : 'عبارت جست‌وجو را تغییر بده.');
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(18),
                  itemCount: entities.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = entities[index];
                    final role = '${item['role'] ?? ''}';
                    final category = '${item['category'] ?? ''}';
                    final experience = item['experience_years'];
                    final capacity = item['capacity'];
                    return Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: PatoghTheme.surface,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            role == 'venue' ? Icons.storefront_rounded : role == 'coordinator' ? Icons.badge_rounded : Icons.campaign_rounded,
                            color: PatoghTheme.orange,
                            size: 30,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${item['display_name'] ?? 'بدون نام'}', style: const TextStyle(fontWeight: FontWeight.w900)),
                                const SizedBox(height: 3),
                                Text('${_roleLabel(role)} • ${item['city'] ?? ''}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                                if (category.isNotEmpty)
                                  Text(category, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                                if (experience is num)
                                  Text('${experience.toInt()} سال تجربه', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                                if (capacity is num && capacity > 0)
                                  Text('ظرفیت اعلام‌شده: ${capacity.toInt()}', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                              ],
                            ),
                          ),
                          Text(_statusLabel('${item['status'] ?? ''}'), style: const TextStyle(color: PatoghTheme.orange, fontSize: 10, fontWeight: FontWeight.w800)),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _message(String title, String body) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.business_center_outlined, size: 38, color: PatoghTheme.orange),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text(body, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
        ],
      ),
    ),
  );
}
