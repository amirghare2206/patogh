import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:patogh/models/user_role.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/theme/patogh_theme.dart';

class ProfessionalRoleApplicationPage extends StatefulWidget {
  final UserRole role;
  final String? existingRequestId;
  final Map<String, dynamic> initialProfile;
  final int existingDocumentCount;

  const ProfessionalRoleApplicationPage({
    super.key,
    required this.role,
    this.existingRequestId,
    this.initialProfile = const {},
    this.existingDocumentCount = 0,
  });

  @override
  State<ProfessionalRoleApplicationPage> createState() =>
      _ProfessionalRoleApplicationPageState();
}

class _ProfessionalRoleApplicationPageState
    extends State<ProfessionalRoleApplicationPage> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _fields = {};
  final Map<String, String> _choices = {};
  final List<_EvidenceFile> _evidence = [];
  final List<_EvidenceFile> _venueImages = [];
  final List<String> _existingVenueImagePaths = [];
  bool _saving = false;

  bool get _venue => widget.role == UserRole.venue;
  bool get _coordinator => widget.role == UserRole.coordinator;
  String get _roleKey => widget.role.key;

  @override
  void initState() {
    super.initState();
    final names = _venue
        ? [
            'business_name',
            'business_type',
            'province',
            'city',
            'address',
            'capacity',
            'contact_phone',
            'website',
            'description',
            'amenities',
            'service_tags',
          ]
        : _coordinator
        ? [
            'display_name',
            'bio',
            'specialties',
            'experience_years',
            'service_areas',
            'languages',
            'certifications',
            'portfolio_urls',
          ]
        : [
            'display_name',
            'entity_type',
            'legal_name',
            'registration_number',
            'license_reference',
            'description',
            'experience_years',
            'team_size',
            'service_areas',
            'portfolio_urls',
          ];
    for (final name in names) {
      final initial = widget.initialProfile[name];
      final value = initial is List
          ? initial.join(', ')
          : (initial?.toString() ?? '');
      _fields[name] = TextEditingController(text: value);
    }
    final existingImages = widget.initialProfile['public_image_paths'];
    if (existingImages is List) {
      _existingVenueImagePaths.addAll(existingImages.map((item) => '$item'));
    }
    if (!_venue && !_coordinator) {
      _choices['entity_type'] =
          widget.initialProfile['entity_type']?.toString() ?? 'agency';
    }
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _label(String key) =>
      const {
        'business_name': 'نام کسب‌وکار / مکان',
        'business_type': 'نوع مکان (کافه، رستوران، فضای فرهنگی و...)',
        'province': 'استان',
        'city': 'شهر',
        'address': 'نشانی کامل مکان',
        'capacity': 'ظرفیت پذیرش (نفر)',
        'contact_phone': 'شماره تماس مجموعه',
        'website': 'وب‌سایت یا صفحه معرفی',
        'description': 'توضیحات مجموعه',
        'amenities': 'امکانات مکان (با ویرگول جدا کن)',
        'service_tags': 'خدمات قابل ارائه (با ویرگول جدا کن)',
        'display_name': 'نام حرفه‌ای / نام نمایشی',
        'bio': 'معرفی تخصص و تجربه',
        'specialties': 'تخصص‌ها (با ویرگول جدا کن)',
        'experience_years': 'سابقه فعالیت (سال)',
        'service_areas': 'محدوده فعالیت (با ویرگول جدا کن)',
        'languages': 'زبان‌ها (با ویرگول جدا کن)',
        'certifications': 'گواهی‌ها و مدارک تخصصی (با ویرگول جدا کن)',
        'portfolio_urls': 'پیوند نمونه‌کارها (با ویرگول جدا کن)',
        'entity_type': 'نوع مجموعه',
        'legal_name': 'نام ثبتی مجموعه',
        'registration_number': 'شماره ثبت',
        'license_reference': 'شماره یا مرجع مجوز فعالیت',
        'team_size': 'تعداد اعضای تیم',
      }[key] ??
      key;

  bool _required(String key) => _venue
      ? const {
          'business_name',
          'business_type',
          'city',
          'address',
        }.contains(key)
      : _coordinator
      ? const {'display_name', 'specialties'}.contains(key)
      : const {'display_name'}.contains(key);

  Future<void> _pickEvidence() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
    );
    if (result.isEmpty) return;
    final additions = <_EvidenceFile>[];
    for (final file in result) {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) continue;
      if (bytes.length > 15 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${file.name}: حجم فایل بیشتر از ۱۵ مگابایت است.'),
            ),
          );
        }
        continue;
      }
      final ext = (file.extension ?? '').toLowerCase();
      final mime = switch (ext) {
        'pdf' => 'application/pdf',
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'application/octet-stream',
      };
      additions.add(_EvidenceFile(file.name, bytes, mime));
    }
    if (mounted) setState(() => _evidence.addAll(additions));
  }

  Future<void> _pickVenueImages() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
    );
    if (result.isEmpty) return;
    final additions = <_EvidenceFile>[];
    for (final file in result) {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) continue;
      if (bytes.length > 10 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${file.name}: حجم تصویر بیشتر از ۱۰ مگابایت است.'),
            ),
          );
        }
        continue;
      }
      final ext = (file.extension ?? '').toLowerCase();
      final mime = switch (ext) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'application/octet-stream',
      };
      additions.add(_EvidenceFile(file.name, bytes, mime));
    }
    if (mounted) setState(() => _venueImages.addAll(additions));
  }

  Map<String, dynamic> _profilePayload({List<String>? venueImagePaths}) {
    String value(String key) => _fields[key]?.text.trim() ?? '';
    List<String> list(String key) =>
        value(key)
            .split(',')
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList();
    if (_venue) {
      return {
        'business_name': value('business_name'),
        'business_type': value('business_type'),
        'province': value('province'),
        'city': value('city'),
        'address': value('address'),
        'capacity': value('capacity'),
        'contact_phone': value('contact_phone'),
        'website': value('website'),
        'description': value('description'),
        'amenities': list('amenities'),
        'service_tags': list('service_tags'),
        'public_image_paths': venueImagePaths ?? _existingVenueImagePaths,
      };
    }
    if (_coordinator) {
      return {
        'display_name': value('display_name'),
        'bio': value('bio'),
        'specialties': list('specialties'),
        'experience_years': value('experience_years'),
        'service_areas': list('service_areas'),
        'languages': list('languages'),
        'certifications': list('certifications'),
        'portfolio_urls': list('portfolio_urls'),
      };
    }
    return {
      'display_name': value('display_name'),
      'entity_type': _choices['entity_type'] ?? 'agency',
      'legal_name': value('legal_name'),
      'registration_number': value('registration_number'),
      'license_reference': value('license_reference'),
      'description': value('description'),
      'experience_years': value('experience_years'),
      'team_size': value('team_size').isEmpty ? '1' : value('team_size'),
      'service_areas': list('service_areas'),
      'portfolio_urls': list('portfolio_urls'),
    };
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (_evidence.isEmpty &&
        (widget.existingDocumentCount == 0 ||
            widget.existingRequestId == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('حداقل یک مدرک یا مستند مرتبط بارگذاری کن.'),
        ),
      );
      return;
    }
    if (_venue &&
        _existingVenueImagePaths.isEmpty &&
        _venueImages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('برای معرفی میزبان حداقل یک تصویر واقعی از مکان بارگذاری کن.'),
        ),
      );
      return;
    }
    if (_venue &&
        (_fields['amenities']?.text.trim().isEmpty ?? true) &&
        (_fields['service_tags']?.text.trim().isEmpty ?? true)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('حداقل یک امکان یا خدمت مکان را وارد کن.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final uploadedVenuePaths = <String>[];
    final uploadedEvidencePaths = <String>[];
    final evidenceMetadata = <Map<String, dynamic>>[];
    var rpcAttempted = false;
    try {
      if (_venue) {
        for (final image in _venueImages) {
          final path = await PlatformServices.uploadVenuePublicImage(
            fileName: image.name,
            mimeType: image.mimeType,
            bytes: image.bytes,
          );
          uploadedVenuePaths.add(path);
        }
      }

      for (final file in _evidence) {
        final metadata = await PlatformServices.uploadProfessionalRoleDocumentObject(
          role: _roleKey,
          documentType: _documentType(file.name),
          fileName: file.name,
          mimeType: file.mimeType,
          bytes: file.bytes,
        );
        evidenceMetadata.add(metadata);
        uploadedEvidencePaths.add('${metadata['storage_path']}');
      }

      final profilePayload = _profilePayload(
        venueImagePaths: [..._existingVenueImagePaths, ...uploadedVenuePaths],
      );
      rpcAttempted = true;
      if (widget.existingRequestId == null) {
        await PlatformServices.submitProfessionalRoleApplication(
          role: _roleKey,
          profile: profilePayload,
          documents: evidenceMetadata,
          note: 'درخواست نقش ${widget.role.label}',
        );
      } else {
        await PlatformServices.resubmitProfessionalRoleApplication(
          requestId: widget.existingRequestId!,
          profile: profilePayload,
          documents: evidenceMetadata,
          note: 'اصلاح و ارسال مجدد درخواست نقش ${widget.role.label}',
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.existingRequestId == null
                ? 'درخواست، تصاویر و مدارک ثبت شد و برای بررسی ارسال شد.'
                : 'اصلاحات، تصاویر و مدارک ثبت شد و درخواست دوباره ارسال شد.',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      // Before the RPC starts, uploaded objects cannot be referenced by a
      // committed request and can safely be removed. Once the RPC is attempted,
      // its response may be lost after commit; preserve objects to avoid broken
      // metadata references. Any true orphan can be cleaned up separately.
      if (!rpcAttempted) {
        try {
          await PlatformServices.deleteVenuePublicImages(uploadedVenuePaths);
        } catch (_) {}
        try {
          await PlatformServices.deleteProfessionalRoleDocumentObjects(
            uploadedEvidencePaths,
          );
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('ثبت درخواست کامل نشد: $error')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _documentType(String name) {
    final n = name.toLowerCase();
    if (n.contains('license') || n.contains('مجوز')) return 'license';
    if (n.contains('certificate') || n.contains('گواهی')) return 'certificate';
    if (n.contains('portfolio') || n.contains('نمونه')) return 'portfolio';
    return 'supporting_evidence';
  }

  @override
  Widget build(BuildContext context) {
    final title = 'درخواست ${widget.role.label}';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF20263B),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _venue
                    ? 'برای ثبت کسب‌وکار میزبان، اطلاعات واقعی مکان، نشانی و ویژگی‌های آن را وارد کن. مدارک این بخش محرمانه‌اند و فقط برای بررسی صلاحیت استفاده می‌شوند.'
                    : _coordinator
                    ? 'حوزه تخصص، سابقه و مدارک حرفه‌ای خودت را ثبت کن تا صلاحیت فعالیت به‌عنوان هماهنگ‌کننده یا لیدر بررسی شود.'
                    : 'اطلاعات مجموعه، مجوزها و سوابق برگزاری را ثبت کن. تأیید این نقش مستقل از سایر نقش‌های حساب است.',
                style: const TextStyle(color: Colors.white70, height: 1.8),
              ),
            ),
            const SizedBox(height: 18),
            ..._fields.entries.map((entry) {
              final key = entry.key;
              if (key == 'entity_type') {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DropdownButtonFormField<String>(
                    value: _choices[key],
                    decoration: InputDecoration(labelText: _label(key)),
                    items: const [
                      DropdownMenuItem(
                        value: 'individual',
                        child: Text('شخص حقیقی'),
                      ),
                      DropdownMenuItem(value: 'company', child: Text('شرکت')),
                      DropdownMenuItem(value: 'agency', child: Text('آژانس')),
                      DropdownMenuItem(
                        value: 'nonprofit',
                        child: Text('مؤسسه / مجموعه غیرانتفاعی'),
                      ),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) => setState(() => _choices[key] = v ?? 'agency'),
                  ),
                );
              }
              final multiline = const {
                'address',
                'description',
                'bio',
                'specialties',
                'service_areas',
                'languages',
                'amenities',
                'service_tags',
                'certifications',
                'portfolio_urls',
              }.contains(key);
              final numeric = const {
                'capacity',
                'experience_years',
                'team_size',
              }.contains(key);
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: entry.value,
                  enabled: !_saving,
                  maxLines: multiline ? 3 : 1,
                  keyboardType: numeric
                      ? TextInputType.number
                      : TextInputType.text,
                  decoration: InputDecoration(
                    labelText: _label(key),
                    helperText:
                        const {
                          'specialties',
                          'service_areas',
                          'languages',
                          'amenities',
                          'service_tags',
                          'certifications',
                          'portfolio_urls',
                        }.contains(key)
                        ? 'موارد را با ویرگول جدا کن.'
                        : null,
                  ),
                  validator: (v) {
                    final input = (v ?? '').trim();
                    if (_required(key) && input.isEmpty) {
                      return 'این فیلد الزامی است.';
                    }
                    if (numeric && input.isNotEmpty) {
                      final parsed = int.tryParse(input);
                      if (parsed == null) return 'فقط عدد صحیح وارد کن.';
                      if (key == 'team_size' ? parsed < 1 : parsed < 0) {
                        return key == 'team_size'
                            ? 'تعداد اعضای تیم باید حداقل ۱ باشد.'
                            : 'عدد نمی‌تواند منفی باشد.';
                      }
                    }
                    return null;
                  },
                ),
              );
            }),
            if (_venue) ...[
              const SizedBox(height: 12),
              const Text(
                'تصاویر عمومی مکان',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
              ),
              const SizedBox(height: 5),
              const Text(
                'تصاویر فضای واقعی کافه، رستوران یا محل برگزاری را انتخاب کن. این تصاویر برای معرفی عمومی مکان در نظر گرفته شده‌اند و محرمانه نیستند.',
                style: TextStyle(
                  color: Colors.white60,
                  fontSize: 11,
                  height: 1.7,
                ),
              ),
              if (_existingVenueImagePaths.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Text(
                    'تصاویر قبلی ثبت‌شده: ${_existingVenueImagePaths.length}',
                    style: const TextStyle(color: Colors.white54, fontSize: 10),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickVenueImages,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('افزودن تصاویر مکان'),
              ),
              ..._venueImages.asMap().entries.map(
                (entry) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.image_outlined),
                  title: Text(
                    entry.value.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    onPressed: _saving
                        ? null
                        : () =>
                              setState(() => _venueImages.removeAt(entry.key)),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              'مدارک و مستندات حرفه‌ای',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
            ),
            const SizedBox(height: 5),
            const Text(
              'PDF یا تصویر؛ حداکثر ۱۵ مگابایت برای هر فایل. فایل‌ها در مخزن خصوصی بارگذاری می‌شوند.',
              style: TextStyle(
                color: Colors.white60,
                fontSize: 11,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _saving ? null : _pickEvidence,
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('انتخاب مدارک'),
            ),
            ..._evidence.asMap().entries.map(
              (entry) => ListTile(
                dense: true,
                leading: const Icon(Icons.description_outlined),
                title: Text(
                  entry.value.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() => _evidence.removeAt(entry.key)),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _saving ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: PatoghTheme.orange,
              ),
              child: _saving
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      widget.existingRequestId == null
                          ? 'ثبت و ارسال برای بررسی'
                          : 'ارسال مجدد برای بررسی',
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EvidenceFile {
  final String name;
  final Uint8List bytes;
  final String mimeType;
  const _EvidenceFile(this.name, this.bytes, this.mimeType);
}
