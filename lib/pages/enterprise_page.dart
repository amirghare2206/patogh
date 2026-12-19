import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class EnterprisePage extends StatefulWidget {
  const EnterprisePage({super.key});

  @override
  State<EnterprisePage> createState() => _EnterprisePageState();
}

class _EnterprisePageState extends State<EnterprisePage> {
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _organizations = const [];
  List<Map<String, dynamic>> _requests = const [];
  List<Map<String, dynamic>> _credits = const [];
  List<Map<String, dynamic>> _providers = const [];
  List<Map<String, dynamic>> _organizationInvites = const [];
  String? _selectedOrganizationId;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onSharedDataChanged);
    if (AppConfig.useSupabase) _load();
  }

  void _onSharedDataChanged() {
    if (!mounted || !AppConfig.useSupabase) return;
    if (appState.lastRealtimeTables.contains('organizations')) {
      _load();
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onSharedDataChanged);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await Future.wait([
        PlatformServices.fetchMyOrganizationsV14(),
        PlatformServices.fetchCorporateRequestsV14(),
        PlatformServices.fetchMyEmployeeCreditsV14(),
        PlatformServices.fetchMyProviderEntitiesV14(),
        PlatformServices.fetchMyOrganizationInvitesV14(),
      ]);
      if (!mounted) return;
      setState(() {
        _organizations = rows[0];
        _requests = rows[1];
        _credits = rows[2];
        _providers = rows[3];
        _organizationInvites = rows[4];
        if (_selectedOrganizationId == null ||
            !_organizations.any((o) => '${o['id']}' == _selectedOrganizationId)) {
          _selectedOrganizationId = _organizations.isEmpty ? null : '${_organizations.first['id']}';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _friendly(Object error) {
    final raw = error.toString();
    if (raw.contains('CORPORATE_REQUEST_PERMISSION_REQUIRED')) return 'ثبت درخواست فقط برای مالک، منابع انسانی یا مدیر سازمان مجاز است.';
    if (raw.contains('ORGANIZATION_BUDGET_PERMISSION_REQUIRED')) return 'تنظیم بودجه فقط برای مالک، منابع انسانی یا مالی سازمان مجاز است.';
    if (raw.contains('APPROVED_OWNED_VENUE_REQUIRED')) return 'برای ارسال پیشنهاد، میزبان تأییدشده متعلق به حساب لازم است.';
    if (raw.contains('APPROVED_OWNED_ORGANIZER_REQUIRED')) return 'برای ارسال پیشنهاد، برگزارکننده تأییدشده متعلق به حساب لازم است.';
    if (raw.contains('ORGANIZATION_BUDGET_EXCEEDED')) return 'بودجه سازمان برای این تخصیص کافی نیست.';
    if (raw.contains('ORGANIZATION_INVITE_PERMISSION_REQUIRED')) return 'دعوت کارمند فقط برای مالک یا منابع انسانی سازمان مجاز است.';
    if (raw.contains('ORGANIZATION_INVITE_NOT_FOUND')) return 'دعوت سازمانی معتبر یا در انتظار پاسخ نیست.';
    if (raw.contains('ACTIVE_ORGANIZATION_EMPLOYEE_REQUIRED')) return 'کاربر مقصد، کارمند فعال این سازمان نیست.';
    return raw.replaceFirst('Exception: ', '');
  }

  Future<void> _createOrganization() async {
    final name = TextEditingController();
    final registration = TextEditingController();
    final city = TextEditingController();
    String type = 'company';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text('ثبت سازمان'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'نام سازمان')),
            DropdownButtonFormField<String>(
              value: type,
              decoration: const InputDecoration(labelText: 'نوع سازمان'),
              items: const [
                DropdownMenuItem(value: 'company', child: Text('شرکت')),
                DropdownMenuItem(value: 'factory', child: Text('کارخانه')),
                DropdownMenuItem(value: 'school', child: Text('مدرسه')),
                DropdownMenuItem(value: 'university', child: Text('دانشگاه')),
                DropdownMenuItem(value: 'ngo', child: Text('سازمان مردم‌نهاد')),
                DropdownMenuItem(value: 'government', child: Text('نهاد دولتی')),
                DropdownMenuItem(value: 'other', child: Text('سایر')),
              ],
              onChanged: (v) => setLocalState(() => type = v ?? type),
            ),
            TextField(controller: registration, decoration: const InputDecoration(labelText: 'شناسه / شماره ثبت (اختیاری)')),
            TextField(controller: city, decoration: const InputDecoration(labelText: 'شهر')),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ثبت سازمان')),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.createOrganizationV14(name: name.text, organizationType: type, registrationNo: registration.text, city: city.text);
        await _load();
      } catch (error) {
        if (mounted) _message(_friendly(error));
      }
    }
    name.dispose(); registration.dispose(); city.dispose();
  }

  Future<void> _createBudget() async {
    final orgId = _selectedOrganizationId;
    if (orgId == null) {
      _message('ابتدا یک سازمان ثبت کن.');
      return;
    }
    final title = TextEditingController(text: 'بودجه ماهانه');
    final amount = TextEditingController(text: '50000000');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تعریف بودجه سازمان'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان بودجه')),
          TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ کل (تومان)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ثبت بودجه')),
        ],
      ),
    );
    if (ok == true) {
      try {
        final now = DateTime.now();
        await PlatformServices.createOrganizationBudgetV14(
          organizationId: orgId,
          title: title.text,
          totalAmount: int.parse(amount.text.trim()),
          periodStart: DateTime(now.year, now.month, 1),
          periodEnd: DateTime(now.year, now.month + 1, 0),
        );
        await _load();
      } catch (error) {
        if (mounted) _message(_friendly(error));
      }
    }
    title.dispose(); amount.dispose();
  }

  Future<void> _createRequest() async {
    final orgId = _selectedOrganizationId;
    if (orgId == null) {
      _message('برای ثبت درخواست، ابتدا سازمان خودت را ایجاد یا انتخاب کن.');
      return;
    }
    final title = TextEditingController();
    final eventType = TextEditingController(text: 'همایش / گردهمایی');
    final city = TextEditingController();
    final people = TextEditingController(text: '50');
    final budget = TextEditingController(text: '0');
    bool catering = false;
    bool privateSpace = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text('درخواست سازمانی جدید'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان برنامه')),
            TextField(controller: eventType, decoration: const InputDecoration(labelText: 'نوع برنامه')),
            TextField(controller: city, decoration: const InputDecoration(labelText: 'شهر')),
            TextField(controller: people, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'تعداد نفرات')),
            TextField(controller: budget, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'بودجه (تومان)')),
            SwitchListTile(value: catering, onChanged: (v) => setLocalState(() => catering = v), title: const Text('پذیرایی لازم است')),
            SwitchListTile(value: privateSpace, onChanged: (v) => setLocalState(() => privateSpace = v), title: const Text('فضای خصوصی لازم است')),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ثبت درخواست')),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.createCorporateRequestV14(
          organizationId: orgId,
          title: title.text,
          eventType: eventType.text,
          city: city.text,
          peopleCount: int.parse(people.text.trim()),
          budget: int.parse(budget.text.trim()),
          cateringRequired: catering,
          privateSpace: privateSpace,
        );
        await _load();
      } catch (error) {
        if (mounted) _message(_friendly(error));
      }
    }
    title.dispose(); eventType.dispose(); city.dispose(); people.dispose(); budget.dispose();
  }

  Future<void> _grantCredit() async {
    final orgId = _selectedOrganizationId;
    if (orgId == null) {
      _message('ابتدا سازمان را انتخاب کن.');
      return;
    }
    final employeeId = TextEditingController();
    final amount = TextEditingController(text: '1000000');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تخصیص اعتبار کارمند'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: employeeId, decoration: const InputDecoration(labelText: 'شناسه کاربری کارمند (UUID)')),
          TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ اعتبار (تومان)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تخصیص')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.grantEmployeeCreditV14(
          organizationId: orgId,
          employeeUserId: employeeId.text.trim(),
          amount: int.parse(amount.text.trim()),
        );
        await _load();
      } catch (error) {
        if (mounted) _message(_friendly(error));
      }
    }
    employeeId.dispose(); amount.dispose();
  }

  Future<void> _inviteEmployee() async {
    final orgId = _selectedOrganizationId;
    if (orgId == null) {
      _message('ابتدا سازمان را انتخاب کن.');
      return;
    }
    final employeeId = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('دعوت کارمند به سازمان'),
        content: TextField(controller: employeeId, decoration: const InputDecoration(labelText: 'شناسه کاربری کارمند (UUID)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ارسال دعوت')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.inviteOrganizationEmployeeV14(
          organizationId: orgId,
          employeeUserId: employeeId.text.trim(),
        );
        await _load();
        if (mounted) _message('دعوت سازمانی ثبت شد و اعلان برای کاربر ارسال شد.');
      } catch (error) {
        if (mounted) _message(_friendly(error));
      }
    }
    employeeId.dispose();
  }

  Future<void> _respondOrganizationInvite(Map<String, dynamic> invite, String response) async {
    try {
      await PlatformServices.respondOrganizationInviteV14(
        inviteId: '${invite['id']}',
        response: response,
      );
      await _load();
      if (mounted) _message(response == 'accepted' ? 'عضویت کارمندی فعال شد.' : 'دعوت رد شد.');
    } catch (error) {
      if (mounted) _message(_friendly(error));
    }
  }

  Future<void> _sendProposal(Map<String, dynamic> request) async {
    if (_providers.isEmpty) {
      _message('برای پیشنهاد باید پروفایل میزبان یا برگزارکننده تأییدشده و نقش فعال داشته باشی.');
      return;
    }
    String providerId = '${_providers.first['id']}';
    String providerType = '${_providers.first['type']}';
    final price = TextEditingController(text: '0');
    final notes = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text('ارسال پیشنهاد سازمانی'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              value: providerId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'پروفایل حرفه‌ای'),
              items: _providers.map((p) => DropdownMenuItem(value: '${p['id']}', child: Text('${p['name']} • ${p['type']}'))).toList(),
              onChanged: (v) {
                final selected = _providers.firstWhere((p) => '${p['id']}' == v);
                setLocalState(() {
                  providerId = v ?? providerId;
                  providerType = '${selected['type']}';
                });
              },
            ),
            TextField(controller: price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'مبلغ پیشنهاد (تومان)')),
            TextField(controller: notes, decoration: const InputDecoration(labelText: 'شرح پیشنهاد')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('ارسال')),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await PlatformServices.createCorporateProposalV14(
          requestId: '${request['id']}',
          proposerType: providerType,
          proposerRef: providerId,
          totalPrice: int.parse(price.text.trim()),
          proposal: {'description': notes.text.trim()},
        );
        await _load();
      } catch (error) {
        if (mounted) _message(_friendly(error));
      }
    }
    price.dispose(); notes.dispose();
  }

  Future<void> _viewProposals(Map<String, dynamic> request) async {
    try {
      final proposals = await PlatformServices.fetchCorporateProposalsV14('${request['id']}');
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: ListView(shrinkWrap: true, children: [
              Text('پیشنهادها: ${request['title']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              if (proposals.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('هنوز پیشنهادی ثبت نشده است.')),
              ...proposals.map((proposal) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('${proposal['proposer_type']} • ${proposal['total_price']} تومان'),
                    Text('${(proposal['proposal'] as Map?)?['description'] ?? ''}', style: const TextStyle(color: PatoghTheme.muted)),
                    Text('وضعیت: ${proposal['status']}'),
                    if (request['can_decide'] == true)
                      Wrap(children: [
                        TextButton(onPressed: () async {
                          try {
                            await PlatformServices.decideCorporateProposalV14(proposalId: '${proposal['id']}', decision: 'shortlisted');
                            if (sheetContext.mounted) Navigator.pop(sheetContext);
                            await _load();
                          } catch (error) { if (mounted) _message(_friendly(error)); }
                        }, child: const Text('فهرست کوتاه')),
                        TextButton(onPressed: () async {
                          try {
                            await PlatformServices.decideCorporateProposalV14(proposalId: '${proposal['id']}', decision: 'rejected');
                            if (sheetContext.mounted) Navigator.pop(sheetContext);
                            await _load();
                          } catch (error) { if (mounted) _message(_friendly(error)); }
                        }, child: const Text('رد')),
                        FilledButton(onPressed: () async {
                          try {
                            await PlatformServices.decideCorporateProposalV14(proposalId: '${proposal['id']}', decision: 'accepted');
                            if (sheetContext.mounted) Navigator.pop(sheetContext);
                            await _load();
                          } catch (error) { if (mounted) _message(_friendly(error)); }
                        }, child: const Text('پذیرش')),
                      ]),
                  ]),
                ),
              )),
            ]),
          ),
        ),
      );
    } catch (error) {
      if (mounted) _message(_friendly(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('پاتوق سازمانی B2B / B2E'),
        leading: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.arrow_forward_rounded)),
        actions: [if (AppConfig.useSupabase) IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: AppConfig.useSupabase ? _buildRemote() : _buildDemo(),
    );
  }

  Widget _buildRemote() {
    if (_loading && _organizations.isEmpty && _requests.isEmpty && _credits.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null && _organizations.isEmpty && _requests.isEmpty) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_rounded, size: 42, color: PatoghTheme.muted),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: _load, child: const Text('تلاش دوباره')),
        ]),
      ));
    }
    final selectedMatches = _organizations.where((o) => '${o['id']}' == _selectedOrganizationId).toList();
    final selectedOrg = selectedMatches.isEmpty ? null : selectedMatches.first;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('سازمان‌ها، درخواست‌های B2B، پیشنهاد میزبان‌ها و اعتبار B2E از سرور مدیریت می‌شوند. ساخت سازمان، ایجاد بودجه و تصمیم‌گیری پیشنهادها بر اساس عضویت و سطح دسترسی انجام می‌شود.', style: TextStyle(color: Color(0xFFC2C9D9), height: 1.7)),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _createOrganization, icon: const Icon(Icons.add_business_rounded), label: const Text('ثبت سازمان جدید')),
          if (_organizations.isNotEmpty) ...[
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: _selectedOrganizationId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'سازمان فعال'),
              items: _organizations.map((o) => DropdownMenuItem(value: '${o['id']}', child: Text('${o['name']}'))).toList(),
              onChanged: (v) => setState(() => _selectedOrganizationId = v),
            ),
            if (selectedOrg != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(18)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${selectedOrg['name']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                  Text('${selectedOrg['organization_type']} • نقش شما: ${selectedOrg['member_role']} • ${selectedOrg['employee_count']} کارمند'),
                  const SizedBox(height: 8),
                  Text('بودجه فعال: ${selectedOrg['budget_total']} تومان • تخصیص‌یافته: ${selectedOrg['budget_allocated']} تومان', style: const TextStyle(color: PatoghTheme.orange)),
                ]),
              ),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(onPressed: _createBudget, icon: const Icon(Icons.account_balance_wallet_outlined), label: const Text('تعریف بودجه')),
                OutlinedButton.icon(onPressed: _createRequest, icon: const Icon(Icons.add_task_rounded), label: const Text('درخواست B2B')),
                OutlinedButton.icon(onPressed: _grantCredit, icon: const Icon(Icons.card_giftcard_rounded), label: const Text('اعتبار B2E')),
                OutlinedButton.icon(onPressed: _inviteEmployee, icon: const Icon(Icons.person_add_alt_1_rounded), label: const Text('دعوت کارمند')),
              ]),
            ],
          ],
          const SizedBox(height: 16),
          const Text('درخواست‌های سازمانی', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          const SizedBox(height: 8),
          if (_requests.isEmpty) const Text('درخواستی در دسترس نیست.', style: TextStyle(color: PatoghTheme.muted)),
          ..._requests.map((request) => Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${request['title']}', style: const TextStyle(fontWeight: FontWeight.w900)),
              Text('${request['organization_name'] ?? ''} • ${request['city'] ?? ''} • ${request['people_count']} نفر', style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 10)),
              Text('بودجه اعلام‌شده: ${request['budget'] ?? 'محرمانه'} تومان • پیشنهادها: ${request['proposal_count']}', style: const TextStyle(fontSize: 10)),
              Text('وضعیت: ${request['status']}', style: const TextStyle(color: PatoghTheme.green, fontSize: 10)),
              Wrap(children: [
                TextButton(onPressed: () => _viewProposals(request), child: const Text('مشاهده پیشنهادها')),
                if (_providers.isNotEmpty && (request['status'] == 'open' || request['status'] == 'collecting'))
                  FilledButton.tonal(onPressed: () => _sendProposal(request), child: const Text('ارسال پیشنهاد')),
              ]),
            ]),
          )),
          const SizedBox(height: 14),
          const Text('دعوت‌های سازمانی من', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          const SizedBox(height: 8),
          if (_organizationInvites.isEmpty) const Text('دعوت سازمانی در انتظار پاسخی وجود ندارد.', style: TextStyle(color: PatoghTheme.muted)),
          ..._organizationInvites.map((invite) => Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${invite['organization_name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('دعوت برای عضویت کارمندی', style: const TextStyle(color: PatoghTheme.muted, fontSize: 10)),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => _respondOrganizationInvite(invite, 'declined'), child: const Text('رد دعوت'))),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton(onPressed: () => _respondOrganizationInvite(invite, 'accepted'), child: const Text('پذیرش'))),
                ]),
              ]),
            ),
          )),
          const SizedBox(height: 14),
          const Text('اعتبارهای کارمندی من', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          const SizedBox(height: 8),
          if (_credits.isEmpty) const Text('اعتبار سازمانی فعالی برای این حساب ثبت نشده است.', style: TextStyle(color: PatoghTheme.muted)),
          ..._credits.map((credit) => ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            tileColor: const Color(0xFF20263B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text('${credit['organization_name']}'),
            subtitle: Text('اعتبار: ${credit['granted_amount']} • مصرف: ${credit['used_amount']} تومان'),
            trailing: Text('${credit['remaining_amount']} تومان', style: const TextStyle(color: PatoghTheme.green, fontWeight: FontWeight.w900)),
          )),
        ],
      ),
    );
  }

  Widget _buildDemo() {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final org = appState.organizations.first;
        final remaining = org.monthlyBudget - org.usedBudget;
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(17),
              decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(org.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                Text(org.type, style: const TextStyle(color: PatoghTheme.orange)),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: _metric('کارمند', '${org.employees}')),
                  Expanded(child: _metric('بودجه ماه', '${org.monthlyBudget ~/ 1000000} م')),
                  Expanded(child: _metric('باقیمانده', '${remaining ~/ 1000000} م')),
                ]),
              ]),
            ),
            const SizedBox(height: 14),
            _section('B2B • رویداد شرکتی', 'شرکت درخواست تیم‌سازی، همایش، گردهمایی یا پذیرایی سازمانی ثبت می‌کند و میزبان‌ها/آژانس‌های تأییدشده پیشنهاد می‌دهند.', Icons.business_center_rounded),
            _section('B2E • مزایای کارمندی', 'سازمان می‌تواند برای هر کارمند اعتبار ماهانه، سقف هر رزرو و دسته‌های مجاز تعریف کند.', Icons.badge_rounded),
            _section('پذیرایی سازمانی میزبان', 'میزبان می‌تواند پکیج جلسه، صبحانه شرکتی، ناهار، فضای خصوصی، پروژکتور و خدمات VIP ارائه کند.', Icons.room_service_rounded),
            const SizedBox(height: 8),
            ...appState.corporateRequests.map((request) => ListTile(
              tileColor: const Color(0xFF20263B),
              title: Text(request.title),
              subtitle: Text('${request.city} • ${request.people} نفر • بودجه ${request.budget} تومان'),
              trailing: Text(request.status, style: const TextStyle(color: PatoghTheme.green, fontSize: 10)),
            )),
          ],
        );
      },
    );
  }

  Widget _metric(String label, String value) {
    return Column(children: [
      Text(value, style: const TextStyle(color: PatoghTheme.orange, fontSize: 18, fontWeight: FontWeight.w900)),
      Text(label, style: const TextStyle(color: Color(0xFFADB6CA), fontSize: 9)),
    ]);
  }

  Widget _section(String title, String body, IconData icon) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: const Color(0xFF20263B), borderRadius: BorderRadius.circular(18)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: PatoghTheme.orange),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text(body, style: const TextStyle(color: Color(0xFFC2C9D9), fontSize: 11, height: 1.6)),
        ])),
      ]),
    );
  }
}
