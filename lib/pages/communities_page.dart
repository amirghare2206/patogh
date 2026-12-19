import 'package:flutter/material.dart';
import 'package:patogh/models/community.dart';
import 'package:patogh/pages/chat_room_page.dart';
import 'package:patogh/services/platform_services.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/theme/patogh_theme.dart';

class CommunitiesPage extends StatelessWidget {
  const CommunitiesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: AnimatedBuilder(
        animation: appState,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'گروه‌ها و کانال‌ها',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _createCommunity(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('ساخت'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'همه کاربران می‌توانند گروه یا کانال بسازند و تعامل را بعد از رویداد ادامه دهند.',
              style: TextStyle(color: Color(0xFFC2C9D9), fontSize: 12),
            ),
            const SizedBox(height: 18),
            ...appState.communities.map(
              (community) => Container(
                margin: const EdgeInsets.only(bottom: 12),
                child: Material(
                  color: const Color(0xFF20263B),
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: community.joined
                        ? () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => ChatRoomPage(
                                  roomId: community.id,
                                  title: community.title,
                                  canPost: community.canPost,
                                ),
                              ),
                            );
                          }
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.all(15),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: const Color(0xFF2A314A),
                            child: Icon(
                              community.type == CommunityType.group
                                  ? Icons.groups_rounded
                                  : Icons.campaign_rounded,
                              color: PatoghTheme.orange,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  community.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  community.description,
                                  style: const TextStyle(
                                    color: Color(0xFFC2C9D9),
                                    fontSize: 11,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '${community.members} عضو • ${community.type == CommunityType.group ? 'گروه' : 'کانال'}',
                                  style: const TextStyle(
                                    color: Color(0xFF7F7F7F),
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (community.joined && const {'owner','admin'}.contains(community.memberRole))
                            IconButton(
                              tooltip: 'مدیریت اعضا',
                              onPressed: () => _manageMembers(context, community),
                              icon: const Icon(Icons.manage_accounts_rounded, color: PatoghTheme.orange),
                            ),
                          if (community.memberRole == 'owner')
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 10),
                              child: Text('مالک', style: TextStyle(color: PatoghTheme.orange, fontWeight: FontWeight.w900)),
                            )
                          else
                            TextButton(
                              onPressed: () async {
                                try {
                                  await appState.toggleCommunityMembership(community.id);
                                } catch (error) {
                                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تغییر عضویت انجام نشد: $error')));
                                }
                              },
                              child: Text(community.joined ? 'ترک عضویت' : 'عضویت'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createCommunity(BuildContext context) async {
    final title = TextEditingController();
    final description = TextEditingController();
    var type = CommunityType.group;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          title: const Text('ساخت گروه یا کانال'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'نام'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: description,
                decoration: const InputDecoration(labelText: 'توضیح'),
              ),
              const SizedBox(height: 10),
              SegmentedButton<CommunityType>(
                segments: const [
                  ButtonSegment(
                    value: CommunityType.group,
                    label: Text('گروه'),
                    icon: Icon(Icons.groups_rounded),
                  ),
                  ButtonSegment(
                    value: CommunityType.channel,
                    label: Text('کانال'),
                    icon: Icon(Icons.campaign_rounded),
                  ),
                ],
                selected: {type},
                onSelectionChanged: (value) =>
                    setLocalState(() => type = value.first),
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
                if (title.text.trim().isEmpty) return;
                await appState.createCommunity(
                  title: title.text.trim(),
                  description: description.text.trim(),
                  type: type,
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('ساخت'),
            ),
          ],
        ),
      ),
    );
    title.dispose();
    description.dispose();
  }
  Future<void> _manageMembers(BuildContext context, Community community) async {
    List<Map<String, dynamic>> members;
    try {
      members = await PlatformServices.fetchCommunityMembersV19(community.id);
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('دریافت اعضا انجام نشد: $error')));
      return;
    }
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * .65,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('اعضای ${community.title}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: members.length,
                    itemBuilder: (_, index) {
                      final member = members[index];
                      final targetId = '${member['user_id'] ?? ''}';
                      final targetRole = '${member['member_role'] ?? 'member'}';
                      final isMe = member['is_me'] == true;
                      if (targetId.isEmpty) return const SizedBox.shrink();
                      return ListTile(
                        leading: CircleAvatar(child: Text(targetRole == 'owner' ? 'O' : targetRole == 'admin' ? 'A' : 'M')),
                        title: Text('${member['name'] ?? 'کاربر پاتوق'}'),
                        subtitle: Text(targetRole == 'owner' ? 'مالک' : targetRole == 'admin' ? 'مدیر' : 'عضو'),
                        trailing: isMe || targetRole == 'owner'
                            ? null
                            : PopupMenuButton<String>(
                                onSelected: (action) async {
                                  try {
                                    await PlatformServices.manageCommunityMemberV19(
                                      communityId: community.id,
                                      targetUserId: targetId,
                                      action: action,
                                    );
                                    final refreshed = await PlatformServices.fetchCommunityMembersV19(community.id);
                                    setSheetState(() => members = refreshed);
                                    await appState.refreshSocialV12();
                                  } catch (error) {
                                    if (sheetContext.mounted) ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text('مدیریت عضو انجام نشد: $error')));
                                  }
                                },
                                itemBuilder: (_) => [
                                  if (community.memberRole == 'owner' && targetRole == 'member') const PopupMenuItem(value: 'promote_admin', child: Text('ارتقا به مدیر')),
                                  if (community.memberRole == 'owner' && targetRole == 'admin') const PopupMenuItem(value: 'demote_member', child: Text('تبدیل به عضو')),
                                  if (targetRole == 'member' && (community.memberRole == 'owner' || community.memberRole == 'admin')) const PopupMenuItem(value: 'remove_member', child: Text('حذف از گروه')),
                                ],
                              ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

}
