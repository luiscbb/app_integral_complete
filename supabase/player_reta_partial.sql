-- Incremental preparation; do not apply without reviewing the target schema.
begin;

alter table public.players
  add column if not exists opponent_8_ball_foul integer not null default 0;
alter table public.match_results
  add column if not exists source_module text,
  add column if not exists win_method text,
  add column if not exists recorded_by uuid,
  add column if not exists manual_opponent_8_ball_foul boolean;

create or replace function public.guard_player_match_stats()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if current_user in ('authenticated', 'anon', 'service_role') and (
    (tg_op = 'UPDATE' and row(new.wins, new.losses, new.draws,
      new.total_matches, new.golden_breaks, new.break_and_run,
      new.opponent_8_ball_foul, new.high_run, new.current_streak, new.best_streak)
      is distinct from row(old.wins, old.losses, old.draws,
      old.total_matches, old.golden_breaks, old.break_and_run,
      old.opponent_8_ball_foul, old.high_run, old.current_streak, old.best_streak))
    or (tg_op = 'INSERT' and (coalesce(new.wins, 0) <> 0
      or coalesce(new.losses, 0) <> 0 or coalesce(new.draws, 0) <> 0
      or coalesce(new.total_matches, 0) <> 0 or coalesce(new.golden_breaks, 0) <> 0
      or coalesce(new.break_and_run, 0) <> 0 or coalesce(new.opponent_8_ball_foul, 0) <> 0
      or coalesce(new.high_run, 0) <> 0 or coalesce(new.current_streak, 0) <> 0
      or coalesce(new.best_streak, 0) <> 0))
  ) then
    raise exception 'Las estadísticas de partidas solo se actualizan mediante operaciones confirmadas.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;
drop trigger if exists players_guard_match_stats on public.players;
create trigger players_guard_match_stats before insert or update on public.players
for each row execute function public.guard_player_match_stats();

create or replace function public.guard_confirmed_player_match()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  protected_match boolean;
begin
  protected_match := case
    when tg_op = 'INSERT' then new.source_module in ('reta', 'manual')
    when tg_op = 'UPDATE' then old.source_module in ('reta', 'manual')
      or new.source_module in ('reta', 'manual')
    else old.source_module in ('reta', 'manual')
  end;
  if current_user in ('authenticated', 'anon', 'service_role') and protected_match then
    raise exception 'Los resultados confirmados solo se modifican mediante operaciones autorizadas.'
      using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;
drop trigger if exists match_results_guard_confirmed on public.match_results;
create trigger match_results_guard_confirmed before insert or update or delete on public.match_results
for each row execute function public.guard_confirmed_player_match();

create or replace function public.guard_player_confirmed_history()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if exists (
    select 1 from public.match_results
    where source_module in ('reta', 'manual')
      and (player1_id = old.id or player2_id = old.id or winner_id = old.id)
  ) then
    raise exception 'No se puede eliminar un jugador con partidas confirmadas; archívalo.'
      using errcode = '23503';
  end if;
  return old;
end;
$$;
revoke all on function public.guard_player_confirmed_history() from public, anon, authenticated;
drop trigger if exists players_guard_confirmed_history on public.players;
create trigger players_guard_confirmed_history before delete on public.players
for each row execute function public.guard_player_confirmed_history();

create table if not exists public.player_match_streak_baselines (
  player_id uuid primary key references public.players(id) on delete cascade,
  current_streak integer not null,
  best_streak integer not null
);
alter table public.player_match_streak_baselines enable row level security;
revoke all on public.player_match_streak_baselines from public, anon, authenticated;

create or replace function public.refresh_player_match_streak(p_player_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  base public.player_match_streak_baselines%rowtype;
  computed_best integer;
  computed_current integer;
begin
  select * into strict base from public.player_match_streak_baselines
  where player_id = p_player_id;
  with events as (
    select id, match_date, coalesce(winner_id = p_player_id, false) as won
    from public.match_results
    where source_module in ('reta', 'manual')
      and (player1_id = p_player_id or player2_id = p_player_id)
  ), marked as (
    select won, sum(case when won then 0 else 1 end)
      over (order by match_date, id) as loss_group
    from events
  ), streaks as (
    select loss_group, count(*) filter (where won)::integer as wins
    from marked group by loss_group
  )
  select greatest(base.best_streak, base.current_streak,
           coalesce(max(wins + case when loss_group = 0 then base.current_streak else 0 end), 0)),
         coalesce((array_agg(wins + case when loss_group = 0 then base.current_streak else 0 end
           order by loss_group desc))[1], base.current_streak)
  into computed_best, computed_current from streaks;
  update public.players set current_streak = computed_current, best_streak = computed_best
  where id = p_player_id;
end;
$$;
revoke all on function public.refresh_player_match_streak(uuid) from public, anon, authenticated;

create or replace function public.record_manual_player_match(
  p_request_id uuid,
  p_billar_id text,
  p_player1_id uuid,
  p_player2_id uuid,
  p_winner_id uuid,
  p_game_type text,
  p_golden_break boolean,
  p_break_and_run boolean,
  p_opponent_8_ball_foul boolean,
  p_notes text,
  p_match_date timestamptz
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor_id uuid := auth.uid();
  saved public.match_results%rowtype;
  locked_count integer;
begin
  if actor_id is null or p_billar_id is null or btrim(p_billar_id) = '' then
    raise exception 'Se requiere una cuenta y un billar válidos.' using errcode = '42501';
  end if;
  if p_request_id is null or p_player1_id is null or p_player2_id is null
     or p_player1_id = p_player2_id
     or (p_winner_id is not null and p_winner_id not in (p_player1_id, p_player2_id))
     or p_game_type is null
     or p_game_type not in ('Bola 8', 'Bola 9', 'Bola 10', 'Carambola', 'Snooker', '14.1')
     or p_golden_break is null or p_break_and_run is null
     or p_opponent_8_ball_foul is null or p_notes is null or p_match_date is null then
    raise exception 'Resultado manual inválido.' using errcode = '22023';
  end if;

  select * into saved from public.match_results where id = p_request_id;
  if found then
    if saved.source_module is distinct from 'manual'
       or saved.recorded_by is distinct from actor_id
       or saved.billar_id is distinct from p_billar_id
       or saved.player1_id is distinct from p_player1_id
       or saved.player2_id is distinct from p_player2_id
       or saved.winner_id is distinct from p_winner_id
       or saved.is_draw is distinct from (p_winner_id is null)
       or saved.game_type is distinct from p_game_type
       or saved.golden_break is distinct from p_golden_break
       or saved.break_and_run is distinct from p_break_and_run
       or saved.manual_opponent_8_ball_foul is distinct from p_opponent_8_ball_foul
       or saved.notes is distinct from p_notes
       or saved.match_date is distinct from p_match_date then
      raise exception 'La solicitud ya corresponde a otra partida.' using errcode = '23505';
    end if;
    return jsonb_build_object('request_id', saved.id);
  end if;
  if not public.has_staff_module_access(p_billar_id, 'players') then
    raise exception 'No tienes permiso para registrar partidas.' using errcode = '42501';
  end if;
  perform 1 from public.players
  where id in (p_player1_id, p_player2_id) and billar_id = p_billar_id
  order by id for update;
  get diagnostics locked_count = row_count;
  if locked_count <> 2 then
    raise exception 'Los jugadores no pertenecen al billar.' using errcode = '42501';
  end if;
  select * into saved from public.match_results where id = p_request_id;
  if found then
    if saved.source_module is distinct from 'manual'
       or saved.recorded_by is distinct from actor_id
       or saved.billar_id is distinct from p_billar_id
       or saved.player1_id is distinct from p_player1_id
       or saved.player2_id is distinct from p_player2_id
       or saved.winner_id is distinct from p_winner_id
       or saved.is_draw is distinct from (p_winner_id is null)
       or saved.game_type is distinct from p_game_type
       or saved.golden_break is distinct from p_golden_break
       or saved.break_and_run is distinct from p_break_and_run
       or saved.manual_opponent_8_ball_foul is distinct from p_opponent_8_ball_foul
       or saved.notes is distinct from p_notes
       or saved.match_date is distinct from p_match_date then
      raise exception 'La solicitud ya corresponde a otra partida.' using errcode = '23505';
    end if;
    return jsonb_build_object('request_id', saved.id);
  end if;

  insert into public.player_match_streak_baselines (player_id, current_streak, best_streak)
  select id, current_streak, best_streak from public.players
  where id in (p_player1_id, p_player2_id)
  on conflict (player_id) do nothing;
  insert into public.match_results (
    id, game_type, player1_id, player2_id, winner_id, is_draw, player_score,
    opponent_score, accuracy, efficiency, golden_break, break_and_run,
    notes, match_date, billar_id, source_module, recorded_by, manual_opponent_8_ball_foul
  ) values (
    p_request_id, p_game_type, p_player1_id, p_player2_id, p_winner_id, p_winner_id is null,
    0, 0, 0, 0, p_golden_break, p_break_and_run, p_notes, p_match_date, p_billar_id,
    'manual', actor_id, p_opponent_8_ball_foul
  );
  update public.players set
    wins = wins + case when id = p_winner_id then 1 else 0 end,
    losses = losses + case when p_winner_id is not null and id <> p_winner_id then 1 else 0 end,
    draws = draws + case when p_winner_id is null then 1 else 0 end,
    total_matches = wins + losses + draws + 1,
    golden_breaks = golden_breaks + case when id = p_winner_id and p_golden_break then 1 else 0 end,
    break_and_run = break_and_run + case when id = p_winner_id and p_break_and_run then 1 else 0 end,
    opponent_8_ball_foul = opponent_8_ball_foul +
      case when id = p_winner_id and p_opponent_8_ball_foul then 1 else 0 end
  where id in (p_player1_id, p_player2_id);
  perform public.refresh_player_match_streak(p_player1_id);
  perform public.refresh_player_match_streak(p_player2_id);
  return jsonb_build_object('request_id', p_request_id);
end;
$$;
revoke all on function public.record_manual_player_match(uuid, text, uuid, uuid, uuid, text, boolean, boolean, boolean, text, timestamptz)
  from public, anon, authenticated;
grant execute on function public.record_manual_player_match(uuid, text, uuid, uuid, uuid, text, boolean, boolean, boolean, text, timestamptz)
  to authenticated;

create or replace function public.record_player_reta(
  p_request_id uuid,
  p_game_type text,
  p_won boolean,
  p_method text,
  p_player_score integer,
  p_opponent_score integer,
  p_accuracy double precision
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor_id uuid := auth.uid();
  player public.players%rowtype;
  saved public.match_results%rowtype;
begin
  if actor_id is null then
    raise exception 'Se requiere una sesión de jugador.' using errcode = '42501';
  end if;
  if p_request_id is null or p_game_type not in ('Bola 8', 'Bola 9', 'Bola 10')
     or p_game_type is null or p_won is null or p_method is null
     or (p_won and p_method not in
       ('normal', 'golden_break', 'break_and_run', 'combination', 'fouls', 'early_eight'))
     or (not p_won and p_method not in ('rival', 'own_early_eight'))
     or (p_method in ('early_eight', 'own_early_eight') and p_game_type <> 'Bola 8')
     or p_player_score is null or p_player_score < 0
     or p_opponent_score is null or p_opponent_score < 0
     or p_accuracy is null or p_accuracy < 0 or p_accuracy > 100
     or p_accuracy = 'NaN'::double precision then
    raise exception 'Resultado de reta inválido.' using errcode = '22023';
  end if;

  select * into player from public.players
  where auth_user_id = actor_id
  for update;
  if not found then
    raise exception 'La cuenta no pertenece a un jugador.' using errcode = '42501';
  end if;

  select * into saved from public.match_results where id = p_request_id;
  if found then
    if saved.player1_id is distinct from player.id
       or saved.source_module is distinct from 'reta'
       or saved.billar_id is distinct from player.billar_id
       or saved.game_type is distinct from p_game_type
       or saved.win_method is distinct from p_method
       or saved.player_score is distinct from p_player_score
       or saved.opponent_score is distinct from p_opponent_score
       or saved.accuracy is distinct from p_accuracy
       or coalesce(saved.winner_id = player.id, false) is distinct from p_won then
      raise exception 'La solicitud ya corresponde a otro resultado.' using errcode = '23505';
    end if;
    return jsonb_build_object('request_id', saved.id, 'player_id', player.id);
  end if;

  if not player.is_active or player.archived_at is not null
     or player.must_change_password or player.expires_at <= now()
     or player.billar_id is null or btrim(player.billar_id) = '' then
    raise exception 'La cuenta de jugador no está habilitada.' using errcode = '42501';
  end if;

  insert into public.player_match_streak_baselines (player_id, current_streak, best_streak)
  values (player.id, player.current_streak, player.best_streak)
  on conflict (player_id) do nothing;
  insert into public.match_results (
    id, game_type, player1_id, player2_id, winner_id, player_score,
    opponent_score, accuracy, efficiency, golden_break, break_and_run,
    notes, billar_id, source_module, win_method
  ) values (
    p_request_id, p_game_type, player.id, null,
    case when p_won then player.id else null end,
    p_player_score, p_opponent_score, p_accuracy, p_accuracy,
    p_method = 'golden_break', p_method = 'break_and_run',
    p_method, player.billar_id, 'reta', p_method
  );
  update public.players set
    wins = wins + case when p_won then 1 else 0 end,
    losses = losses + case when p_won then 0 else 1 end,
    total_matches = wins + losses + draws + 1,
    golden_breaks = golden_breaks + case when p_method = 'golden_break' then 1 else 0 end,
    break_and_run = break_and_run + case when p_method = 'break_and_run' then 1 else 0 end,
    opponent_8_ball_foul = opponent_8_ball_foul + case when p_method = 'early_eight' then 1 else 0 end
  where id = player.id;
  perform public.refresh_player_match_streak(player.id);
  return jsonb_build_object('request_id', p_request_id, 'player_id', player.id);
end;
$$;

revoke all on function public.record_player_reta(uuid, text, boolean, text, integer, integer, double precision)
  from public, anon, authenticated;
grant execute on function public.record_player_reta(uuid, text, boolean, text, integer, integer, double precision)
  to authenticated;

create or replace function public.list_player_retas()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  player_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Se requiere una sesión de jugador.' using errcode = '42501';
  end if;
  select id into player_id from public.players where auth_user_id = auth.uid();
  if not found then
    raise exception 'La cuenta no pertenece a un jugador.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'game_type', r.game_type,
      'won', coalesce(r.winner_id = player_id, false),
      'method', r.win_method,
      'player_score', r.player_score,
      'opponent_score', r.opponent_score,
      'match_date', r.match_date
    ) order by r.match_date desc, r.id desc)
    from public.match_results r
    where r.player1_id = player_id and r.source_module = 'reta'
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.list_player_retas() from public, anon, authenticated;
grant execute on function public.list_player_retas() to authenticated;

commit;
