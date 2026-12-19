import 'package:flutter/material.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class EventStaffManagerButton extends StatelessWidget {
  final String eventId;
  const EventStaffManagerButton({super.key, required this.eventId});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => _EventStaffManagerDialog(eventId: eventId),
      ),
      icon: const Icon(Icons.group_add_rounded, size: 18),
      label: const Text('تخصیص هماهنگ‌کننده / لیدر'),
    );
  }
}

class _EventStaffManagerDialog extends StatefulWidget {
  final String eventId;
  const _EventStaffManagerDialog({required this.eventId});

  @override
  State<_EventStaffManagerDialog> createState() =>
      _EventStaffManagerDialogState();
}

class _EventStaffManagerDialogState extends State<_EventStaffManagerDialog> {
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _assigned = const [];
  List<Map<String, dynamic>> _candidates = const [];
  String _staffRole = 'coordinator';
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _roleLabel(String value) => switch (value) {
        'manager' => 'مدیر اجرایی',
        'coordinator' => 'هماهنگ‌کننده / لیدر',
        'checkin_only' => 'مسئول کنترل ورود',
        'finance' => 'مسئول مالی',
        'support' => 'پشتیبانی',
        _ => value,
      };

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final assigned = await PlatformServices.fetchEventStaffV14(widget.eventId);
      final candidates =
          await PlatformServices.searchEventStaffCandidatesV14(
        eventId: widget.eventId,
        search: _searchController.text,
      );
      if (!mounted) return;
      setState(() {
        _assigned = assigned;
        _candidates = candidates;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _assign(Map<String, dynamic> candidate) async {
    final userId = '${candidate['user_id'] ?? ''}';
    if (userId.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PlatformServices.setEventStaffV14(
        eventId: widget.eventId,
        userId: userId,
        staffRole: _staffRole,
        assigned: true,
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(Map<String, dynamic> member) async {
    final userId = '${member['user_id'] ?? ''}';
    final role = '${member['staff_role'] ?? ''}';
    if (userId.isEmpty || role.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PlatformServices.setEventStaffV14(
        eventId: widget.eventId,
        userId: userId,
        staffRole: role,
        assigned: false,
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _isAssigned(Map<String, dynamic> candidate) {
    final id = '${candidate['user_id'] ?? ''}';
    return _assigned.any((item) =>
        '${item['user_id'] ?? ''}' == id &&
        '${item['staff_role'] ?? ''}' == _staffRole);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('مدیریت نیروی اجرایی رویداد'),
      content: SizedBox(
        width: 520,
        height: 560,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'هماهنگ‌کننده و لیدر در پاتوق یک پرونده حرفه‌ای مشترک دارند. فقط حساب‌های دارای نقش فعال هماهنگ‌کننده در این فهرست نمایش داده می‌شوند.',
                    style: TextStyle(color: PatoghTheme.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  const Text('نیروهای تخصیص‌یافته',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  if (_assigned.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('هنوز نیروی اجرایی تخصیص داده نشده است.',
                          style: TextStyle(color: PatoghTheme.muted)),
                    )
                  else
                    SizedBox(
                      height: 130,
                      child: ListView.builder(
                        itemCount: _assigned.length,
                        itemBuilder: (context, index) {
                          final member = _assigned[index];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '${member['display_name'] ?? 'هماهنگ‌کننده'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(_roleLabel(
                                '${member['staff_role'] ?? ''}')),
                            trailing: IconButton(
                              tooltip: 'حذف تخصیص',
                              onPressed: _busy ? null : () => _remove(member),
                              icon: const Icon(Icons.person_remove_alt_1_rounded,
                                  color: PatoghTheme.orange),
                            ),
                          );
                        },
                      ),
                    ),
                  const Divider(),
                  const Text('افزودن نیروی اجرایی',
                      style: TextStyle(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: _staffRole,
                    decoration:
                        const InputDecoration(labelText: 'نوع مسئولیت'),
                    items: const [
                      DropdownMenuItem(
                          value: 'coordinator',
                          child: Text('هماهنگ‌کننده / لیدر')),
                      DropdownMenuItem(
                          value: 'manager', child: Text('مدیر اجرایی')),
                      DropdownMenuItem(
                          value: 'checkin_only',
                          child: Text('مسئول کنترل ورود')),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _staffRole = value);
                            }
                          },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _load(),
                          decoration: const InputDecoration(
                            hintText: 'جست‌وجو بر اساس نام، شهر یا تخصص',
                            isDense: true,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'جست‌وجو',
                        onPressed: _busy ? null : _load,
                        icon: const Icon(Icons.search_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: _candidates.isEmpty
                        ? const Center(
                            child: Text('هماهنگ‌کننده فعالی پیدا نشد.',
                                style: TextStyle(color: PatoghTheme.muted)),
                          )
                        : ListView.builder(
                            itemCount: _candidates.length,
                            itemBuilder: (context, index) {
                              final candidate = _candidates[index];
                              final assigned = _isAssigned(candidate);
                              final specialties =
                                  (candidate['specialties'] as List? ?? const [])
                                      .map((item) => '$item')
                                      .where((item) => item.isNotEmpty)
                                      .join('، ');
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${candidate['display_name'] ?? 'هماهنگ‌کننده'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text([
                                  if ('${candidate['city'] ?? ''}'.isNotEmpty)
                                    '${candidate['city']}',
                                  if (specialties.isNotEmpty) specialties,
                                ].join(' • ')),
                                trailing: assigned
                                    ? const Icon(Icons.check_circle_rounded,
                                        color: PatoghTheme.green)
                                    : IconButton(
                                        tooltip: 'تخصیص',
                                        onPressed: _busy
                                            ? null
                                            : () => _assign(candidate),
                                        icon: const Icon(Icons.person_add_alt_1_rounded),
                                      ),
                              );
                            },
                          ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _error!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: PatoghTheme.orange, fontSize: 11),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('بستن'),
        ),
        TextButton.icon(
          onPressed: _busy ? null : _load,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('به‌روزرسانی'),
        ),
      ],
    );
  }
}
