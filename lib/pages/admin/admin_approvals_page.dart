import 'package:flutter/material.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:url_launcher/url_launcher.dart';

class AdminApprovalsPage extends StatefulWidget {
  const AdminApprovalsPage({super.key});

  @override
  State<AdminApprovalsPage> createState() => _AdminApprovalsPageState();
}

class _AdminApprovalsPageState extends State<AdminApprovalsPage> {
  late Future<List<Map<String, dynamic>>> _applications;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _applications = PlatformServices.fetchProfessionalRoleApplications();
  }

  String _roleLabel(String key) => UserRoleX.fromKey(key).label;

  Future<void> _review(Map<String, dynamic> item, String decision) async {
    final noteController = TextEditingController();
    final needsNote = decision != 'approved';
    if (needsNote) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            decision == 'rejected' ? 'رد درخواست' : 'درخواست اصلاح مدارک',
          ),
          content: TextField(
            controller: noteController,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'توضیح برای متقاضی',
              hintText: 'دلیل تصمیم یا مواردی که باید اصلاح شوند...',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('ادامه'),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        noteController.dispose();
        return;
      }
      if (noteController.text.trim().isEmpty) {
        noteController.dispose();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('برای رد یا درخواست اصلاح، توضیح کارشناس الزامی است.')),
          );
        }
        return;
      }
    }
    setState(() => _busy = true);
    try {
      await PlatformServices.reviewProfessionalRoleApplication(
        requestId: '${item['id']}',
        decision: decision,
        reviewerNote: noteController.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تصمیم بررسی ثبت شد.')));
      setState(_reload);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('ثبت تصمیم ناموفق بود: $error')));
      }
    } finally {
      noteController.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDocument(Map<String, dynamic> doc) async {
    try {
      final url = await PlatformServices.createProfessionalDocumentSignedUrl(
        '${doc['storage_path']}',
        expiresInSeconds: 120,
      );
      final uri = Uri.parse(url);
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('امکان بازکردن فایل وجود ندارد.');
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('دسترسی به مدرک ممکن نشد: $error')),
        );
      }
    }
  }

  Widget _dataRows(Map<String, dynamic> profile) {
    final excluded = {'user_id', 'updated_at', 'public_image_paths'};
    final entries = profile.entries
        .where((entry) => !excluded.contains(entry.key) && entry.value != null)
        .toList();
    if (entries.isEmpty) {
      return const Text(
        'اطلاعات حرفه‌ای ثبت نشده است.',
        style: TextStyle(color: Colors.white54),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: entries.map((entry) {
        final value = entry.value is List
            ? (entry.value as List).join('، ')
            : '${entry.value}';
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            '${entry.key}: $value',
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        );
      }).toList(),
    );
  }

  String _statusLabel(String status) => switch (status) {
        'pending' => 'در انتظار بررسی',
        'needs_changes' => 'نیازمند اصلاح',
        'approved' => 'تأییدشده',
        'rejected' => 'ردشده',
        'withdrawn' => 'پس‌گرفته‌شده',
        'suspended' => 'تعلیق‌شده',
        _ => status,
      };

  String _decisionLabel(String decision) => switch (decision) {
        'approved' => 'تأیید',
        'rejected' => 'رد',
        'needs_changes' => 'درخواست اصلاح',
        _ => decision,
      };

  Widget _applicationCard(Map<String, dynamic> item) {
    final role = '${item['requested_role']}';
    final profile = Map<String, dynamic>.from(
      (item['professional_profile'] as Map?) ?? const {},
    );
    final docs = (item['documents'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final history = (item['review_history'] as List? ?? const [])
        .map((entry) => Map<String, dynamic>.from(entry as Map))
        .toList();
    final status = '${item['status']}';
    final publicImages = (profile['public_image_paths'] as List? ?? const [])
        .map((path) => '$path')
        .toList();
    final title =
        profile['business_name'] ??
        profile['display_name'] ??
        profile['legal_name'] ??
        'درخواست حرفه‌ای';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF20263B),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF414A66)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.verified_user_outlined,
                color: PatoghTheme.orange,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$title',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            _roleLabel(role),
            style: const TextStyle(
              color: PatoghTheme.orange,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            'شناسه کاربر: ${item['user_id']}',
            style: const TextStyle(color: Colors.white38, fontSize: 9),
          ),
          Text(
            'وضعیت: ${_statusLabel(status)}',
            style: const TextStyle(color: Colors.white60, fontSize: 10),
          ),
          if ('${item['note'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '${item['note']}',
              style: const TextStyle(color: Colors.white70),
            ),
          ],
          const Divider(height: 22),
          const Text(
            'اطلاعات حرفه‌ای',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          _dataRows(profile),
          if (role == 'venue' && publicImages.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'تصاویر عمومی مکان',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            ...publicImages.map(
              (path) => TextButton.icon(
                onPressed: () async {
                  final url = PlatformServices.venuePublicImageUrl(path);
                  await launchUrl(
                    Uri.parse(url),
                    mode: LaunchMode.externalApplication,
                  );
                },
                icon: const Icon(Icons.image_outlined, size: 16),
                label: Text(
                  path.split('/').last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          if (history.isNotEmpty) ...[
            const Divider(height: 22),
            const Text(
              'سوابق تصمیم‌گیری',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            ...history
                .take(4)
                .map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      '${_decisionLabel('${entry['decision']}')} • ${entry['created_at']}'
                      '${'${entry['reviewer_note'] ?? ''}'.trim().isEmpty ? '' : ' — ${entry['reviewer_note']}'}',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
          ],
          const Divider(height: 22),
          Text(
            'مدارک پیوست (${docs.length})',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
          if (docs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'مدرکی به این درخواست متصل نشده است.',
                style: TextStyle(color: Color(0xFFFFB36B), fontSize: 11),
              ),
            ),
          ...docs.map(
            (doc) => ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.description_outlined),
              title: Text(
                '${doc['file_name']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${doc['document_type']} • ${doc['byte_size']} bytes',
              ),
              trailing: IconButton(
                tooltip: 'بازکردن امن مدرک',
                onPressed: _busy ? null : () => _openDocument(doc),
                icon: const Icon(Icons.open_in_new_rounded),
              ),
            ),
          ),
          if (status == 'pending' || status == 'needs_changes') ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _busy ? null : () => _review(item, 'approved'),
                    child: const Text('تأیید'),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _review(item, 'needs_changes'),
                    child: const Text('درخواست اصلاح'),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => _review(item, 'rejected'),
                    child: const Text('رد'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تأیید نقش‌های حرفه‌ای',
                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 5),
                      Text(
                        'بررسی اطلاعات و مدارک میزبان، هماهنگ‌کننده/لیدر و برگزارکننده',
                        style: TextStyle(color: Colors.white60, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => setState(_reload),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _applications,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'بارگذاری درخواست‌ها ناموفق بود:\n${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                  );
                }
                final items = snapshot.data ?? const [];
                if (items.isEmpty) {
                  return const Center(
                    child: Text(
                      'درخواست حرفه‌ایِ در انتظار بررسی وجود ندارد.',
                      style: TextStyle(color: Colors.white60),
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.all(18),
                  children: items.map(_applicationCard).toList(),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
