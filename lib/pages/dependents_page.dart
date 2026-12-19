import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class DependentsPage extends StatelessWidget {
  const DependentsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('فرزندان و افراد تحت سرپرستی'),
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
                'برای رویدادهای کودک و خانوادگی، والد یا سرپرست صاحب حساب است و شرکت‌کننده می‌تواند فرزند او باشد.',
                style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7),
              ),
              const SizedBox(height: 14),
              ...appState.dependents.map(
                (child) => Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: const Color(0xFF20263B),
                    borderRadius: BorderRadius.circular(18),
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF2A314A),
                        child: Icon(
                          Icons.child_care_rounded,
                          color: PatoghTheme.orange,
                        ),
                      ),
                      title: Text(
                        child.name,
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                      subtitle: Text('${child.age} سال • ${child.relation}'),
                      trailing: AppConfig.useSupabase
                          ? PopupMenuButton<String>(
                              onSelected: (action) async {
                                if (action == 'pickup') {
                                  await _managePickupContacts(context, child.id, child.name);
                                } else if (action == 'delete') {
                                  try {
                                    await appState.removeDependent(child.id);
                                  } catch (error) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('حذف انجام نشد: $error')),
                                    );
                                  }
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'pickup',
                                  child: Text('افراد مجاز تحویل'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('حذف فرد'),
                                ),
                              ],
                            )
                          : const Icon(
                              Icons.verified_user_outlined,
                              color: PatoghTheme.green,
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => _add(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('افزودن فرزند / فرد تحت سرپرستی'),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF20263B),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Text(
                  'اطلاعات کودک پروفایل عمومی مستقل ندارد. برای رویدادهای بدون حضور والد، تحویل کودک فقط به سرپرست یا افراد مجاز ثبت‌شده انجام می‌شود و نسخه Production می‌تواند QR یا کد یک‌بارمصرف تحویل داشته باشد.',
                  style: TextStyle(
                    color: Color(0xFFB8B8B8),
                    fontSize: 11,
                    height: 1.7,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _managePickupContacts(
    BuildContext context,
    String dependentId,
    String dependentName,
  ) async {
    final name = TextEditingController();
    final relation = TextEditingController();
    final phone = TextEditingController();
    List<Map<String, dynamic>> contacts = [];
    String? editingContactId;
    try {
      contacts = await PlatformServices.fetchMyDependentPickupPeopleV17(dependentId);
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('دریافت افراد مجاز تحویل انجام نشد: $error')),
      );
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('افراد مجاز تحویل • $dependentName'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (contacts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text('هنوز فرد مجازی برای تحویل ثبت نشده است.'),
                    ),
                  ...contacts.map((contact) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${contact['name'] ?? ''}'),
                    subtitle: Text('${contact['relation'] ?? ''} • ${contact['phone'] ?? ''}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'ویرایش',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () {
                            setDialogState(() {
                              editingContactId = '${contact['id']}';
                              name.text = '${contact['name'] ?? ''}';
                              relation.text = '${contact['relation'] ?? ''}';
                              phone.text = '${contact['phone'] ?? ''}';
                            });
                          },
                        ),
                        IconButton(
                          tooltip: 'حذف',
                          icon: const Icon(Icons.delete_outline_rounded, color: const Color(0xFFEABBCB)),
                          onPressed: () async {
                            try {
                              await PlatformServices.deleteMyDependentPickupPersonV17('${contact['id']}');
                              final rows = await PlatformServices.fetchMyDependentPickupPeopleV17(dependentId);
                              if (!dialogContext.mounted) return;
                              setDialogState(() {
                                contacts = rows;
                                if (editingContactId == '${contact['id']}') {
                                  editingContactId = null;
                                  name.clear();
                                  relation.clear();
                                  phone.clear();
                                }
                              });
                            } catch (error) {
                              if (!dialogContext.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('حذف انجام نشد: $error')),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  )),
                  const Divider(),
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'نام فرد مجاز')),
                  TextField(controller: relation, decoration: const InputDecoration(labelText: 'نسبت')),
                  TextField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'شماره تماس'),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () async {
                      try {
                        await PlatformServices.saveMyDependentPickupPersonV17(
                          dependentId: dependentId,
                          name: name.text.trim(),
                          relation: relation.text.trim(),
                          phone: phone.text.trim(),
                          contactId: editingContactId,
                        );
                        final rows = await PlatformServices.fetchMyDependentPickupPeopleV17(dependentId);
                        if (!dialogContext.mounted) return;
                        setDialogState(() {
                          contacts = rows;
                          editingContactId = null;
                          name.clear();
                          relation.clear();
                          phone.clear();
                        });
                      } catch (error) {
                        if (!dialogContext.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('ذخیره انجام نشد: $error')),
                        );
                      }
                    },
                    child: Text(editingContactId == null
                        ? 'افزودن فرد مجاز'
                        : 'ذخیره تغییرات فرد مجاز'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('بستن'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    relation.dispose();
    phone.dispose();
  }

  String _normalizeDigits(String value) => value.replaceAllMapped(
        RegExp(r'[۰-۹٠-٩]'),
        (match) {
          const digits = '01234567890123456789';
          final char = match.group(0)!;
          final code = char.codeUnitAt(0);
          final index = code >= 0x06F0 && code <= 0x06F9
              ? code - 0x06F0
              : code - 0x0660 + 10;
          return digits[index];
        },
      );

  Future<void> _add(BuildContext context) async {
    final name = TextEditingController();
    final age = TextEditingController();
    final relation = TextEditingController(text: 'فرزند');

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('افزودن فرد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'نام'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: age,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'سن'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: relation,
              decoration: const InputDecoration(labelText: 'نسبت'),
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
              final parsedAge = int.tryParse(_normalizeDigits(age.text.trim()));
              if (name.text.trim().isEmpty || parsedAge == null) return;
              try {
                await appState.addDependent(
                  name.text.trim(),
                  parsedAge,
                  relation.text.trim().isEmpty ? 'فرزند' : relation.text.trim(),
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              } catch (error) {
                if (!dialogContext.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('ذخیره انجام نشد: $error')),
                );
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );

    name.dispose();
    age.dispose();
    relation.dispose();
  }
}
