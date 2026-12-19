import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'content-type': 'application/json',
};

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  try {
    const url = Deno.env.get('SUPABASE_URL')!;
    const anon = Deno.env.get('SUPABASE_ANON_KEY')!;
    const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const auth = req.headers.get('authorization') ?? '';
    const userClient = createClient(url, anon, {
      global: { headers: { Authorization: auth } },
    });
    const { data: { user }, error: authError } = await userClient.auth.getUser();
    if (authError || !user) return response({ error: 'AUTH_REQUIRED' }, 401);

    const { asset_id } = await req.json();
    if (!asset_id) return response({ error: 'ASSET_ID_REQUIRED' }, 400);

    const admin = createClient(url, service);
    const { data: asset, error: assetError } = await admin
      .from('media_assets')
      .select('*')
      .eq('id', asset_id)
      .eq('status', 'approved')
      .maybeSingle();
    if (assetError || !asset) return response({ error: 'NOT_FOUND' }, 404);

    let allowed = asset.owner_id === user.id && asset.scope !== 'memory';

    if (!allowed && asset.scope === 'post') {
      const { data: links } = await admin
        .from('timeline_post_media')
        .select('post_id')
        .eq('media_id', asset.id)
        .limit(1);
      const postId = links?.[0]?.post_id;
      if (postId) allowed = await canViewPostMedia(admin, user.id, postId);
    }

    if (!allowed && asset.scope === 'story') {
      const { data: links } = await admin
        .from('story_media')
        .select('story_id')
        .eq('media_id', asset.id)
        .limit(1);
      const storyId = links?.[0]?.story_id;
      if (storyId) {
        const { data: story } = await admin.from('stories')
          .select('user_id,expires_at,deleted_at,moderation_hidden_at')
          .eq('id', storyId).maybeSingle();
        allowed = !!story && !story.deleted_at && !story.moderation_hidden_at &&
          new Date(story.expires_at).getTime() > Date.now() &&
          !(await isBlocked(admin, user.id, story.user_id));
      }
    }

    if (!allowed && asset.scope === 'community') {
      const { data: links } = await admin
        .from('chat_message_media')
        .select('message_id')
        .eq('media_id', asset.id)
        .limit(1);
      const messageId = links?.[0]?.message_id;
      if (messageId) {
        const { data: message } = await admin.from('chat_messages')
          .select('room_id,user_id,deleted_at,moderation_hidden_at')
          .eq('id', messageId).maybeSingle();
        if (message?.room_id && !message.deleted_at && !message.moderation_hidden_at) {
          allowed = await canAccessRoom(admin, user.id, message.room_id);
          if (allowed && message.user_id) allowed = !(await isBlocked(admin, user.id, message.user_id));
        }
      }
    }

    if (!allowed && asset.scope === 'memory') {
      const { data: memories } = await admin
        .from('event_memories')
        .select('id,author_id,event_id,visibility,moderation_status,retention_until,keep_personal_copy,circle_id')
        .eq('media_asset_id', asset.id)
        .limit(10);
      const adminUser = await isAdmin(admin, user.id);
      for (const memory of memories ?? []) {
        const expired = !!memory.retention_until &&
          new Date(memory.retention_until).getTime() <= Date.now();
        const moderationStatus = String(memory.moderation_status ?? '');
        if (moderationStatus !== 'visible' && memory.author_id !== user.id && !adminUser) {
          continue;
        }
        if (expired && !(memory.author_id === user.id && memory.keep_personal_copy === true)) {
          continue;
        }
        if (memory.author_id === user.id) {
          allowed = true;
          break;
        }
        if (adminUser) {
          allowed = true;
          break;
        }
        if (memory.visibility === 'public_timeline' && memory.moderation_status === 'visible') {
          allowed = !(await isBlocked(admin, user.id, memory.author_id));
          if (allowed) break;
        }
        if (memory.visibility === 'event_members') {
          const { data: event } = await admin
            .from('patogh_events')
            .select('host_id')
            .eq('id', memory.event_id)
            .maybeSingle();
          if (event?.host_id === user.id) {
            allowed = true;
            break;
          }
          const { data: reservation } = await admin
            .from('reservations')
            .select('id')
            .eq('event_id', memory.event_id)
            .eq('user_id', user.id)
            .in('status', ['reserved', 'confirmed'])
            .maybeSingle();
          if (reservation) {
            allowed = true;
            break;
          }
          const { data: invitation } = await admin
            .from('event_invitations')
            .select('id')
            .eq('event_id', memory.event_id)
            .eq('invitee_user_id', user.id)
            .eq('status', 'accepted')
            .maybeSingle();
          if (invitation) {
            allowed = true;
            break;
          }
        }
        if (memory.visibility === 'circle' && memory.circle_id) {
          const { data: membership } = await admin
            .from('circle_members')
            .select('circle_id')
            .eq('circle_id', memory.circle_id)
            .eq('member_user_id', user.id)
            .eq('status', 'accepted')
            .maybeSingle();
          if (membership) {
            allowed = true;
            break;
          }
        }
        const { data: grant } = await admin
          .from('memory_access_grants')
          .select('id')
          .eq('memory_id', memory.id)
          .eq('grantee_user_id', user.id)
          .maybeSingle();
        if (grant) {
          allowed = true;
          break;
        }
      }
    }

    if (!allowed) return response({ error: 'FORBIDDEN' }, 403);

    const { data, error } = await admin.storage
      .from('social-media')
      .createSignedUrl(asset.storage_path, 3600);
    if (error || !data) return response({ error: 'SIGN_FAILED' }, 500);
    return response({ signed_url: data.signedUrl }, 200);
  } catch (e) {
    return response({ error: String(e) }, 500);
  }
});

async function canViewPostMedia(admin: any, userId: string, postId: string) {
  const { data: post } = await admin.from('timeline_posts')
    .select('id,user_id,event_id,deleted_at,moderation_hidden_at')
    .eq('id', postId).maybeSingle();
  if (!post || post.deleted_at || post.moderation_hidden_at) return false;
  if (await isBlocked(admin, userId, post.user_id)) return false;
  if (!post.event_id) return true;

  const { data: event } = await admin.from('patogh_events')
    .select('id,host_id,published,visibility,access_type,event_mode')
    .eq('id', post.event_id).maybeSingle();
  if (!event) return false;
  if (event.published === true && ['public','sponsored'].includes(event.visibility ?? 'public') &&
      ['public','sponsored'].includes(event.access_type ?? 'public') &&
      !['private_family','private','conference'].includes(event.event_mode ?? 'community')) return true;
  if (event.host_id === userId || await canAccessEventRoom(admin, userId, post.event_id)) return true;
  const { data: invitation } = await admin.from('event_invitations')
    .select('id').eq('event_id', post.event_id).eq('invitee_user_id', userId)
    .eq('status','accepted').or('expires_at.is.null,expires_at.gt.' + new Date().toISOString()).maybeSingle();
  return !!invitation;
}

async function hasActiveRole(admin: any, userId: string, role: string) {
  const { data } = await admin.from('user_roles').select('role')
    .eq('user_id', userId).eq('role', role).eq('status','active').maybeSingle();
  return !!data;
}

async function canAccessEventRoom(admin: any, userId: string, eventId: string) {
  if (await isAdmin(admin, userId)) return true;
  const { data: reservation } = await admin.from('reservations').select('id')
    .eq('user_id', userId).eq('event_id', eventId)
    .in('status',['reserved','confirmed']).in('payment_status',['not_required','paid']).maybeSingle();
  if (reservation && await hasActiveRole(admin,userId,'participant')) return true;

  const { data: event } = await admin.from('patogh_events')
    .select('host_id,organizer_id,coordinator_id,venue_id').eq('id',eventId).maybeSingle();
  if (!event) return false;
  if (event.host_id === userId && ((await hasActiveRole(admin,userId,'venue')) || (await hasActiveRole(admin,userId,'organizer')))) return true;
  if (event.organizer_id) {
    const { data: organizer } = await admin.from('organizers').select('owner_id').eq('id',event.organizer_id).maybeSingle();
    if (organizer?.owner_id === userId && await hasActiveRole(admin,userId,'organizer')) return true;
  }
  if (event.coordinator_id) {
    const { data: coordinator } = await admin.from('coordinators').select('user_id').eq('id',event.coordinator_id).maybeSingle();
    if (coordinator?.user_id === userId && await hasActiveRole(admin,userId,'coordinator')) return true;
  }
  if (event.venue_id) {
    const { data: venue } = await admin.from('venues').select('owner_id').eq('id',event.venue_id).maybeSingle();
    if (venue?.owner_id === userId && await hasActiveRole(admin,userId,'venue')) return true;
  }
  const { data: staff } = await admin.from('event_staff').select('id,staff_role')
    .eq('event_id',eventId).eq('user_id',userId).in('staff_role',['manager','coordinator']).maybeSingle();
  return !!staff && await hasActiveRole(admin,userId,'coordinator');
}

async function canAccessRoom(admin: any, userId: string, roomId: string) {
  if (roomId === `support:${userId}`) return true;
  if (roomId.startsWith('dm:')) {
    const conversationId = roomId.slice(3);
    const { data: conversation } = await admin.from('direct_conversations')
      .select('participant_a,participant_b').eq('id',conversationId).maybeSingle();
    if (!conversation || ![conversation.participant_a,conversation.participant_b].includes(userId)) return false;
    if (!(await hasActiveRole(admin,userId,'participant'))) return false;
    const otherId = conversation.participant_a === userId ? conversation.participant_b : conversation.participant_a;
    return !(await isBlocked(admin,userId,otherId));
  }
  if (await canAccessEventRoom(admin,userId,roomId)) return true;
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(roomId)) return false;
  const { data: community } = await admin.from('communities').select('owner_id').eq('id',roomId).maybeSingle();
  if (!community || await isBlocked(admin,userId,community.owner_id)) return false;
  const { data: membership } = await admin.from('community_members').select('user_id')
    .eq('community_id',roomId).eq('user_id',userId).maybeSingle();
  return !!membership;
}

async function isAdmin(admin: any, userId: string) {
  const { data } = await admin
    .from('user_roles')
    .select('role')
    .eq('user_id', userId)
    .eq('role', 'admin')
    .eq('status', 'active')
    .maybeSingle();
  return !!data;
}

async function isBlocked(admin: any, a: string, b: string) {
  const { data } = await admin
    .from('user_blocks')
    .select('blocker_id')
    .or(`and(blocker_id.eq.${a},blocked_id.eq.${b}),and(blocker_id.eq.${b},blocked_id.eq.${a})`)
    .limit(1);
  return !!data?.length;
}

function response(body: unknown, status: number) {
  return new Response(JSON.stringify(body), {
    status,
    headers: corsHeaders,
  });
}
