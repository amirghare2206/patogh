import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class BlockedUsersPage extends StatefulWidget {
  const BlockedUsersPage({super.key});

  @override
  State<BlockedUsersPage> createState() => _BlockedUsersPageState();
}

class _BlockedUsersPageState extends State<BlockedUsersPage> {
  List<Map<String, dynamic>> _users = const [];
  bool _loading = true;
  String? _error;
  final Set<String> _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await PlatformServices.fetchMyBlockedUsersV20();
      if (!mounted) return;
      setState(() { _users = rows; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = '$error'; _loading = false; });
    }
  }

  Future<void> _unblock(Map<String, dynamic> user) async {
    final id = '${user['user_id'] ?? ''}';
    if (id.isEmpty) return;
    setState(() => _busy.add(id));
    try {
      await appState.unblockUser(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مسدودسازی برداشته شد.')));
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('برداشتن مسدودسازی انجام نشد: $error')));
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('کاربران مسدودشده')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('دریافت فهرست انجام نشد: $_error', textAlign: TextAlign.center)))
            : _users.isEmpty
                ? const Center(child: Text('هیچ کاربری را مسدود نکرده‌ای.'))
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _users.length,
                    separatorBuilder: (_, __) => const Divider(color: PatoghTheme.surface2),
                    itemBuilder: (_, index) {
                      final user = _users[index];
                      final id = '${user['user_id'] ?? ''}';
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.block_rounded)),
                        title: Text('${user['name'] ?? 'کاربر پاتوق'}'),
                        subtitle: const Text('این حساب در حال حاضر محتوای تو را نمی‌بیند و نمی‌تواند پیام خصوصی بفرستد.'),
                        trailing: TextButton(
                          onPressed: _busy.contains(id) ? null : () => _unblock(user),
                          child: _busy.contains(id) ? const SizedBox(width: 18,height: 18,child: CircularProgressIndicator(strokeWidth: 2)) : const Text('رفع مسدودسازی'),
                        ),
                      );
                    },
                  ),
  );
}
