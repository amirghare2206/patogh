#!/usr/bin/env python3
"""Offline source checks for private one-to-one messaging V20."""
from pathlib import Path
import sys
root=Path(__file__).resolve().parents[1]
sql=(root/'backend/supabase/migrations/20261216160000_v20_private_direct_messaging.sql').read_text(encoding='utf-8')
edge=(root/'backend/supabase/functions/get-media-url/index.ts').read_text(encoding='utf-8')
profile=(root/'lib/pages/professional_public_profile_page.dart').read_text(encoding='utf-8')
service=(root/'lib/services/platform_services.dart').read_text(encoding='utf-8')
checks={
 'RPC-only direct conversation table':'revoke all on public.direct_conversations' in sql,
 'ordered participant pair and uniqueness':'unique(participant_a,participant_b)' in sql and 'check(participant_a<participant_b)' in sql,
 'open conversation validates active users and blocks':'ACTIVE_ACCOUNT_REQUIRED' in sql and 'DIRECT_MESSAGE_BLOCKED' in sql,
 'room authorization includes direct conversation':'dm:' in sql and 'direct_conversations' in sql,
 'admins cannot read private DMs':'Direct messages are strictly participant-only' in sql and "p_room_id not like 'dm:%'" in sql,
 'chat room list returns direct rooms':"'direct'::text" in sql,
 'direct room changes trigger social refresh':'trg_sync_pulse_social_v20_direct_conversations' in sql,
 'media URL helper checks direct room membership':"roomId.startsWith('dm:')" in edge,
 'profile has private message action':'ارسال پیام خصوصی' in profile and 'openDirectConversationV20' in profile,
 'service invokes open direct conversation RPC':'open_direct_conversation_v20' in service,
 'direct message notification and in-app route exist':'notify_direct_message_v20' in sql and 'direct_message' in (root/'lib/pages/notifications_page.dart').read_text(encoding='utf-8'),
 'block and unblock lifecycle is surfaced':'block_user_v20' in sql and 'unblock_user_v20' in sql and 'BlockedUsersPage' in (root/'lib/pages/blocked_users_page.dart').read_text(encoding='utf-8') and 'unblockUser' in (root/'lib/state/app_state.dart').read_text(encoding='utf-8'),
}
for name,ok in checks.items(): print(('PASS' if ok else 'FAIL')+' '+name)
print(f'RESULT: {sum(checks.values())}/{len(checks)} PASS')
if not all(checks.values()): sys.exit(1)
