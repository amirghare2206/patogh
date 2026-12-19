import 'package:flutter/material.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/models/ecosystem_models.dart';
import 'package:patogh/models/patogh_event.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/pages/venue_locations_page.dart';
import 'package:patogh/state/app_state.dart';

class CreateEventPage extends StatefulWidget {
  final String? initialTitle;
  final String? initialDescription;
  final String? editEventId;

  const CreateEventPage({
    super.key,
    this.initialTitle,
    this.initialDescription,
    this.editEventId,
  });

  @override
  State<CreateEventPage> createState() => _CreateEventPageState();
}

class _CreateEventPageState extends State<CreateEventPage> {
  final titleController = TextEditingController();
  final capacityController = TextEditingController(text: '8');
  final priceController = TextEditingController(text: '0');
  final minAgeController = TextEditingController(text: '18');
  final maxAgeController = TextEditingController(text: '45');
  final areaController = TextEditingController();
  final dateController = TextEditingController();
  final timeController = TextEditingController();
  final descriptionController = TextEditingController();
  final venueSearchController = TextEditingController();
  final venueRequestNoteController = TextEditingController();
  int _venueRequestDurationMinutes = 120;
  bool saving = false;
  bool loadingExisting = false;
  String? loadError;
  String? pendingEventId;
  String? editingCategoryId;
  String? editingExactLocationNote;
  String category = 'عمومی';
  String eventMode = 'community';
  String geographicLevel = 'شهری';
  String genderPolicy = 'عمومی';
  String attendanceMode = 'بزرگسال';
  bool sponsored = false;
  String sponsorName = '';
  List<Map<String, dynamic>> _myVenues = [];
  List<Map<String, dynamic>> _myVenueSpaces = [];
  String? _selectedVenueId;
  String? _selectedVenueSpaceId;
  bool _venueChoicesLoading = false;
  String? _venueChoicesError;

  @override
  void initState() {
    super.initState();
    titleController.text = widget.initialTitle ?? '';
    descriptionController.text = widget.initialDescription ?? '';
    if (widget.editEventId != null) {
      loadingExisting = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadRejectedEvent());
    } else if (AppConfig.useSupabase &&
        const {'venue', 'organizer'}.contains(appState.role.key)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadVenueChoices());
    }
  }

  Future<void> _loadVenueChoices() async {
    if (!AppConfig.useSupabase) return;
    setState(() { _venueChoicesLoading = true; _venueChoicesError = null; });
    try {
      final rows = appState.role.key == 'organizer'
          ? await PlatformServices.fetchPublicBookableVenuesV15(
              search: venueSearchController.text.trim(),
            )
          : await PlatformServices.fetchMyVenueLocationsV15();
      final active = rows.where((v) {
        final caps = v['capabilities'] as Map? ?? const {};
        return v['is_active'] != false && v['approved'] != false &&
            caps['event_booking'] != false && v['booking_mode'] != 'none';
      }).toList();
      String? selected = _selectedVenueId;
      if (appState.role.key == 'organizer') {
        if (selected == null || !active.any((v) => '${v['id']}' == selected)) {
          selected = null; // Never send a venue request without an explicit organizer choice.
        }
      } else if (selected == null || !active.any((v) => '${v['id']}' == selected)) {
        final primary = active.where((v) => v['is_primary'] == true).toList();
        selected = primary.isNotEmpty ? '${primary.first['id']}' : (active.length == 1 ? '${active.first['id']}' : null);
      }
      if (!mounted) return;
      setState(() {
        _myVenues = active;
        _selectedVenueId = selected;
        _venueChoicesLoading = false;
      });
      if (selected != null) await _loadVenueSpaces(selected);
      if (active.isNotEmpty && selected == null && mounted && appState.role.key == 'venue') {
        setState(() => _venueChoicesError = 'برای ساخت رویداد، یکی از مکان‌های خودت را انتخاب کن.');
      }
    } catch (e) {
      if (mounted) setState(() { _venueChoicesError = e.toString(); _venueChoicesLoading = false; });
    }
  }

  Future<void> _loadVenueSpaces(String venueId) async {
    final selected = _myVenues.where((v) => '${v['id']}' == venueId).toList();
    final capabilities = selected.isEmpty ? const <String, dynamic>{} : (selected.first['capabilities'] as Map? ?? const <String, dynamic>{});
    if (capabilities['spaces'] == false) {
      if (mounted) setState(() { _myVenueSpaces = []; _selectedVenueSpaceId = null; });
      return;
    }
    try {
      final rows = appState.role.key == 'organizer'
          ? await PlatformServices.fetchPublicBookableVenueSpacesV15(venueId)
          : await PlatformServices.fetchMyVenueSpacesV15(venueId);
      if (!mounted || _selectedVenueId != venueId) return;
      setState(() {
        _myVenueSpaces = rows.where((s) => s['is_active'] == true && s['booking_mode'] != 'none').toList();
        if (_selectedVenueSpaceId != null && !_myVenueSpaces.any((s) => '${s['id']}' == _selectedVenueSpaceId)) {
          _selectedVenueSpaceId = null;
        }
      });
    } catch (e) {
      if (mounted) setState(() { _myVenueSpaces = []; _venueChoicesError = e.toString(); });
    }
  }

  Widget _venueLocationFields() {
    if (_venueChoicesLoading) return const LinearProgressIndicator();
    if (_myVenues.isEmpty) {
      return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('برای رویداد باید یک مکان فعال با قابلیت میزبانی و رزرو ثبت شود. اگر مکان داری، قابلیت «پذیرش رویداد» و مدل رزرو آن را در مدیریت مکان‌ها فعال کن.'),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VenueLocationsPage()));
            if (mounted) await _loadVenueChoices();
          }, icon: const Icon(Icons.add_location_alt_rounded), label: const Text('ثبت یا مدیریت مکان‌ها')),
        ],
      )));
    }
    final selected = _myVenues.where((v) => '${v['id']}' == _selectedVenueId).toList();
    final caps = selected.isEmpty ? <String,dynamic>{} : Map<String,dynamic>.from((selected.first['capabilities'] as Map?) ?? const {});
    final venueCapacity = selected.isEmpty ? 0 : (selected.first['capacity'] as num?)?.toInt() ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('محل برگزاری', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        initialValue: _selectedVenueId,
        decoration: const InputDecoration(labelText: 'کسب‌وکار و مکان میزبان'),
        items: _myVenues.map((v) => DropdownMenuItem(value: '${v['id']}',
          child: Text('${v['name']} • ${v['city']}'))).toList(),
        onChanged: (value) {
          if (value == null) return;
          setState(() { _selectedVenueId = value; _selectedVenueSpaceId = null; _myVenueSpaces = []; });
          _loadVenueSpaces(value);
        },
      ),
      if (selected.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(
        '${selected.first['business_name']} • ${selected.first['venue_type_title'] ?? selected.first['custom_type_label'] ?? 'فضای میزبان'}',
        style: const TextStyle(color: Colors.white60, fontSize: 11))),
      if (_myVenueSpaces.isNotEmpty) ...[
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _selectedVenueSpaceId ?? '__whole_venue__',
          decoration: const InputDecoration(labelText: 'سالن یا فضای داخلی (اختیاری)'),
          items: [
            const DropdownMenuItem(value: '__whole_venue__', child: Text('کل مکان / بدون انتخاب سالن')),
            ..._myVenueSpaces.map((sp) => DropdownMenuItem(value: '${sp['id']}',
              child: Text('${sp['name']} • ظرفیت ${sp['capacity_max']}'))),
          ],
          onChanged: (value) => setState(() => _selectedVenueSpaceId = value == '__whole_venue__' ? null : value),
        ),
      ],
      if (venueCapacity > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Text('ظرفیت ثبت‌شده مکان: $venueCapacity نفر', style: const TextStyle(color: Colors.white60, fontSize: 11))),
      if (caps['food_menu'] == true) const Padding(padding: EdgeInsets.only(top: 4), child: Text('این مکان قابلیت منو و پیش‌سفارش دارد.', style: TextStyle(color: const Color(0xFFAEDCC0), fontSize: 11))),
      const SizedBox(height: 8),
      DropdownButtonFormField<int>(
        value: _venueRequestDurationMinutes,
        decoration: const InputDecoration(labelText: 'مدت زمان رزرو مکان'),
        items: const [
          DropdownMenuItem(value: 60, child: Text('۱ ساعت')),
          DropdownMenuItem(value: 90, child: Text('۱ ساعت و ۳۰ دقیقه')),
          DropdownMenuItem(value: 120, child: Text('۲ ساعت')),
          DropdownMenuItem(value: 180, child: Text('۳ ساعت')),
          DropdownMenuItem(value: 240, child: Text('۴ ساعت')),
          DropdownMenuItem(value: 360, child: Text('۶ ساعت')),
        ],
        onChanged: (v) { if (v != null) setState(() => _venueRequestDurationMinutes = v); },
      ),
      if (_venueChoicesError != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_venueChoicesError!, style: const TextStyle(color: const Color(0xFFEEDCA6)))),
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VenueLocationsPage()));
        if (mounted) await _loadVenueChoices();
      }, icon: const Icon(Icons.settings_outlined), label: const Text('مدیریت مکان‌ها و سالن‌ها'))),
    ]);
  }

  Widget _externalVenueRequestFields() {
    final selected = _myVenues.where((v) => '${v['id']}' == _selectedVenueId).toList();
    final selectedVenue = selected.isEmpty ? null : selected.first;
    final caps = selectedVenue == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from((selectedVenue['capabilities'] as Map?) ?? const {});
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('درخواست مکان از میزبان مستقل',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 6),
          const Text(
            'می‌توانی مکان یک سینما، کافه، رستوران، سالن یا هر میزبان دیگری را انتخاب کنی. رویداد و درخواست در یک تراکنش ثبت می‌شوند؛ مکان فقط پس از تأیید میزبان به رویداد متصل خواهد شد.',
            style: TextStyle(color: Colors.white70, height: 1.55, fontSize: 12)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(
              controller: venueSearchController,
              decoration: const InputDecoration(
                labelText: 'جست‌وجوی مکان، شهر، برند یا نوع فضا',
                prefixIcon: Icon(Icons.search),
              ),
              onSubmitted: (_) => _loadVenueChoices(),
            )),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              onPressed: _venueChoicesLoading ? null : _loadVenueChoices,
              icon: const Icon(Icons.search),
              tooltip: 'جست‌وجو',
            ),
          ]),
          if (_venueChoicesLoading) const LinearProgressIndicator(),
          if (!_venueChoicesLoading && _myVenues.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('مکان فعال و تأییدشده‌ای برای درخواست پیدا نشد. می‌توانی رویداد را بدون مکان قطعی ثبت کنی.',
                style: TextStyle(color: Colors.white60, fontSize: 12)),
            ),
          if (_venueChoicesError != null)
            Padding(padding: const EdgeInsets.only(top: 8),
              child: Text(_venueChoicesError!, style: const TextStyle(color: const Color(0xFFEEDCA6)))),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _selectedVenueId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'مکان میزبان (اختیاری)'),
            hint: const Text('فعلاً بدون انتخاب مکان'),
            items: [
              ..._myVenues.map((v) => DropdownMenuItem(
                value: '${v['id']}',
                child: Text('${v['name']} • ${v['city']} • ${v['venue_type_title'] ?? ''}',
                  overflow: TextOverflow.ellipsis),
              )),
            ],
            onChanged: (value) {
              setState(() {
                _selectedVenueId = value;
                _selectedVenueSpaceId = null;
                _myVenueSpaces = [];
                _venueChoicesError = null;
              });
              if (value != null) _loadVenueSpaces(value);
            },
          ),
          if (selectedVenue != null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() {
                  _selectedVenueId = null;
                  _selectedVenueSpaceId = null;
                  _myVenueSpaces = [];
                }),
                icon: const Icon(Icons.clear),
                label: const Text('ثبت رویداد بدون درخواست مکان'),
              ),
            ),
            const SizedBox(height: 8),
            Text('${selectedVenue['business_name']} • ${selectedVenue['venue_type_title'] ?? 'فضای میزبان'} • ظرفیت ${selectedVenue['capacity'] ?? 'نامشخص'}',
              style: const TextStyle(color: Colors.white70, fontSize: 11)),
            if (_myVenueSpaces.isNotEmpty) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _selectedVenueSpaceId ?? '__whole_venue__',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'سالن یا فضای داخلی'),
                items: [
                  const DropdownMenuItem(value: '__whole_venue__', child: Text('کل مکان / بدون انتخاب سالن')),
                  ..._myVenueSpaces.map((sp) => DropdownMenuItem(
                    value: '${sp['id']}',
                    child: Text('${sp['name']} • ظرفیت ${sp['capacity_max']}'),
                  )),
                ],
                onChanged: (value) => setState(() =>
                  _selectedVenueSpaceId = value == '__whole_venue__' ? null : value),
              ),
            ],
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              value: _venueRequestDurationMinutes,
              decoration: const InputDecoration(labelText: 'مدت زمان رزرو مکان'),
              items: const [
                DropdownMenuItem(value: 60, child: Text('۱ ساعت')),
                DropdownMenuItem(value: 90, child: Text('۱ ساعت و ۳۰ دقیقه')),
                DropdownMenuItem(value: 120, child: Text('۲ ساعت')),
                DropdownMenuItem(value: 180, child: Text('۳ ساعت')),
                DropdownMenuItem(value: 240, child: Text('۴ ساعت')),
                DropdownMenuItem(value: 360, child: Text('۶ ساعت')),
              ],
              onChanged: (v) { if (v != null) setState(() => _venueRequestDurationMinutes = v); },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: venueRequestNoteController,
              maxLength: 1000,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'پیام برای میزبان (اختیاری)',
                hintText: 'توضیح کوتاهی درباره نوع برنامه یا نیازهای اجرایی',
              ),
            ),
            if (caps['food_menu'] == true)
              const Text('این مکان قابلیت منو و پیش‌سفارش غذا نیز دارد.',
                style: TextStyle(color: const Color(0xFFAEDCC0), fontSize: 11)),
          ],
        ]),
      ),
    );
  }

  Future<void> _loadRejectedEvent() async {
    final eventId = widget.editEventId;
    if (eventId == null) return;
    try {
      final result =
          await PlatformServices.fetchRejectedOrganizerEventForEditV14(eventId);
      final event = Map<String, dynamic>.from(result['event'] as Map);
      final policy = Map<String, dynamic>.from(
        (result['policy'] as Map?) ?? const <String, dynamic>{},
      );
      if (!mounted) return;
      final categoryId = '${event['category_id'] ?? ''}';
      final matchingCategories =
          appState.categories.where((item) => item.id == categoryId).toList();
      setState(() {
        titleController.text = '${event['title'] ?? ''}';
        descriptionController.text = '${event['description'] ?? ''}';
        capacityController.text = '${event['capacity'] ?? 8}';
        priceController.text = '${event['price'] ?? 0}';
        dateController.text = '${event['date_label'] ?? ''}';
        timeController.text = '${event['time_label'] ?? ''}';
        areaController.text = '${event['area'] ?? ''}';
        minAgeController.text = '${policy['min_age'] ?? 18}';
        maxAgeController.text = '${policy['max_age'] ?? 45}';
        editingCategoryId = categoryId;
        editingExactLocationNote = '${event['exact_location_note'] ?? ''}';
        if (matchingCategories.isNotEmpty) {
          category = matchingCategories.first.title;
        } else {
          category = '${event['subtitle'] ?? 'عمومی'}';
        }
        eventMode = '${event['event_mode'] ?? 'community'}' == 'conference'
            ? 'conference'
            : 'community';
        geographicLevel = '${policy['geographic_level'] ?? 'شهری'}';
        genderPolicy = '${policy['gender_policy'] ?? 'عمومی'}';
        attendanceMode = '${policy['attendance_mode'] ?? 'بزرگسال'}';
        sponsored = policy['sponsored'] == true;
        sponsorName = '${policy['sponsor_name'] ?? ''}';
        loadingExisting = false;
        loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loadingExisting = false;
        loadError = error.toString();
      });
    }
  }

  @override
  void dispose() {
    titleController.dispose();
    capacityController.dispose();
    priceController.dispose();
    minAgeController.dispose();
    maxAgeController.dispose();
    areaController.dispose();
    dateController.dispose();
    timeController.dispose();
    descriptionController.dispose();
    venueSearchController.dispose();
    venueRequestNoteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.editEventId == null
            ? 'ساخت پاتوق جدید'
            : 'اصلاح رویداد و ارسال مجدد'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: loadingExisting
          ? const Center(child: CircularProgressIndicator())
          : loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('اطلاعات رویداد بارگذاری نشد.'),
                        const SizedBox(height: 8),
                        Text(loadError!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _loadRejectedEvent,
                          child: const Text('تلاش دوباره'),
                        ),
                      ],
                    ),
                  ),
                )
              : Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'عنوان پاتوق',
                  hintText: 'مثلاً قرار شام برنامه‌نویس‌ها',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: appState.categories.any(
                  (item) => item.isActive && item.title == category,
                )
                    ? category
                    : (appState.categories.where((item) => item.isActive).isEmpty
                        ? 'عمومی'
                        : appState.categories.firstWhere((item) => item.isActive).title),
                items: [
                  if (appState.categories.where((item) => item.isActive).isEmpty)
                    const DropdownMenuItem(value: 'عمومی', child: Text('عمومی')),
                  ...appState.categories
                      .where((item) => item.isActive)
                      .map(
                        (item) => DropdownMenuItem(
                          value: item.title,
                          child: Text(item.title),
                        ),
                      ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => category = value);
                },
                decoration: const InputDecoration(labelText: 'دسته‌بندی'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: eventMode,
                decoration: const InputDecoration(labelText: 'نوع رویداد'),
                items: [
                  const DropdownMenuItem(value: 'community', child: Text('رویداد عادی پاتوق')),
                  if (!AppConfig.useSupabase ||
                      AppConfig.batch3ServicesEnabled ||
                      widget.editEventId != null)
                    const DropdownMenuItem(value: 'conference', child: Text('همایش / کنفرانس')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => eventMode = value);
                },
              ),
              if (AppConfig.useSupabase && appState.role.key == 'venue' && widget.editEventId == null) ...[
                const SizedBox(height: 16),
                _venueLocationFields(),
                const SizedBox(height: 12),
              ],
              if (AppConfig.useSupabase && appState.role.key == 'organizer' && widget.editEventId == null) ...[
                const SizedBox(height: 16),
                _externalVenueRequestFields(),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 12),
              const Text(
                'سطح و شرایط حضور',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: geographicLevel,
                items: const ['محلی', 'شهری', 'منطقه‌ای', 'کشوری']
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text(value)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => geographicLevel = value);
                },
                decoration: const InputDecoration(labelText: 'سطح جغرافیایی'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: areaController,
                decoration: const InputDecoration(
                  labelText: 'محدوده جغرافیایی',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: dateController,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: 'تاریخ رویداد',
                        hintText: '۱۴۰۵/۰۹/۲۵',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: timeController,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: 'ساعت شروع',
                        hintText: '۲۰:۳۰',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: minAgeController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'حداقل سن'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: maxAgeController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'حداکثر سن'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: genderPolicy,
                items: const ['عمومی', 'ویژه بانوان', 'ویژه آقایان', 'خانوادگی']
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text(value)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => genderPolicy = value);
                },
                decoration: const InputDecoration(
                  labelText: 'سیاست جنسیتی / خانوادگی',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: attendanceMode,
                items:
                    const [
                          'بزرگسال',
                          'کودک با والد',
                          'کودک بدون والد با تحویل امن',
                          'خانوادگی',
                          'نوجوان و بزرگسال',
                          'حرفه‌ای',
                        ]
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value),
                          ),
                        )
                        .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => attendanceMode = value);
                },
                decoration: const InputDecoration(labelText: 'نوع حضور'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: capacityController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'ظرفیت'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: priceController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'قیمت (تومان)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descriptionController,
                minLines: 3,
                maxLines: 5,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'توضیحات',
                  hintText: 'حال‌وهوای پاتوق، قوانین و برنامه را توضیح بده...',
                ),
              ),
              const SizedBox(height: 22),
              FilledButton.icon(
                onPressed: saving || loadingExisting ? null : _save,
                icon: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded),
                label: Text(
                  saving
                      ? 'در حال ثبت...'
                      : widget.editEventId == null
                          ? 'ارسال برای بررسی ادمین'
                          : 'ثبت اصلاحات و ارسال مجدد',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _normalizeDigits(String value) {
    const persian = '۰۱۲۳۴۵۶۷۸۹';
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    var output = value;
    for (var i = 0; i < 10; i++) {
      output = output.replaceAll(persian[i], '$i');
      output = output.replaceAll(arabic[i], '$i');
    }
    return output;
  }

  bool _validDateLabel(String value) {
    final normalized = _normalizeDigits(value.trim());
    final match = RegExp(r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})$')
        .firstMatch(normalized);
    if (match == null) return false;
    final month = int.tryParse(match.group(2) ?? '');
    final day = int.tryParse(match.group(3) ?? '');
    return month != null &&
        day != null &&
        month >= 1 &&
        month <= 12 &&
        day >= 1 &&
        day <= 31;
  }

  bool _validTimeLabel(String value) {
    final normalized = _normalizeDigits(value.trim());
    final match = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$')
        .firstMatch(normalized);
    return match != null;
  }

  Future<void> _save() async {
    if (saving) return;
    final activeRole = appState.role.key;
    if (!const {'venue', 'organizer', 'admin'}.contains(activeRole)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ساخت رویداد فقط برای نقش میزبان، برگزارکننده یا ادمین فعال است.'),
        ),
      );
      return;
    }

    final title = titleController.text.trim();
    final area = areaController.text.trim();
    final description = descriptionController.text.trim();
    final capacity = int.tryParse(_normalizeDigits(capacityController.text));
    final price = int.tryParse(_normalizeDigits(priceController.text));
    final minAge = int.tryParse(_normalizeDigits(minAgeController.text));
    final maxAge = int.tryParse(_normalizeDigits(maxAgeController.text));
    final date = dateController.text.trim();
    final time = timeController.text.trim();

    final selectedVenueRows = _myVenues.where((v) => '${v['id']}' == _selectedVenueId).toList();
    final selectedVenueCapacity = selectedVenueRows.isEmpty
        ? 0 : (selectedVenueRows.first['capacity'] as num?)?.toInt() ?? 0;
    final selectedSpaceRows = _myVenueSpaces.where((sp) => '${sp['id']}' == _selectedVenueSpaceId).toList();
    final selectedSpaceCapacity = selectedSpaceRows.isEmpty
        ? 0 : (selectedSpaceRows.first['capacity_max'] as num?)?.toInt() ?? 0;

    String? validationError;
    if (title.length < 5 || title.length > 120) {
      validationError = 'عنوان رویداد باید بین ۵ تا ۱۲۰ نویسه باشد.';
    } else if (AppConfig.useSupabase && activeRole == 'venue' && widget.editEventId == null && _selectedVenueId == null) {
      validationError = 'ابتدا مکان برگزاری رویداد را انتخاب کن.';
    } else if (AppConfig.useSupabase && const {'venue','organizer'}.contains(activeRole) &&
        _selectedVenueId != null && selectedVenueCapacity > 0 && capacity != null &&
        capacity > selectedVenueCapacity) {
      validationError = 'ظرفیت رویداد از ظرفیت ثبت‌شده مکان بیشتر است.';
    } else if (AppConfig.useSupabase && const {'venue','organizer'}.contains(activeRole) &&
        _selectedVenueId != null && _selectedVenueSpaceId != null &&
        selectedSpaceCapacity > 0 && capacity != null && capacity > selectedSpaceCapacity) {
      validationError = 'ظرفیت رویداد از ظرفیت سالن انتخاب‌شده بیشتر است.';
    } else if (area.length < 2 || area.length > 120) {
      validationError = 'محدوده جغرافیایی را به‌درستی وارد کن.';
    } else if (!_validDateLabel(date)) {
      validationError = 'تاریخ را به شکل سال/ماه/روز وارد کن؛ مثال: ۱۴۰۵/۰۹/۲۵';
    } else if (!_validTimeLabel(time)) {
      validationError = 'ساعت را به شکل ۲۴ ساعته وارد کن؛ مثال: ۲۰:۳۰';
    } else if (capacity == null || capacity < 1 || capacity > 100000) {
      validationError = 'ظرفیت باید عددی بین ۱ تا ۱۰۰٬۰۰۰ باشد.';
    } else if (price == null || price < 0) {
      validationError = 'مبلغ رویداد معتبر نیست.';
    } else if (AppConfig.useSupabase && price > 0) {
      validationError = 'تا زمان تکمیل و تأیید درگاه پرداخت، در نسخه متصل به سرور فقط رویداد رایگان قابل انتشار است.';
    } else if (AppConfig.useSupabase && (genderPolicy != 'عمومی' && genderPolicy != 'خانوادگی')) {
      validationError = 'سیاست‌های جنسیتی اختصاصی تا زمان تکمیل احراز جنسیت قابل انتشار نیستند؛ سیاست عمومی یا خانوادگی را انتخاب کن.';
    } else if (minAge == null ||
        maxAge == null ||
        minAge < 0 ||
        maxAge > 120 ||
        minAge > maxAge) {
      validationError = 'محدوده سنی معتبر نیست.';
    } else if (description.length < 20 || description.length > 2000) {
      validationError = 'توضیحات باید بین ۲۰ تا ۲۰۰۰ نویسه باشد.';
    }

    if (validationError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(validationError)),
      );
      return;
    }

    setState(() => saving = true);
    try {
      final now = DateTime.now();
      final id = widget.editEventId ?? (pendingEventId ??= 'patogh-${now.microsecondsSinceEpoch}');
      final selectedCategory = appState.categories
          .where((item) => item.title == category)
          .toList();
      final event = PatoghEvent(
        id: id,
        categoryId: selectedCategory.isEmpty
            ? (editingCategoryId ?? 'intro')
            : selectedCategory.first.id,
        title: title,
        subtitle: category,
        date: date,
        time: time,
        area: area,
        exactLocationNote: editingExactLocationNote ??
            'نشانی دقیق پس از تأیید و مطابق سیاست حریم خصوصی نمایش داده می‌شود.',
        price: price!,
        capacity: capacity!,
        reserved: 0,
        womenOnly: genderPolicy == 'ویژه بانوان',
        discounted: false,
        discountPercent: 0,
        description: description,
        participants: const [],
        tags: [category, geographicLevel, genderPolicy],
        gradient: const [Color(0xFF295B6A), Color(0xFF13242A)],
        icon: Icons.groups_rounded,
      );

      final policy = <String, dynamic>{
        'geographic_level': geographicLevel,
        'geographic_label': area,
        'min_age': minAge,
        'max_age': maxAge,
        'gender_policy': genderPolicy,
        'attendance_mode': attendanceMode,
        'sponsored': sponsored,
        'sponsor_name': sponsorName,
        'no_show_penalty': 0,
      };

      if (AppConfig.useSupabase) {
        if (widget.editEventId != null) {
          await PlatformServices.resubmitRejectedOrganizerEventV14(
            eventId: widget.editEventId!,
            event: event,
            policy: policy,
            eventMode: eventMode,
          );
        } else {
          if (activeRole == 'organizer' && _selectedVenueId != null) {
            await PlatformServices.createOrganizerEventWithVenueRequestV15(
              event: event,
              policy: policy,
              eventMode: eventMode,
              venueId: _selectedVenueId!,
              venueSpaceId: _selectedVenueSpaceId,
              durationMinutes: _venueRequestDurationMinutes,
              note: venueRequestNoteController.text,
            );
          } else if (activeRole == 'venue') {
            await PlatformServices.createVenueEventWithDurationV15(
              event: event,
              policy: policy,
              eventMode: eventMode,
              venueId: _selectedVenueId!,
              venueSpaceId: _selectedVenueSpaceId,
              durationMinutes: _venueRequestDurationMinutes,
            );
          } else {
            await PlatformServices.createProfessionalEventV14(
              event: event,
              policy: policy,
              role: activeRole,
              eventMode: eventMode,
            );
          }
        }
      } else {
        await appState.createEvent(event);
        await appState.setEventPolicy(
          EventAudiencePolicy(
            eventId: id,
            geographicLevel: geographicLevel,
            geographicLabel: area,
            minAge: minAge!,
            maxAge: maxAge!,
            genderPolicy: genderPolicy,
            attendanceMode: attendanceMode,
            noShowPenalty: 0,
          ),
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppConfig.useSupabase
                ? (widget.editEventId != null
                    ? 'اصلاحات با موفقیت ثبت و برای بررسی مجدد ارسال شد.'
                    : activeRole == 'organizer' && _selectedVenueId != null
                        ? 'رویداد ثبت شد و درخواست میزبانی برای میزبان ارسال شد؛ مکان پس از تأیید قطعی می‌شود.'
                        : eventMode == 'conference'
                            ? 'همایش با موفقیت برای بررسی ادمین ارسال شد.'
                            : 'رویداد با موفقیت برای بررسی ادمین ارسال شد.')
                : 'رویداد در حالت نمایشی ساخته شد؛ این داده در سرور ذخیره نشده است.',
          ),
        ),
      );
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ثبت رویداد کامل نشد: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
