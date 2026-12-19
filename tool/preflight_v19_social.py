#!/usr/bin/env python3
"""Offline source-integrity checks for Patogh social/comment V19.
This does not replace SQL execution, Flutter analyze, or multi-account Staging QA.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
checks = []

def check(name, condition):
    checks.append((name, bool(condition)))

migration = ROOT / 'backend/supabase/migrations/20261216150000_v19_social_policy_realtime_and_moderation.sql'
source = migration.read_text(encoding='utf-8') if migration.exists() else ''
services = (ROOT / 'lib/services/platform_services.dart').read_text(encoding='utf-8')
state = (ROOT / 'lib/state/app_state.dart').read_text(encoding='utf-8')
timeline = (ROOT / 'lib/pages/timeline_page.dart').read_text(encoding='utf-8')
chat_room = (ROOT / 'lib/pages/chat_room_page.dart').read_text(encoding='utf-8')
chat_page = (ROOT / 'lib/pages/chat_page.dart').read_text(encoding='utf-8')
communities = (ROOT / 'lib/pages/communities_page.dart').read_text(encoding='utf-8')
stories = (ROOT / 'lib/pages/stories_page.dart').read_text(encoding='utf-8')
media_edge = (ROOT / 'backend/supabase/functions/get-media-url/index.ts').read_text(encoding='utf-8')

check('V19 migration exists', bool(source))
check('V19 transaction is closed', source.strip().lower().endswith('commit;'))
check('post visibility checks moderator hide + block', 'moderation_hidden_at is null' in source and 'b.blocked_id=p_user_id' in source)
check('comment and like SELECT are RLS-scoped', 'timeline_comments_read_v19' in source and 'timeline_likes_read_v19' in source)
check('old permissive comment/like/story policies are removed', all(x in source for x in ['drop policy if exists timeline_comments_read on', 'drop policy if exists timeline_like_self on', 'drop policy if exists stories_read_live on']))
check('story and media read policies are present', 'story_media_read_v19' in source and 'stories_read_v19' in source)
check('chat block filtering is shared by history + realtime', 'chat_messages_read_v19' in source and 'list_chat_messages_v12' in source and 'chat_message_media_read_v19' in source)
check('channel can_post is returned by chat room list', "'can_post',r.can_post" in source)
check('community join blocks owner-block relationship', 'COMMUNITY_OWNER_BLOCKED' in source)
check('community owner/admin management RPCs and UI exist', 'manage_community_member_v19' in source and 'list_community_members_v19' in source and '_manageMembers' in communities)
check('reports support comment + event discussion', "'event_discussion'" in source and "p_target_type='comment'" in source)
check('admin moderation hide/restore is audited and surfaced', 'moderate_social_content_v19' in source and "'moderate_social_content'" in source and 'target_hidden' in source and "'event_rating'" in source and "_moderateContent(report, 'restore')" in (ROOT/'lib/pages/admin/admin_moderation_page.dart').read_text(encoding='utf-8'))
check('selected-role post/story RPCs exist', 'create_timeline_post_v19' in source and 'create_story_v19' in source and 'submit_role_review_v19' in source)
check('social pulse trigger covers hidden-content refresh', "'social'" in source and 'trg_sync_pulse_social_v19_' in source)
check('Realtime publication includes all social tables', all(f'add table public.{t}' in source for t in ['timeline_posts','timeline_comments','timeline_likes','stories','story_media','communities','community_members','chat_messages','chat_message_media']))
check('Flutter uses V19 post/story and V18 chat/comment RPCs', all(x in services for x in ['create_timeline_post_v19','create_story_v19','send_chat_message_v18','add_timeline_comment_v18']))
check('Flutter no longer directly inserts protected social records', not re.search(r"\.from\('(timeline_posts|stories|communities|community_members|chat_messages|timeline_comments|timeline_post_media|story_media|chat_message_media)'\)\s*\n?\s*\.insert", services))
check('post media uploaded before atomic create RPC', 'mediaIds: uploadedMedia.map((item) => item.id)' in state)
check('story and chat media use atomic RPC media_ids', state.count('mediaIds: uploadedMedia.map((item) => item.id)') >= 3)
check('comments support reply/edit/delete/report in UI', all(x in timeline for x in ['parentCommentId: replyingToCommentId','editTimelineComment','deleteTimelineComment',"targetType: 'comment'",'پاسخ به دیدگاه']))
check('post owner has edit/delete actions', 'editTimelinePost' in timeline and 'deleteTimelinePost' in timeline)
check('chat channel read-only state is enforced in UI', 'widget.canPost' in chat_room and "canPost: room['can_post']" in chat_page)
check('community room passes canPost policy', 'canPost: community.canPost' in communities)
check('coordinator story creation is exposed', 'appState.role == UserRole.coordinator' in stories)
check('media signed URL checks post/story/chat moderation and blocks', all(x in media_edge for x in ['canViewPostMedia','moderation_hidden_at','canAccessEventRoom','isBlocked(admin, user.id, message.user_id)']))

# Cheap delimiter integrity: strip SQL comments and single-quoted strings before counting.
clean = re.sub(r'--[^\n]*', '', source)
clean = re.sub(r"'(?:''|[^'])*'", "''", clean)
check('SQL dollar-quote delimiters balanced', clean.count('$$') % 2 == 0)
check('SQL parentheses balanced', clean.count('(') == clean.count(')'))

failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(('PASS' if ok else 'FAIL') + ' ' + name)
print(f'RESULT: {len(checks)-len(failed)}/{len(checks)} PASS')
if failed:
    sys.exit(1)
