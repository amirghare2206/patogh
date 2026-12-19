import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/chat_room_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late Future<List<Map<String, dynamic>>> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    _future = PlatformServices.fetchNotificationsV14();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.contains('notifications')) {
      _reload();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  void _reload() {
    setState(() => _future = PlatformServices.fetchNotificationsV14());
  }

  Future<void> _openNotification(Map<String, dynamic> item) async {
    final id = '${item['id'] ?? ''}';
    if (item['read_at'] == null && id.isNotEmpty) {
      try {
        await PlatformServices.markNotificationReadV14(id);
      } catch (_) {}
    }
    final data = item['data'];
    if (data is Map && data['type'] == 'direct_message') {
      final roomId = data['room_id']?.toString() ?? '';
      if (roomId.startsWith('dm:') && mounted) {
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ChatRoomPage(roomId: roomId, title: 'گفت‌وگوی خصوصی', canPost: true),
        ));
      }
    }
    _reload();
  }

  Future<void> _markAllRead() async {
    setState(() => _busy = true);
    try {
      await PlatformServices.markAllNotificationsReadV14();
      _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خوانده‌شدن اعلان‌ها ثبت نشد: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.notifications_off_outlined, size: 38),
                    const SizedBox(height: 10),
                    const Text('دریافت اعلان‌ها ممکن نشد'),
                    const SizedBox(height: 8),
                    Text('${snapshot.error}', textAlign: TextAlign.center),
                    TextButton(onPressed: _reload, child: const Text('تلاش دوباره')),
                  ],
                ),
              ),
            );
          }
          final items = snapshot.data ?? const [];
          final unread = items.where((item) => item['read_at'] == null).length;
          return ListView(
            padding: const EdgeInsets.all(22),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('اعلان‌ها',
                        style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
                  ),
                  IconButton(
                    tooltip: 'به‌روزرسانی',
                    onPressed: _busy ? null : _reload,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              if (unread > 0)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _busy ? null : _markAllRead,
                    icon: const Icon(Icons.done_all_rounded),
                    label: Text('خواندن همه ($unread)'),
                  ),
                ),
              if (items.isEmpty)
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: PatoghTheme.surface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Column(
                    children: [
                      Icon(Icons.notifications_none_rounded, size: 42, color: PatoghTheme.muted),
                      SizedBox(height: 8),
                      Text('اعلان تازه‌ای نداری'),
                      SizedBox(height: 4),
                      Text('اعلان‌های رویدادها و فعالیت‌های پاتوق اینجا نمایش داده می‌شوند.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: PatoghTheme.muted, fontSize: 12)),
                    ],
                  ),
                ),
              ...items.map((item) {
                final isUnread = item['read_at'] == null;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: isUnread ? PatoghTheme.surface2 : PatoghTheme.surface,
                    borderRadius: BorderRadius.circular(18),
                    child: ListTile(
                      onTap: _busy ? null : () => _openNotification(item),
                      leading: Icon(
                        isUnread ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                        color: isUnread ? PatoghTheme.orange : PatoghTheme.muted,
                      ),
                      title: Text('${item['title'] ?? 'اعلان پاتوق'}'),
                      subtitle: Text('${item['body'] ?? ''}'),
                      trailing: isUnread
                          ? const Icon(Icons.circle, size: 9, color: PatoghTheme.orange)
                          : null,
                    ),
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}
