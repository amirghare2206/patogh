import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({super.key});

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  late Future<List<Map<String, dynamic>>> _users;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _users = PlatformServices.fetchAdminUsersV14();
  }

  void _search(String value) {
    setState(() {
      _query = value;
      _users = PlatformServices.fetchAdminUsersV14(search: value);
    });
  }

  String _roleLabel(String role) => switch (role) {
        'participant' => 'شرکت‌کننده',
        'venue' => 'میزبان',
        'coordinator' => 'هماهنگ‌کننده / لیدر',
        'organizer' => 'برگزارکننده',
        'admin' => 'مدیر سامانه',
        _ => role,
      };

  String _roleStatusLabel(String status) => switch (status) {
        'active' => 'فعال',
        'pending' => 'در انتظار تأیید',
        'needs_changes' => 'نیازمند اصلاح',
        'rejected' => 'ردشده',
        'suspended' => 'تعلیق‌شده',
        _ => status,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مدیریت کاربران'),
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
                hintText: 'جست‌وجوی نام یا شماره موبایل',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _users,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return _message('فهرست کاربران در دسترس نیست', 'اتصال سرور یا مجوز ادمین را بررسی کن.');
                }
                final users = snapshot.data ?? const <Map<String, dynamic>>[];
                if (users.isEmpty) {
                  return _message('کاربری پیدا نشد', _query.isEmpty ? 'هنوز کاربری در پایگاه داده ثبت نشده است.' : 'عبارت جست‌وجو را تغییر بده.');
                }
                return ListView.separated(
                  padding: const EdgeInsets.all(18),
                  itemCount: users.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final user = users[index];
                    final roles = (user['roles'] as List? ?? const [])
                        .whereType<Map>()
                        .map((role) {
                          final roleName = _roleLabel('${role['role']}');
                          final statusName =
                              _roleStatusLabel('${role['status']}');
                          return '$roleName ($statusName)';
                        })
                        .toList();
                    final created = DateTime.tryParse('${user['created_at'] ?? ''}');
                    final createdLabel = created == null
                        ? 'تاریخ ثبت نامشخص'
                        : '${created.year}/${created.month.toString().padLeft(2, '0')}/${created.day.toString().padLeft(2, '0')}';
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: PatoghTheme.surface,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          const CircleAvatar(child: Icon(Icons.person_rounded)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${user['name'] ?? 'کاربر پاتوق'}', style: const TextStyle(fontWeight: FontWeight.w900)),
                                const SizedBox(height: 3),
                                Text('${user['phone'] ?? 'شماره ثبت نشده'} • ${user['city'] ?? ''}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
                                const SizedBox(height: 3),
                                Text(roles.isEmpty ? 'بدون نقش فعال ثبت‌شده' : roles.join('، '), style: const TextStyle(color: PatoghTheme.orange, fontSize: 11)),
                                Text(createdLabel, style: const TextStyle(color: Colors.white54, fontSize: 10)),
                              ],
                            ),
                          ),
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
          const Icon(Icons.people_outline_rounded, size: 38, color: PatoghTheme.orange),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text(body, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
        ],
      ),
    ),
  );
}
