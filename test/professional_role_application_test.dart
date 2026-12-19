import 'package:flutter_test/flutter_test.dart';
import 'package:patogh/models/professional_role_application.dart';
import 'package:patogh/models/user_role.dart';

void main() {
  group('ProfessionalRoleApplicationDraft', () {
    test(
      'keeps role and public profile payload separate from evidence files',
      () {
        const draft = ProfessionalRoleApplicationDraft(
          role: UserRole.venue,
          note: 'درخواست بررسی میزبان',
          profile: {
            'business_type': 'cafe',
            'business_name': 'کافه نمونه',
            'city': 'مشهد',
            'address': 'نشانی نمونه',
            'amenities': ['wifi'],
          },
        );

        final params = draft.toRpcParams(
          documents: const [
            {
              'document_type': 'license',
              'storage_path': 'user-id/venue/license.pdf',
              'file_name': 'license.pdf',
              'mime_type': 'application/pdf',
              'byte_size': 1200,
            },
          ],
        );
        expect(params['p_role'], 'venue');
        expect(params['p_note'], 'درخواست بررسی میزبان');
        expect(params['p_profile'], contains('business_name'));
        expect(params['p_documents'], hasLength(1));
      },
    );
  });


  test('serializes evidence metadata for the transactional RPC', () {
    const document = ProfessionalRoleDocument(
      id: 'document-id',
      role: UserRole.coordinator,
      documentType: 'certificate',
      storagePath: 'user-id/coordinator/certificate.pdf',
      fileName: 'certificate.pdf',
      mimeType: 'application/pdf',
      byteSize: 1200,
    );

    expect(document.toRpcDocumentJson(), {
      'document_type': 'certificate',
      'storage_path': 'user-id/coordinator/certificate.pdf',
      'file_name': 'certificate.pdf',
      'mime_type': 'application/pdf',
      'byte_size': 1200,
    });
  });

  group('RoleApplicationStatusX', () {
    test('round trips needs_changes state', () {
      expect(
        RoleApplicationStatusX.fromKey('needs_changes'),
        RoleApplicationStatus.needsChanges,
      );
      expect(RoleApplicationStatus.needsChanges.key, 'needs_changes');
    });

    test('allows resubmission only after a change request', () {
      expect(RoleApplicationStatus.needsChanges.canResubmit, isTrue);
      expect(RoleApplicationStatus.pending.canResubmit, isFalse);
      expect(RoleApplicationStatus.approved.canResubmit, isFalse);
    });

    test('allows withdrawal only while the request is open', () {
      expect(RoleApplicationStatus.pending.canWithdraw, isTrue);
      expect(RoleApplicationStatus.needsChanges.canWithdraw, isTrue);
      expect(RoleApplicationStatus.approved.canWithdraw, isFalse);
      expect(RoleApplicationStatus.rejected.canWithdraw, isFalse);
      expect(RoleApplicationStatus.withdrawn.canWithdraw, isFalse);
    });

    test('labels all server lifecycle states', () {
      expect(RoleApplicationStatus.pending.label, 'در انتظار بررسی');
      expect(RoleApplicationStatus.needsChanges.label, 'نیازمند اصلاح مدارک');
      expect(RoleApplicationStatus.approved.label, 'تأیید و فعال‌شده');
      expect(RoleApplicationStatus.rejected.label, 'رد شده');
      expect(RoleApplicationStatus.withdrawn.label, 'انصراف داده‌شده');
    });
  });
}
