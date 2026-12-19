import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/chat_room_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _rooms = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    _loadRooms();
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    const relevant = <String>{
      'reservations',
      'patogh_events',
      'chat_messages',
      'communities',
      'community_members',
      'event_operations',
      'social',
    };
    if (appState.lastRealtimeTables.any(relevant.contains)) {
      _loadRooms();
    }
  }

  Future<void> _loadRooms() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (AppConfig.useSupabase) {
        final rows = await PlatformServices.fetchMyChatRoomsV14();
        if (!mounted) return;
        setState(() => _rooms = rows);
      } else {
        final rooms = <Map<String, dynamic>>[];
        rooms.add({
          'room_id': 'support',
          'room_type': 'support',
          'title': 'پشتیبانی پاتوق',
        });
        for (final event in appState.events) {
          if (appState.reservedIds.contains(event.id)) {
            rooms.add({
              'room_id': event.id,
              'room_type': 'event',
              'title': 'گروه ${event.title}',
            });
          }
        }
        for (final community in appState.communities) {
          if (community.joined) {
            rooms.add({
              'room_id': community.id,
              'room_type': 'community',
              'title': community.title,
            });
          }
        }
        if (mounted) setState(() => _rooms = rooms);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _loadRooms,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(22),
          children: [
            const Text('چت', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            const Text(
              'گفت‌وگوی خصوصی، اتاق رویداد و گروه/کانال بر اساس عضویت، نقش فعال و سیاست مسدودسازی کنترل می‌شوند.',
              style: TextStyle(color: Color(0xFFADB6CA), fontSize: 11),
            ),
            const SizedBox(height: 18),
            if (_loading && _rooms.isEmpty)
              const Padding(
                padding: EdgeInsets.all(28),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null && _rooms.isEmpty) ...[
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: const Color(0xFFEEDCA6))),
              const SizedBox(height: 10),
              FilledButton.icon(onPressed: _loadRooms, icon: const Icon(Icons.refresh_rounded), label: const Text('تلاش دوباره')),
            ],
            if (!_loading && _error == null && _rooms.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('هنوز اتاق گفت‌وگویی برای این حساب فعال نیست.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFC2C9D9))),
              ),
            ..._rooms.map((room) {
              final roomId = room['room_id']?.toString() ?? '';
              final title = room['title']?.toString() ?? 'گفت‌وگو';
              final preview = room['last_message']?.toString() ?? '';
              if (roomId.isEmpty) return const SizedBox.shrink();
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                child: Material(
                  color: const Color(0xFF20263B),
                  borderRadius: BorderRadius.circular(20),
                  child: ListTile(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => ChatRoomPage(
                        roomId: roomId,
                        title: title,
                        canPost: room['can_post'] as bool? ?? true,
                      )),
                    ),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFF2A314A),
                      child: Icon(Icons.groups_rounded),
                    ),
                    title: Text(title),
                    subtitle: preview.isEmpty ? null : Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_left_rounded),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
