import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/v8_models.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class SocialLinksPage extends StatefulWidget {
  const SocialLinksPage({super.key});

  @override
  State<SocialLinksPage> createState() => _SocialLinksPageState();
}

class _SocialLinksPageState extends State<SocialLinksPage> {
  @override
  void initState() {
    super.initState();
    if (AppConfig.useSupabase) {
      appState.refreshSocialLinksV14().catchError((_) {});
    }
  }

  Future<void> _refresh() async {
    try {
      await appState.refreshSocialLinksV14();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('دریافت لینک‌ها انجام نشد: $error')),
        );
      }
    }
  }

  Future<void> _setVisibility(String id, SocialLinkVisibility value) async {
    try {
      await appState.setSocialLinkVisibility(id, value);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تغییر سطح دسترسی انجام نشد: $error')),
        );
      }
    }
  }

  Future<void> _remove(SocialLinkItem link) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف لینک'),
        content: Text('لینک ${link.platform} حذف شود؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await appState.removeSocialLink(link.id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('حذف لینک انجام نشد: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('شبکه‌های اجتماعی'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
        actions: [
          IconButton(
            tooltip: 'به‌روزرسانی',
            onPressed: appState.socialLinksLoading ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              const Text(
                'برای هر شبکه جداگانه تعیین کن چه کسانی اجازه دیدنش را داشته باشند. تغییرات در حساب تو ذخیره می‌شوند و بین دستگاه‌ها همگام خواهند شد.',
                style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7),
              ),
              if (appState.socialLinksLoading) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(minHeight: 2),
              ],
              if (appState.socialLinksError != null) ...[
                const SizedBox(height: 12),
                Text(
                  'دریافت اطلاعات ناموفق بود: ${appState.socialLinksError}',
                  style: const TextStyle(color: PatoghTheme.orange),
                ),
                TextButton(onPressed: _refresh, child: const Text('تلاش دوباره')),
              ],
              const SizedBox(height: 16),
              if (appState.socialLinks.isEmpty && !appState.socialLinksLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 22),
                  child: Text(
                    'هنوز شبکه اجتماعی ثبت نکرده‌ای.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: PatoghTheme.muted),
                  ),
                ),
              ...appState.socialLinks.map(
                (link) => Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF20263B),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.link_rounded, color: PatoghTheme.orange),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              link.platform,
                              style: const TextStyle(fontWeight: FontWeight.w900),
                            ),
                            SelectableText(
                              link.handleOrUrl,
                              style: const TextStyle(
                                color: Color(0xFFADB6CA),
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<SocialLinkVisibility>(
                        tooltip: 'سطح دسترسی',
                        initialValue: link.visibility,
                        onSelected: (value) => _setVisibility(link.id, value),
                        itemBuilder: (_) => SocialLinkVisibility.values
                            .map(
                              (value) => PopupMenuItem(
                                value: value,
                                child: Text(value.label),
                              ),
                            )
                            .toList(),
                        child: Chip(label: Text(link.visibility.label)),
                      ),
                      IconButton(
                        tooltip: 'حذف لینک',
                        onPressed: () => _remove(link),
                        icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      ),
                    ],
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add_rounded),
                label: const Text('افزودن شبکه اجتماعی'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _add() async {
    final platform = TextEditingController();
    final url = TextEditingController();
    var visibility = SocialLinkVisibility.public;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text('شبکه اجتماعی جدید'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: platform,
                maxLength: 50,
                decoration: const InputDecoration(
                  hintText: 'مثلاً اینستاگرام، ایتا، لینکدین، آپارات...',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: url,
                maxLength: 500,
                decoration: const InputDecoration(hintText: 'آدرس یا شناسه'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<SocialLinkVisibility>(
                initialValue: visibility,
                items: SocialLinkVisibility.values
                    .map(
                      (value) => DropdownMenuItem(
                        value: value,
                        child: Text(value.label),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setLocalState(() => visibility = value);
                },
                decoration: const InputDecoration(labelText: 'سطح دسترسی'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () async {
                if (platform.text.trim().isEmpty || url.text.trim().isEmpty) {
                  return;
                }
                try {
                  await appState.addSocialLink(
                    platform: platform.text.trim(),
                    url: url.text.trim(),
                    visibility: visibility,
                  );
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(content: Text('ذخیره لینک انجام نشد: $error')),
                    );
                  }
                }
              },
              child: const Text('ذخیره'),
            ),
          ],
        ),
      ),
    );

    platform.dispose();
    url.dispose();
  }
}
