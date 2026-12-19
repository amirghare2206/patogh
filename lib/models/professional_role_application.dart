import 'package:patogh/models/user_role.dart';

enum RoleApplicationStatus {
  pending,
  needsChanges,
  approved,
  rejected,
  withdrawn,
}

extension RoleApplicationStatusX on RoleApplicationStatus {
  String get key => switch (this) {
    RoleApplicationStatus.pending => 'pending',
    RoleApplicationStatus.needsChanges => 'needs_changes',
    RoleApplicationStatus.approved => 'approved',
    RoleApplicationStatus.rejected => 'rejected',
    RoleApplicationStatus.withdrawn => 'withdrawn',
  };

  static RoleApplicationStatus fromKey(String? value) => switch (value) {
    'needs_changes' => RoleApplicationStatus.needsChanges,
    'approved' => RoleApplicationStatus.approved,
    'rejected' => RoleApplicationStatus.rejected,
    'withdrawn' => RoleApplicationStatus.withdrawn,
    _ => RoleApplicationStatus.pending,
  };

  String get label => switch (this) {
    RoleApplicationStatus.pending => 'در انتظار بررسی',
    RoleApplicationStatus.needsChanges => 'نیازمند اصلاح مدارک',
    RoleApplicationStatus.approved => 'تأیید و فعال‌شده',
    RoleApplicationStatus.rejected => 'رد شده',
    RoleApplicationStatus.withdrawn => 'انصراف داده‌شده',
  };

  bool get canResubmit => this == RoleApplicationStatus.needsChanges;
  bool get canWithdraw =>
      this == RoleApplicationStatus.pending ||
      this == RoleApplicationStatus.needsChanges;
  bool get isFinal =>
      this == RoleApplicationStatus.approved ||
      this == RoleApplicationStatus.rejected ||
      this == RoleApplicationStatus.withdrawn;
}

/// A role-specific application. The public profile and private evidence are
/// deliberately represented separately so private documents are never
/// embedded in public profile JSON.
class ProfessionalRoleApplicationDraft {
  final UserRole role;
  final String note;
  final Map<String, dynamic> profile;

  const ProfessionalRoleApplicationDraft({
    required this.role,
    required this.profile,
    this.note = '',
  }) : assert(role != UserRole.participant && role != UserRole.admin);

  Map<String, dynamic> toRpcParams({
    List<Map<String, dynamic>> documents = const [],
  }) => {
    'p_role': role.key,
    'p_note': note.trim(),
    'p_profile': profile,
    'p_documents': documents,
  };
}

class ProfessionalRoleDocument {
  final String id;
  final UserRole role;
  final String documentType;
  final String storagePath;
  final String fileName;
  final String mimeType;
  final int byteSize;
  final String? sha256;

  const ProfessionalRoleDocument({
    required this.id,
    required this.role,
    required this.documentType,
    required this.storagePath,
    required this.fileName,
    required this.mimeType,
    required this.byteSize,
    this.sha256,
  });

  Map<String, dynamic> toRpcDocumentJson() => {
    'document_type': documentType,
    'storage_path': storagePath,
    'file_name': fileName,
    'mime_type': mimeType,
    'byte_size': byteSize,
  };
}
