-- Patogh V14 Batch 4 / Stage 8: server-authoritative Chess and Backgammon.
-- Chess: legal movement, check, checkmate, stalemate, castling, en-passant,
-- promotion, threefold repetition and 50-move draw.
-- Backgammon: standard 15-checker setup, bar entry, hits, legal bearing-off,
-- dice/doubles and maximum-dice enforcement. Doubling cube/match scoring are
-- deliberately not represented as enabled features in this tranche.
begin;

-- ---------------------------------------------------------------------------
-- Chess primitives. Board is JSONB object keyed by a1..h8; uppercase is white.
-- Seat 1 is white, seat 2 is black.
-- ---------------------------------------------------------------------------
create or replace function public.v14_chess_square(p_file integer,p_rank integer)
returns text language sql immutable set search_path=pg_catalog,public as $$
  select case when p_file between 0 and 7 and p_rank between 0 and 7
    then chr(97+p_file)||((p_rank+1)::text) else null end;
$$;

create or replace function public.v14_chess_piece_at(p_board jsonb,p_file integer,p_rank integer)
returns text language sql immutable set search_path=pg_catalog,public as $$
  select coalesce(p_board->>public.v14_chess_square(p_file,p_rank),'');
$$;

create or replace function public.v14_chess_is_attacked(
  p_board jsonb,p_file integer,p_rank integer,p_by_white boolean
) returns boolean
language plpgsql immutable set search_path=pg_catalog,public as $$
declare
  v_piece text;
  v_file integer;
  v_rank integer;
  v_df integer;
  v_dr integer;
  v_i integer;
  v_night_f integer[] := array[1,2,2,1,-1,-2,-2,-1];
  v_night_r integer[] := array[2,1,-1,-2,-2,-1,1,2];
  v_dirs_f integer[] := array[1,1,-1,-1,1,-1,0,0];
  v_dirs_r integer[] := array[1,-1,1,-1,0,0,1,-1];
  v_expected text;
begin
  -- Pawn attacks.
  if p_by_white then
    if public.v14_chess_piece_at(p_board,p_file-1,p_rank-1)='P'
       or public.v14_chess_piece_at(p_board,p_file+1,p_rank-1)='P' then return true; end if;
    v_expected := 'K';
  else
    if public.v14_chess_piece_at(p_board,p_file-1,p_rank+1)='p'
       or public.v14_chess_piece_at(p_board,p_file+1,p_rank+1)='p' then return true; end if;
    v_expected := 'k';
  end if;
  -- Knights.
  for v_i in 1..8 loop
    v_piece := public.v14_chess_piece_at(p_board,p_file+v_night_f[v_i],p_rank+v_night_r[v_i]);
    if (p_by_white and v_piece='N') or (not p_by_white and v_piece='n') then return true; end if;
  end loop;
  -- Adjacent king.
  for v_df in -1..1 loop
    for v_dr in -1..1 loop
      if v_df<>0 or v_dr<>0 then
        if public.v14_chess_piece_at(p_board,p_file+v_df,p_rank+v_dr)=v_expected then return true; end if;
      end if;
    end loop;
  end loop;
  -- Bishop/queen diagonals and rook/queen orthogonals.
  for v_i in 1..8 loop
    v_file := p_file+v_dirs_f[v_i];
    v_rank := p_rank+v_dirs_r[v_i];
    while v_file between 0 and 7 and v_rank between 0 and 7 loop
      v_piece := public.v14_chess_piece_at(p_board,v_file,v_rank);
      if v_piece<>'' then
        if p_by_white then
          if v_i<=4 and v_piece in ('B','Q') then return true; end if;
          if v_i>4 and v_piece in ('R','Q') then return true; end if;
        else
          if v_i<=4 and v_piece in ('b','q') then return true; end if;
          if v_i>4 and v_piece in ('r','q') then return true; end if;
        end if;
        exit;
      end if;
      v_file := v_file+v_dirs_f[v_i];
      v_rank := v_rank+v_dirs_r[v_i];
    end loop;
  end loop;
  return false;
end;
$$;

create or replace function public.v14_chess_in_check(p_board jsonb,p_white boolean)
returns boolean
language plpgsql immutable set search_path=pg_catalog,public as $$
declare v_square text; v_file integer; v_rank integer;
begin
  select key into v_square from jsonb_each_text(p_board)
  where value=case when p_white then 'K' else 'k' end limit 1;
  if v_square is null then return true; end if;
  v_file:=ascii(substr(v_square,1,1))-97;
  v_rank:=substr(v_square,2,1)::integer-1;
  return public.v14_chess_is_attacked(p_board,v_file,v_rank,not p_white);
end;
$$;

create or replace function public.v14_chess_try_move(
  p_state jsonb,p_from text,p_to text,p_promotion text,p_color text
) returns jsonb
language plpgsql immutable set search_path=pg_catalog,public as $$
declare
  v_board jsonb:=p_state->'board';
  v_from text:=lower(trim(coalesce(p_from,'')));
  v_to text:=lower(trim(coalesce(p_to,'')));
  v_piece text; v_target text; v_type text; v_promo text;
  v_ff integer; v_fr integer; v_tf integer; v_tr integer;
  v_df integer; v_dr integer; v_dir integer; v_start integer; v_last integer;
  v_mid text; v_ep text; v_ep_capture text; v_castling text;
  v_step_f integer; v_step_r integer; v_steps integer; v_i integer;
  v_new_piece text; v_rook_from text; v_rook_to text;
  v_white boolean := p_color='white';
  v_captured text;
begin
  if p_color not in ('white','black') then return jsonb_build_object('ok',false,'reason','invalid_color'); end if;
  if v_from !~ '^[a-h][1-8]$' or v_to !~ '^[a-h][1-8]$' or v_from=v_to then
    return jsonb_build_object('ok',false,'reason','invalid_square');
  end if;
  v_ff:=ascii(substr(v_from,1,1))-97; v_fr:=substr(v_from,2,1)::integer-1;
  v_tf:=ascii(substr(v_to,1,1))-97; v_tr:=substr(v_to,2,1)::integer-1;
  v_df:=v_tf-v_ff; v_dr:=v_tr-v_fr;
  v_piece:=coalesce(v_board->>v_from,''); v_target:=coalesce(v_board->>v_to,'');
  if v_piece='' then return jsonb_build_object('ok',false,'reason','empty_source'); end if;
  if (v_white and v_piece !~ '^[A-Z]$') or (not v_white and v_piece !~ '^[a-z]$') then
    return jsonb_build_object('ok',false,'reason','wrong_piece_color');
  end if;
  if v_target<>'' and ((v_target=upper(v_target))=v_white) then
    return jsonb_build_object('ok',false,'reason','own_piece_on_target');
  end if;
  if upper(v_target)='K' then return jsonb_build_object('ok',false,'reason','king_capture_forbidden'); end if;
  v_type:=upper(v_piece); v_ep:=nullif(p_state->>'en_passant','');
  v_castling:=coalesce(p_state->>'castling',''); v_captured:=v_target;
  v_ep_capture:=null; v_rook_from:=null; v_rook_to:=null;

  if v_type='P' then
    v_dir:=case when v_white then 1 else -1 end;
    v_start:=case when v_white then 1 else 6 end;
    v_last:=case when v_white then 7 else 0 end;
    if v_df=0 and v_dr=v_dir and v_target='' then
      null;
    elsif v_df=0 and v_dr=2*v_dir and v_fr=v_start and v_target='' then
      v_mid:=public.v14_chess_square(v_ff,v_fr+v_dir);
      if coalesce(v_board->>v_mid,'')<>'' then return jsonb_build_object('ok',false,'reason','pawn_path_blocked'); end if;
    elsif abs(v_df)=1 and v_dr=v_dir and v_target<>'' then
      null;
    elsif abs(v_df)=1 and v_dr=v_dir and v_to=v_ep and v_target='' then
      v_ep_capture:=public.v14_chess_square(v_tf,v_fr);
      if coalesce(v_board->>v_ep_capture,'')<>case when v_white then 'p' else 'P' end then
        return jsonb_build_object('ok',false,'reason','invalid_en_passant');
      end if;
      v_captured:=coalesce(v_board->>v_ep_capture,'');
    else
      return jsonb_build_object('ok',false,'reason','illegal_pawn_move');
    end if;
    if v_tr=v_last then
      v_promo:=lower(coalesce(nullif(p_promotion,''),'q'));
      if v_promo not in ('q','r','b','n') then return jsonb_build_object('ok',false,'reason','invalid_promotion'); end if;
      v_new_piece:=case when v_white then upper(v_promo) else lower(v_promo) end;
    else
      if coalesce(p_promotion,'')<>'' then return jsonb_build_object('ok',false,'reason','promotion_not_allowed'); end if;
      v_new_piece:=v_piece;
    end if;
  elsif v_type='N' then
    if not ((abs(v_df)=1 and abs(v_dr)=2) or (abs(v_df)=2 and abs(v_dr)=1)) then
      return jsonb_build_object('ok',false,'reason','illegal_knight_move');
    end if;
    v_new_piece:=v_piece;
  elsif v_type in ('B','R','Q') then
    if v_type='B' and abs(v_df)<>abs(v_dr) then return jsonb_build_object('ok',false,'reason','illegal_bishop_move'); end if;
    if v_type='R' and not (v_df=0 or v_dr=0) then return jsonb_build_object('ok',false,'reason','illegal_rook_move'); end if;
    if v_type='Q' and not (abs(v_df)=abs(v_dr) or v_df=0 or v_dr=0) then return jsonb_build_object('ok',false,'reason','illegal_queen_move'); end if;
    v_step_f:=case when v_df=0 then 0 when v_df>0 then 1 else -1 end;
    v_step_r:=case when v_dr=0 then 0 when v_dr>0 then 1 else -1 end;
    v_steps:=greatest(abs(v_df),abs(v_dr));
    for v_i in 1..greatest(v_steps-1,0) loop
      if coalesce(v_board->>public.v14_chess_square(v_ff+v_step_f*v_i,v_fr+v_step_r*v_i),'')<>'' then
        return jsonb_build_object('ok',false,'reason','piece_path_blocked');
      end if;
    end loop;
    v_new_piece:=v_piece;
  elsif v_type='K' then
    if abs(v_df)=2 and v_dr=0 then
      if v_white and v_from='e1' and v_to='g1' and position('K' in v_castling)>0 then
        if coalesce(v_board->>'f1','')<>'' or coalesce(v_board->>'g1','')<>'' or coalesce(v_board->>'h1','')<>'R'
          or public.v14_chess_is_attacked(v_board,4,0,false)
          or public.v14_chess_is_attacked(v_board,5,0,false)
          or public.v14_chess_is_attacked(v_board,6,0,false) then
          return jsonb_build_object('ok',false,'reason','illegal_castling'); end if;
        v_rook_from:='h1'; v_rook_to:='f1';
      elsif v_white and v_from='e1' and v_to='c1' and position('Q' in v_castling)>0 then
        if coalesce(v_board->>'d1','')<>'' or coalesce(v_board->>'c1','')<>'' or coalesce(v_board->>'b1','')<>'' or coalesce(v_board->>'a1','')<>'R'
          or public.v14_chess_is_attacked(v_board,4,0,false)
          or public.v14_chess_is_attacked(v_board,3,0,false)
          or public.v14_chess_is_attacked(v_board,2,0,false) then
          return jsonb_build_object('ok',false,'reason','illegal_castling'); end if;
        v_rook_from:='a1'; v_rook_to:='d1';
      elsif not v_white and v_from='e8' and v_to='g8' and position('k' in v_castling)>0 then
        if coalesce(v_board->>'f8','')<>'' or coalesce(v_board->>'g8','')<>'' or coalesce(v_board->>'h8','')<>'r'
          or public.v14_chess_is_attacked(v_board,4,7,true)
          or public.v14_chess_is_attacked(v_board,5,7,true)
          or public.v14_chess_is_attacked(v_board,6,7,true) then
          return jsonb_build_object('ok',false,'reason','illegal_castling'); end if;
        v_rook_from:='h8'; v_rook_to:='f8';
      elsif not v_white and v_from='e8' and v_to='c8' and position('q' in v_castling)>0 then
        if coalesce(v_board->>'d8','')<>'' or coalesce(v_board->>'c8','')<>'' or coalesce(v_board->>'b8','')<>'' or coalesce(v_board->>'a8','')<>'r'
          or public.v14_chess_is_attacked(v_board,4,7,true)
          or public.v14_chess_is_attacked(v_board,3,7,true)
          or public.v14_chess_is_attacked(v_board,2,7,true) then
          return jsonb_build_object('ok',false,'reason','illegal_castling'); end if;
        v_rook_from:='a8'; v_rook_to:='d8';
      else
        return jsonb_build_object('ok',false,'reason','castling_right_missing');
      end if;
    elsif greatest(abs(v_df),abs(v_dr))<>1 then
      return jsonb_build_object('ok',false,'reason','illegal_king_move');
    end if;
    v_new_piece:=v_piece;
  else
    return jsonb_build_object('ok',false,'reason','unknown_piece');
  end if;

  v_board:=v_board-v_from;
  if v_ep_capture is not null then v_board:=v_board-v_ep_capture; end if;
  if v_rook_from is not null then
    v_board:=v_board-v_rook_from;
    v_board:=jsonb_set(v_board,array[v_rook_to],to_jsonb(case when v_white then 'R' else 'r' end),true);
  end if;
  v_board:=jsonb_set(v_board,array[v_to],to_jsonb(v_new_piece),true);

  if public.v14_chess_in_check(v_board,v_white) then
    return jsonb_build_object('ok',false,'reason','king_would_be_in_check');
  end if;
  if v_type='K' then
    if v_white then v_castling:=replace(replace(v_castling,'K',''),'Q','');
    else v_castling:=replace(replace(v_castling,'k',''),'q',''); end if;
  end if;
  if v_from='a1' or v_to='a1' then v_castling:=replace(v_castling,'Q',''); end if;
  if v_from='h1' or v_to='h1' then v_castling:=replace(v_castling,'K',''); end if;
  if v_from='a8' or v_to='a8' then v_castling:=replace(v_castling,'q',''); end if;
  if v_from='h8' or v_to='h8' then v_castling:=replace(v_castling,'k',''); end if;
  v_ep:=null;
  if v_type='P' and abs(v_dr)=2 then
    v_ep:=public.v14_chess_square(v_ff,v_fr+v_dir);
  end if;
  return jsonb_build_object('ok',true,'board',v_board,'castling',v_castling,
    'en_passant',v_ep,'captured',v_captured,'piece',v_piece,'promotion',case when v_new_piece<>v_piece then v_new_piece else null end,
    'from',v_from,'to',v_to);
end;
$$;

create or replace function public.v14_chess_has_legal_move(p_state jsonb,p_color text)
returns boolean language plpgsql immutable set search_path=pg_catalog,public as $$
declare v_rec record; v_f integer; v_r integer; v_result jsonb; v_white boolean:=p_color='white';
begin
  for v_rec in select key,value from jsonb_each_text(p_state->'board') loop
    if (v_white and v_rec.value !~ '^[A-Z]$') or (not v_white and v_rec.value !~ '^[a-z]$') then continue; end if;
    for v_f in 0..7 loop
      for v_r in 0..7 loop
        v_result:=public.v14_chess_try_move(p_state,v_rec.key,public.v14_chess_square(v_f,v_r),case when upper(v_rec.value)='P' and ((p_color='white' and v_r=7) or (p_color='black' and v_r=0)) then 'q' else null end,p_color);
        if v_result->>'ok'='true' then return true; end if;
      end loop;
    end loop;
  end loop;
  return false;
end;
$$;

create or replace function public.v14_chess_insufficient_material(p_board jsonb)
returns boolean language plpgsql immutable set search_path=pg_catalog,public as $$
declare v_count integer; v_minor_count integer; v_all_bishops boolean; v_color_count integer;
begin
  select count(*) filter(where upper(value)<>'K'),
         count(*) filter(where upper(value) in ('B','N')),
         coalesce(bool_and(upper(value)='B'),true)
  into v_count,v_minor_count,v_all_bishops
  from jsonb_each_text(p_board) where upper(value)<>'K';
  if v_count=0 then return true; end if;
  if v_count=1 and v_minor_count=1 then return true; end if;
  if v_count>0 and v_all_bishops then
    select count(distinct ((ascii(substr(key,1,1))-97)+(substr(key,2,1)::integer-1))%2)
      into v_color_count from jsonb_each_text(p_board) where upper(value)='B';
    if v_color_count<=1 then return true; end if;
  end if;
  return false;
end;
$$;

-- ---------------------------------------------------------------------------
-- Backgammon primitives. Point 1..24; seat 1 moves 24 -> 1 (positive pieces),
-- seat 2 moves 1 -> 24 (negative pieces). from=0 means enter from the bar.
-- ---------------------------------------------------------------------------
create or replace function public.v14_backgammon_apply_move(
  p_board jsonb,p_bar jsonb,p_off jsonb,p_seat integer,p_from integer,p_die integer
) returns jsonb
language plpgsql immutable set search_path=pg_catalog,public as $$
declare
  v_board jsonb:=p_board; v_bar jsonb:=p_bar; v_off jsonb:=p_off;
  v_sign integer:=case when p_seat=1 then 1 else -1 end;
  v_opp integer:=case when p_seat=1 then 2 else 1 end;
  v_target integer; v_source integer; v_dest integer; v_hit boolean:=false;
  v_own_bar integer; v_source_count integer; v_dest_count integer;
  v_outside integer; v_farther integer; v_distance integer;
begin
  if p_seat not in (1,2) or p_from not between 0 and 24 or p_die not between 1 and 6
    or jsonb_array_length(p_board)<>24 or jsonb_array_length(p_bar)<>2 or jsonb_array_length(p_off)<>2 then
    return jsonb_build_object('ok',false,'reason','invalid_move_input');
  end if;
  v_own_bar:=coalesce((v_bar->>(p_seat-1))::integer,0);
  if p_from<>0 and v_own_bar>0 then return jsonb_build_object('ok',false,'reason','bar_must_enter_first'); end if;
  if p_from=0 then
    if v_own_bar<=0 then return jsonb_build_object('ok',false,'reason','no_checker_on_bar'); end if;
    v_target:=case when p_seat=1 then 25-p_die else p_die end;
  else
    v_source:=p_from-1;
    v_source_count:=coalesce((v_board->>v_source)::integer,0);
    if v_source_count*v_sign<=0 then return jsonb_build_object('ok',false,'reason','no_own_checker_on_point'); end if;
    v_target:=case when p_seat=1 then p_from-p_die else p_from+p_die end;
  end if;

  if v_target<1 or v_target>24 then
    if p_from=0 or v_own_bar>0 then return jsonb_build_object('ok',false,'reason','bar_must_enter_first'); end if;
    if p_seat=1 then
      select count(*) into v_outside from jsonb_array_elements_text(v_board) with ordinality b(value,ord)
        where b.ord>6 and b.value::integer>0;
      if v_outside>0 then return jsonb_build_object('ok',false,'reason','not_all_checkers_in_home'); end if;
      v_distance:=p_from;
      if p_die<v_distance then return jsonb_build_object('ok',false,'reason','die_too_small_to_bear_off'); end if;
      if p_die>v_distance then
        select count(*) into v_farther from jsonb_array_elements_text(v_board) with ordinality b(value,ord)
          where b.ord>p_from and b.ord<=6 and b.value::integer>0;
        if v_farther>0 then return jsonb_build_object('ok',false,'reason','overshoot_not_allowed'); end if;
      end if;
    else
      select count(*) into v_outside from jsonb_array_elements_text(v_board) with ordinality b(value,ord)
        where b.ord<19 and b.value::integer<0;
      if v_outside>0 then return jsonb_build_object('ok',false,'reason','not_all_checkers_in_home'); end if;
      v_distance:=25-p_from;
      if p_die<v_distance then return jsonb_build_object('ok',false,'reason','die_too_small_to_bear_off'); end if;
      if p_die>v_distance then
        select count(*) into v_farther from jsonb_array_elements_text(v_board) with ordinality b(value,ord)
          where b.ord>=19 and b.ord<p_from and b.value::integer<0;
        if v_farther>0 then return jsonb_build_object('ok',false,'reason','overshoot_not_allowed'); end if;
      end if;
    end if;
    v_off:=jsonb_set(v_off,array[(p_seat-1)::text],to_jsonb(coalesce((v_off->>(p_seat-1))::integer,0)+1),false);
    v_board:=jsonb_set(v_board,array[(p_from-1)::text],to_jsonb(v_source_count-v_sign),false);
    return jsonb_build_object('ok',true,'board',v_board,'bar',v_bar,'off',v_off,'to',0,'hit',false);
  end if;

  v_dest:=v_target-1;
  v_dest_count:=coalesce((v_board->>v_dest)::integer,0);
  if v_dest_count*v_sign<=-2 then return jsonb_build_object('ok',false,'reason','point_blocked'); end if;
  if abs(v_dest_count)=1 and v_dest_count*v_sign<0 then
    v_hit:=true;
    v_dest_count:=0;
    v_board:=jsonb_set(v_board,array[v_dest::text],to_jsonb(0),false);
    v_bar:=jsonb_set(v_bar,array[(v_opp-1)::text],to_jsonb(coalesce((v_bar->>(v_opp-1))::integer,0)+1),false);
  end if;
  if p_from=0 then
    v_bar:=jsonb_set(v_bar,array[(p_seat-1)::text],to_jsonb(v_own_bar-1),false);
  else
    v_board:=jsonb_set(v_board,array[(p_from-1)::text],to_jsonb(v_source_count-v_sign),false);
  end if;
  v_board:=jsonb_set(v_board,array[v_dest::text],to_jsonb(v_dest_count+v_sign),false);
  return jsonb_build_object('ok',true,'board',v_board,'bar',v_bar,'off',v_off,'to',v_target,'hit',v_hit);
end;
$$;

create or replace function public.v14_backgammon_max_plays(
  p_board jsonb,p_bar jsonb,p_off jsonb,p_seat integer,p_dice jsonb
) returns integer
language plpgsql immutable set search_path=pg_catalog,public as $$
declare
  v_die integer; v_from integer; v_move jsonb; v_rest jsonb;
  v_value text; v_removed boolean; v_best integer:=0; v_candidate integer;
begin
  if p_dice is null or jsonb_array_length(p_dice)=0 then return 0; end if;
  for v_die in select distinct value::integer from jsonb_array_elements_text(p_dice) loop
    for v_from in
      select 0 where coalesce((p_bar->>(p_seat-1))::integer,0)>0
      union all
      select b.ord::integer
      from jsonb_array_elements_text(p_board) with ordinality b(value,ord)
      where b.value::integer * case when p_seat=1 then 1 else -1 end > 0
        and coalesce((p_bar->>(p_seat-1))::integer,0)=0
    loop
      v_move:=public.v14_backgammon_apply_move(p_board,p_bar,p_off,p_seat,v_from,v_die);
      if v_move->>'ok'<>'true' then continue; end if;
      v_rest:='[]'::jsonb; v_removed:=false;
      for v_value in select value from jsonb_array_elements_text(p_dice) loop
        if not v_removed and v_value::integer=v_die then
          v_removed:=true;
        else
          v_rest:=v_rest||jsonb_build_array(v_value::integer);
        end if;
      end loop;
      v_candidate:=1+public.v14_backgammon_max_plays(v_move->'board',v_move->'bar',v_move->'off',p_seat,v_rest);
      if v_candidate>v_best then v_best:=v_candidate; end if;
    end loop;
  end loop;
  return v_best;
end;
$$;

-- Apply the server feature flag at room creation and joining as well as play.
create or replace function public.create_game_room_v14(
  p_game_type text,
  p_max_players integer default 2,
  p_is_private boolean default false
) returns jsonb
language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid := auth.uid();
  v_code text;
  v_room public.game_rooms%rowtype;
begin
  if v_uid is null then raise exception 'authentication required'; end if;
  if p_game_type is null or p_game_type not in ('chess','tic_tac_toe','snakes_ladders','backgammon') then
    raise exception 'unsupported game type';
  end if;
  if p_game_type in ('chess','backgammon') and not exists(
    select 1 from public.patogh_feature_flags_v14 where feature_key='batch4' and enabled=true
  ) then raise exception 'BATCH4_DISABLED'; end if;
  if p_game_type='snakes_ladders' then
    if p_max_players is null or p_max_players<2 or p_max_players>4 then raise exception 'invalid player count'; end if;
  elsif p_max_players is distinct from 2 then
    raise exception 'this game supports two players';
  end if;
  if not exists(select 1 from public.profiles p where p.id=v_uid and p.onboarding_completed=true) then
    raise exception 'complete profile first';
  end if;
  loop
    v_code:=lpad((floor(random()*1000000))::integer::text,6,'0');
    exit when not exists(select 1 from public.game_rooms r where r.room_code=v_code);
  end loop;
  insert into public.game_rooms(game_type,room_code,host_user_id,is_private,max_players)
    values(p_game_type,v_code,v_uid,coalesce(p_is_private,false),p_max_players)
    returning * into v_room;
  insert into public.game_room_players(room_id,user_id,seat) values(v_room.id,v_uid,1);
  return jsonb_build_object('id',v_room.id,'game_type',v_room.game_type,'room_code',v_room.room_code,
    'host_user_id',v_room.host_user_id,'is_private',v_room.is_private,'max_players',v_room.max_players,
    'players',1,'status',v_room.status);
end;
$$;

create or replace function public.join_game_room_v14(p_room_code text)
returns jsonb
language plpgsql security definer
set search_path = pg_catalog, public
as $$
declare
  v_uid uuid:=auth.uid();
  v_room public.game_rooms%rowtype;
  v_count integer;
  v_seat integer;
begin
  if v_uid is null then raise exception 'authentication required'; end if;
  select * into v_room from public.game_rooms where room_code=trim(p_room_code) for update;
  if not found or v_room.status='closed' then raise exception 'room not found'; end if;
  if exists(select 1 from public.game_room_players gp where gp.room_id=v_room.id and gp.user_id=v_uid) then
    select count(*)::integer into v_count from public.game_room_players gp where gp.room_id=v_room.id;
    return jsonb_build_object('id',v_room.id,'game_type',v_room.game_type,'room_code',v_room.room_code,
      'host_user_id',v_room.host_user_id,'is_private',v_room.is_private,'max_players',v_room.max_players,
      'players',v_count,'status',v_room.status);
  end if;
  if v_room.game_type in ('chess','backgammon') and not exists(
    select 1 from public.patogh_feature_flags_v14 where feature_key='batch4' and enabled=true
  ) then raise exception 'BATCH4_DISABLED'; end if;
  select count(*)::integer into v_count from public.game_room_players gp where gp.room_id=v_room.id;
  if v_count>=v_room.max_players then raise exception 'room is full'; end if;
  select seats.seat_no into v_seat
  from generate_series(1,v_room.max_players) as seats(seat_no)
  where not exists(select 1 from public.game_room_players gp where gp.room_id=v_room.id and gp.seat=seats.seat_no)
  order by seats.seat_no limit 1;
  insert into public.game_room_players(room_id,user_id,seat) values(v_room.id,v_uid,v_seat);
  v_count:=v_count+1;
  update public.game_rooms set status=case when v_count>=max_players then 'full' else 'open' end,
    updated_at=now() where id=v_room.id returning * into v_room;
  return jsonb_build_object('id',v_room.id,'game_type',v_room.game_type,'room_code',v_room.room_code,
    'host_user_id',v_room.host_user_id,'is_private',v_room.is_private,'max_players',v_room.max_players,
    'players',v_count,'status',v_room.status);
end;
$$;
revoke all on function public.create_game_room_v14(text,integer,boolean) from public,anon,authenticated;
revoke all on function public.join_game_room_v14(text) from public,anon,authenticated;
grant execute on function public.create_game_room_v14(text,integer,boolean) to authenticated;
grant execute on function public.join_game_room_v14(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Replace game-state read RPC with real initial states for all four games.
-- ---------------------------------------------------------------------------
create or replace function public.get_game_state_v14(p_room_code text)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public as $$
declare
  v_uid uuid:=auth.uid(); v_room public.game_rooms%rowtype;
  v_state jsonb; v_players jsonb; v_board jsonb; v_key text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_room from public.game_rooms where room_code=trim(p_room_code);
  if not found or v_room.status='closed' then raise exception 'ROOM_NOT_FOUND'; end if;
  if not exists(select 1 from public.game_room_players gp where gp.room_id=v_room.id and gp.user_id=v_uid) then
    raise exception 'ROOM_MEMBERSHIP_REQUIRED';
  end if;
  if v_room.game_type in ('chess','backgammon') and not exists(
    select 1 from public.patogh_feature_flags_v14 where feature_key='batch4' and enabled=true
  ) then raise exception 'BATCH4_DISABLED'; end if;

  if v_room.game_type='chess' then
    v_board:=jsonb_build_object(
      'a1','R','b1','N','c1','B','d1','Q','e1','K','f1','B','g1','N','h1','R',
      'a2','P','b2','P','c2','P','d2','P','e2','P','f2','P','g2','P','h2','P',
      'a7','p','b7','p','c7','p','d7','p','e7','p','f7','p','g7','p','h7','p',
      'a8','r','b8','n','c8','b','d8','q','e8','k','f8','b','g8','n','h8','r'
    );
    v_key:=md5(v_board::text||'|KQkq||1');
    insert into public.game_room_states as existing (room_id,game_state) values(v_room.id,jsonb_build_object(
      'game_type','chess','board',v_board,'current_seat',1,'winner_seat',null,'status','waiting',
      'castling','KQkq','en_passant',null,'halfmove_clock',0,'fullmove_number',1,
      'in_check',false,'last_move',null,'moves','[]'::jsonb,'position_history',jsonb_build_array(v_key),
      'draw_offer_seat',null
    )) on conflict(room_id) do update
      set game_state=excluded.game_state,version=existing.version+1,updated_at=now()
      where existing.game_state->>'status'='engine_unavailable';
  elsif v_room.game_type='backgammon' then
    insert into public.game_room_states as existing (room_id,game_state) values(v_room.id,jsonb_build_object(
      'game_type','backgammon','board',jsonb_build_array(-2,0,0,0,0,5,0,3,0,0,0,-5,5,0,0,0,-3,0,-5,0,0,0,0,2),
      'bar',jsonb_build_array(0,0),'off',jsonb_build_array(0,0),'current_seat',1,
      'winner_seat',null,'status','waiting','last_roll','[]'::jsonb,'remaining_dice','[]'::jsonb,
      'rolled',false,'last_move',null,'moves','[]'::jsonb,'draw_offer_seat',null
    )) on conflict(room_id) do update
      set game_state=excluded.game_state,version=existing.version+1,updated_at=now()
      where existing.game_state->>'status'='engine_unavailable';
  elsif v_room.game_type='tic_tac_toe' then
    insert into public.game_room_states(room_id,game_state) values(v_room.id,jsonb_build_object(
      'game_type','tic_tac_toe','board',jsonb_build_array(0,0,0,0,0,0,0,0,0),
      'current_seat',1,'winner_seat',null,'status','waiting','last_move',null
    )) on conflict(room_id) do nothing;
  elsif v_room.game_type='snakes_ladders' then
    insert into public.game_room_states(room_id,game_state) values(v_room.id,jsonb_build_object(
      'game_type','snakes_ladders','positions',jsonb_build_array(0,0,0,0),
      'current_seat',1,'winner_seat',null,'status','waiting','last_dice',null,'last_move',null
    )) on conflict(room_id) do nothing;
  end if;

  select game_state into v_state from public.game_room_states where room_id=v_room.id for update;
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id',gp.user_id,'seat',gp.seat,'name',coalesce(p.name,'کاربر پاتوق')
  ) order by gp.seat),'[]'::jsonb) into v_players
  from public.game_room_players gp left join public.profiles p on p.id=gp.user_id where gp.room_id=v_room.id;
  if jsonb_array_length(v_players)>=2 and v_state->>'status'='waiting' then
    v_state:=v_state||jsonb_build_object('status','active');
    update public.game_room_states set game_state=v_state,version=version+1,updated_at=now() where room_id=v_room.id;
  end if;
  return jsonb_build_object('room_id',v_room.id,'room_code',v_room.room_code,
    'game_type',v_room.game_type,'max_players',v_room.max_players,'players',v_players,'state',v_state);
end;
$$;

-- ---------------------------------------------------------------------------
-- Atomic server-side move submission for Tic-Tac-Toe, Snakes & Ladders,
-- Chess and Backgammon. Every action is serialized by locking the room row.
-- ---------------------------------------------------------------------------
create or replace function public.submit_game_action_v14(p_room_code text,p_action jsonb)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public as $$
declare
  v_uid uuid:=auth.uid(); v_room public.game_rooms%rowtype; v_state jsonb;
  v_players jsonb; v_seat integer; v_count integer; v_current integer;
  v_type text; v_action text; v_status text; v_winner integer:=null;
  v_board jsonb; v_positions jsonb; v_bar jsonb; v_off jsonb;
  v_cell integer; v_old integer; v_new integer; v_dice integer;
  v_line integer[][]:=array[array[0,1,2],array[3,4,5],array[6,7,8],array[0,3,6],array[1,4,7],array[2,5,8],array[0,4,8],array[2,4,6]];
  i integer;
  v_move jsonb; v_from text; v_to text; v_promotion text; v_color text; v_piece text;
  v_castling text; v_ep text; v_half integer; v_full integer; v_next integer;
  v_check boolean; v_has_move boolean; v_key text; v_history jsonb; v_history_count integer;
  v_moves jsonb; v_draw_offer integer;
  v_die integer; v_from_point integer; v_remaining jsonb; v_removed boolean; v_value text;
  v_max_before integer; v_max_after integer; v_highest integer; v_high_moves integer;
  v_apply jsonb; v_rolled boolean; v_roll jsonb; v_hit boolean;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_action is null or jsonb_typeof(p_action)<>'object' then raise exception 'INVALID_GAME_ACTION'; end if;
  select * into v_room from public.game_rooms where room_code=trim(p_room_code) for update;
  if not found or v_room.status='closed' then raise exception 'ROOM_NOT_FOUND'; end if;
  select seat into v_seat from public.game_room_players where room_id=v_room.id and user_id=v_uid;
  if v_seat is null then raise exception 'ROOM_MEMBERSHIP_REQUIRED'; end if;
  if v_room.game_type in ('chess','backgammon') and not exists(
    select 1 from public.patogh_feature_flags_v14 where feature_key='batch4' and enabled=true
  ) then raise exception 'BATCH4_DISABLED'; end if;
  select count(*)::integer into v_count from public.game_room_players where room_id=v_room.id;
  if v_count<2 then raise exception 'WAIT_FOR_ANOTHER_PLAYER'; end if;
  select game_state into v_state from public.game_room_states where room_id=v_room.id for update;
  if v_state is null then raise exception 'OPEN_GAME_ROOM_FIRST'; end if;
  if v_state->>'status'='waiting' then
    v_state:=v_state||jsonb_build_object('status','active');
  end if;
  if v_state->>'status'<>'active' then raise exception 'GAME_IS_NOT_ACTIVE'; end if;
  v_type:=v_room.game_type; v_action:=coalesce(p_action->>'type','');
  v_current:=coalesce((v_state->>'current_seat')::integer,1);

  if v_type='chess' then
    if v_action='resign' then
      v_state:=v_state||jsonb_build_object('status','won','winner_seat',case when v_seat=1 then 2 else 1 end,'result','resignation');
    elsif v_action='offer_draw' then
      if coalesce((v_state->>'draw_offer_seat')::integer,0)<>0 then raise exception 'DRAW_OFFER_ALREADY_PENDING'; end if;
      v_state:=v_state||jsonb_build_object('draw_offer_seat',v_seat);
    elsif v_action='accept_draw' then
      v_draw_offer:=coalesce((v_state->>'draw_offer_seat')::integer,0);
      if v_draw_offer=0 or v_draw_offer=v_seat then raise exception 'NO_OPPONENT_DRAW_OFFER'; end if;
      v_state:=v_state||jsonb_build_object('status','draw','winner_seat',null,'result','agreement','draw_offer_seat',null);
    elsif v_action='decline_draw' then
      v_draw_offer:=coalesce((v_state->>'draw_offer_seat')::integer,0);
      if v_draw_offer=0 or v_draw_offer=v_seat then raise exception 'NO_OPPONENT_DRAW_OFFER'; end if;
      v_state:=v_state||jsonb_build_object('draw_offer_seat',null);
    elsif v_action='move' then
      if v_current<>v_seat then raise exception 'NOT_YOUR_TURN'; end if;
      v_from:=lower(coalesce(p_action->>'from','')); v_to:=lower(coalesce(p_action->>'to',''));
      v_color:=case when v_seat=1 then 'white' else 'black' end;
      v_piece:=coalesce(v_state->'board'->>v_from,'');
      v_move:=public.v14_chess_try_move(v_state,v_from,v_to,p_action->>'promotion',v_color);
      if v_move->>'ok'<>'true' then raise exception 'CHESS_ILLEGAL_MOVE:%',coalesce(v_move->>'reason','unknown'); end if;
      v_next:=case when v_seat=1 then 2 else 1 end;
      v_board:=v_move->'board'; v_castling:=coalesce(v_move->>'castling',''); v_ep:=v_move->>'en_passant';
      v_half:=case when upper(v_piece)='P' or coalesce(v_move->>'captured','')<>'' then 0 else coalesce((v_state->>'halfmove_clock')::integer,0)+1 end;
      v_full:=coalesce((v_state->>'fullmove_number')::integer,1)+case when v_seat=2 then 1 else 0 end;
      v_check:=public.v14_chess_in_check(v_board,v_next=1);
      v_state:=v_state||jsonb_build_object('board',v_board,'castling',v_castling,'en_passant',v_ep,
        'halfmove_clock',v_half,'fullmove_number',v_full,'current_seat',v_next,
        'in_check',v_check,'winner_seat',null,'draw_offer_seat',null,
        'last_move',jsonb_build_object('seat',v_seat,'from',v_from,'to',v_to,'piece',v_piece,
          'captured',v_move->'captured','promotion',v_move->'promotion','at',now()));
      v_moves:=coalesce(v_state->'moves','[]'::jsonb)||jsonb_build_array(jsonb_build_object(
        'seat',v_seat,'from',v_from,'to',v_to,'promotion',v_move->'promotion','at',now()));
      v_key:=md5(v_board::text||'|'||v_castling||'|'||coalesce(v_ep,'')||'|'||v_next::text);
      v_history:=coalesce(v_state->'position_history','[]'::jsonb)||jsonb_build_array(v_key);
      select count(*)::integer into v_history_count from jsonb_array_elements_text(v_history) h(value) where h.value=v_key;
      v_state:=v_state||jsonb_build_object('moves',v_moves,'position_history',v_history);
      v_has_move:=public.v14_chess_has_legal_move(v_state,case when v_next=1 then 'white' else 'black' end);
      if not v_has_move then
        if v_check then
          v_state:=v_state||jsonb_build_object('status','won','winner_seat',v_seat,'result','checkmate');
        else
          v_state:=v_state||jsonb_build_object('status','draw','winner_seat',null,'result','stalemate');
        end if;
      elsif v_half>=100 or v_history_count>=3 or v_half>=150 or v_history_count>=5 or public.v14_chess_insufficient_material(v_board) then
        v_state:=v_state||jsonb_build_object('status','draw','winner_seat',null,
          'result',case when v_half>=150 then 'seventy_five_move_rule' when v_history_count>=5 then 'fivefold_repetition' when v_half>=100 then 'fifty_move_rule' when v_history_count>=3 then 'threefold_repetition' else 'insufficient_material' end);
      end if;
    else
      raise exception 'INVALID_CHESS_ACTION';
    end if;

  elsif v_type='backgammon' then
    if v_action='resign' then
      v_state:=v_state||jsonb_build_object('status','won','winner_seat',case when v_seat=1 then 2 else 1 end,'result','resignation');
    elsif v_action='offer_draw' then
      if coalesce((v_state->>'draw_offer_seat')::integer,0)<>0 then raise exception 'DRAW_OFFER_ALREADY_PENDING'; end if;
      v_state:=v_state||jsonb_build_object('draw_offer_seat',v_seat);
    elsif v_action='accept_draw' then
      v_draw_offer:=coalesce((v_state->>'draw_offer_seat')::integer,0);
      if v_draw_offer=0 or v_draw_offer=v_seat then raise exception 'NO_OPPONENT_DRAW_OFFER'; end if;
      v_state:=v_state||jsonb_build_object('status','draw','winner_seat',null,'result','agreement','draw_offer_seat',null);
    elsif v_action='decline_draw' then
      v_draw_offer:=coalesce((v_state->>'draw_offer_seat')::integer,0);
      if v_draw_offer=0 or v_draw_offer=v_seat then raise exception 'NO_OPPONENT_DRAW_OFFER'; end if;
      v_state:=v_state||jsonb_build_object('draw_offer_seat',null);
    elsif v_action='roll' then
      if v_current<>v_seat then raise exception 'NOT_YOUR_TURN'; end if;
      if coalesce((v_state->>'rolled')::boolean,false) then raise exception 'DICE_ALREADY_ROLLED'; end if;
      v_die:=floor(random()*6)::integer+1; v_dice:=floor(random()*6)::integer+1;
      v_roll:=case when v_die=v_dice then jsonb_build_array(v_die,v_die,v_die,v_die) else jsonb_build_array(v_die,v_dice) end;
      v_board:=v_state->'board'; v_bar:=v_state->'bar'; v_off:=v_state->'off';
      v_max_before:=public.v14_backgammon_max_plays(v_board,v_bar,v_off,v_seat,v_roll);
      if v_max_before=0 then
        v_state:=v_state||jsonb_build_object('last_roll',v_roll,'remaining_dice','[]'::jsonb,
          'rolled',false,'current_seat',case when v_seat=1 then 2 else 1 end,
          'last_move',jsonb_build_object('seat',v_seat,'type','no_legal_move','at',now()));
      else
        v_state:=v_state||jsonb_build_object('last_roll',v_roll,'remaining_dice',v_roll,'rolled',true,
          'last_move',jsonb_build_object('seat',v_seat,'type','roll','dice',v_roll,'at',now()));
      end if;
    elsif v_action='move' then
      if v_current<>v_seat then raise exception 'NOT_YOUR_TURN'; end if;
      if not coalesce((v_state->>'rolled')::boolean,false) then raise exception 'ROLL_DICE_FIRST'; end if;
      v_from_point:=coalesce((p_action->>'from')::integer,-1);
      v_die:=coalesce((p_action->>'die')::integer,0);
      v_board:=v_state->'board'; v_bar:=v_state->'bar'; v_off:=v_state->'off';
      v_roll:=coalesce(v_state->'remaining_dice','[]'::jsonb);
      if not exists(select 1 from jsonb_array_elements_text(v_roll) d(value) where d.value::integer=v_die) then
        raise exception 'DIE_NOT_AVAILABLE';
      end if;
      v_max_before:=public.v14_backgammon_max_plays(v_board,v_bar,v_off,v_seat,v_roll);
      v_apply:=public.v14_backgammon_apply_move(v_board,v_bar,v_off,v_seat,v_from_point,v_die);
      if v_apply->>'ok'<>'true' then raise exception 'BACKGAMMON_ILLEGAL_MOVE:%',coalesce(v_apply->>'reason','unknown'); end if;
      v_remaining:='[]'::jsonb; v_removed:=false;
      for v_value in select value from jsonb_array_elements_text(v_roll) loop
        if not v_removed and v_value::integer=v_die then v_removed:=true;
        else v_remaining:=v_remaining||jsonb_build_array(v_value::integer); end if;
      end loop;
      v_max_after:=public.v14_backgammon_max_plays(v_apply->'board',v_apply->'bar',v_apply->'off',v_seat,v_remaining);
      if 1+v_max_after<v_max_before then raise exception 'BACKGAMMON_MUST_MAXIMIZE_DICE'; end if;
      if v_max_before=1 and jsonb_array_length(v_roll)>1 then
        select max(value::integer) into v_highest from jsonb_array_elements_text(v_roll);
        v_high_moves:=public.v14_backgammon_max_plays(v_board,v_bar,v_off,v_seat,jsonb_build_array(v_highest));
        if v_high_moves>0 and v_die<>v_highest then raise exception 'BACKGAMMON_MUST_USE_HIGHER_DIE'; end if;
      end if;
      v_board:=v_apply->'board'; v_bar:=v_apply->'bar'; v_off:=v_apply->'off'; v_hit:=coalesce((v_apply->>'hit')::boolean,false);
      v_moves:=coalesce(v_state->'moves','[]'::jsonb)||jsonb_build_array(jsonb_build_object(
        'seat',v_seat,'from',v_from_point,'to',v_apply->'to','die',v_die,'hit',v_hit,'at',now()));
      v_state:=v_state||jsonb_build_object('board',v_board,'bar',v_bar,'off',v_off,
        'remaining_dice',v_remaining,'moves',v_moves,'last_move',jsonb_build_object(
          'seat',v_seat,'from',v_from_point,'to',v_apply->'to','die',v_die,'hit',v_hit,'at',now()));
      if coalesce((v_off->>(v_seat-1))::integer,0)>=15 then
        v_state:=v_state||jsonb_build_object('status','won','winner_seat',v_seat,'result','bear_off');
      elsif jsonb_array_length(v_remaining)=0 or v_max_after=0 then
        v_state:=v_state||jsonb_build_object('current_seat',case when v_seat=1 then 2 else 1 end,
          'remaining_dice','[]'::jsonb,'rolled',false);
      else
        v_state:=v_state||jsonb_build_object('current_seat',v_seat,'rolled',true);
      end if;
    else
      raise exception 'INVALID_BACKGAMMON_ACTION';
    end if;

  elsif v_type='tic_tac_toe' then
    if v_action<>'' and v_action<>'move' then raise exception 'INVALID_GAME_ACTION'; end if;
    if v_current<>v_seat then raise exception 'NOT_YOUR_TURN'; end if;
    if p_action->>'cell' is null or (p_action->>'cell') !~ '^[0-8]$' then raise exception 'INVALID_CELL'; end if;
    v_cell:=(p_action->>'cell')::integer; v_board:=v_state->'board';
    if (v_board->>v_cell)::integer<>0 then raise exception 'CELL_ALREADY_USED'; end if;
    v_board:=jsonb_set(v_board,array[v_cell::text],to_jsonb(v_seat),false);
    for i in 1..8 loop
      if (v_board->>(v_line[i][1]))::integer=v_seat and (v_board->>(v_line[i][2]))::integer=v_seat
        and (v_board->>(v_line[i][3]))::integer=v_seat then v_winner:=v_seat; exit; end if;
    end loop;
    if v_winner is not null then v_status:='won';
    elsif not exists(select 1 from jsonb_array_elements_text(v_board) e(value) where e.value='0') then v_status:='draw';
    else v_status:='active'; end if;
    v_state:=v_state||jsonb_build_object('board',v_board,'winner_seat',v_winner,'status',v_status,
      'current_seat',case when v_seat=1 then 2 else 1 end,'last_move',jsonb_build_object('seat',v_seat,'cell',v_cell,'at',now()));

  elsif v_type='snakes_ladders' then
    if v_action<>'roll' then raise exception 'INVALID_GAME_ACTION'; end if;
    if v_current<>v_seat then raise exception 'NOT_YOUR_TURN'; end if;
    v_die:=floor(random()*6)::integer+1; v_positions:=v_state->'positions';
    v_old:=coalesce((v_positions->>(v_seat-1))::integer,0);
    v_new:=case when v_old+v_die<=100 then v_old+v_die else v_old end;
    v_new:=case v_new when 4 then 14 when 9 then 31 when 20 then 38 when 28 then 84
      when 40 then 59 when 51 then 67 when 63 then 81 when 71 then 91 when 17 then 7
      when 54 then 34 when 62 then 19 when 64 then 60 when 87 then 24 when 93 then 73
      when 95 then 75 when 99 then 78 else v_new end;
    v_positions:=jsonb_set(v_positions,array[(v_seat-1)::text],to_jsonb(v_new),false);
    if v_new=100 then v_winner:=v_seat; v_status:='won'; else v_status:='active'; end if;
    v_state:=v_state||jsonb_build_object('positions',v_positions,'last_dice',v_die,'winner_seat',v_winner,
      'status',v_status,'current_seat',case when v_seat>=v_count then 1 else v_seat+1 end,
      'last_move',jsonb_build_object('seat',v_seat,'from',v_old,'to',v_new,'dice',v_die,'at',now()));
  else
    raise exception 'UNSUPPORTED_GAME_TYPE';
  end if;

  update public.game_room_states set game_state=v_state,version=version+1,updated_at=now() where room_id=v_room.id;
  select coalesce(jsonb_agg(jsonb_build_object('user_id',gp.user_id,'seat',gp.seat,'name',coalesce(p.name,'کاربر پاتوق')) order by gp.seat),'[]'::jsonb)
    into v_players from public.game_room_players gp left join public.profiles p on p.id=gp.user_id where gp.room_id=v_room.id;
  return jsonb_build_object('room_id',v_room.id,'room_code',v_room.room_code,'game_type',v_room.game_type,
    'players',v_players,'state',v_state);
end;
$$;

-- Revoke public execution from all engine internals and expose only the two
-- authenticated room RPCs. Existing global hardening remains in effect.
revoke all on function public.v14_chess_square(integer,integer) from public,anon,authenticated;
revoke all on function public.v14_chess_piece_at(jsonb,integer,integer) from public,anon,authenticated;
revoke all on function public.v14_chess_is_attacked(jsonb,integer,integer,boolean) from public,anon,authenticated;
revoke all on function public.v14_chess_in_check(jsonb,boolean) from public,anon,authenticated;
revoke all on function public.v14_chess_try_move(jsonb,text,text,text,text) from public,anon,authenticated;
revoke all on function public.v14_chess_has_legal_move(jsonb,text) from public,anon,authenticated;
revoke all on function public.v14_chess_insufficient_material(jsonb) from public,anon,authenticated;
revoke all on function public.v14_backgammon_apply_move(jsonb,jsonb,jsonb,integer,integer,integer) from public,anon,authenticated;
revoke all on function public.v14_backgammon_max_plays(jsonb,jsonb,jsonb,integer,jsonb) from public,anon,authenticated;
revoke all on function public.get_game_state_v14(text) from public,anon,authenticated;
revoke all on function public.submit_game_action_v14(text,jsonb) from public,anon,authenticated;
grant execute on function public.get_game_state_v14(text) to authenticated;
grant execute on function public.submit_game_action_v14(text,jsonb) to authenticated;

commit;
