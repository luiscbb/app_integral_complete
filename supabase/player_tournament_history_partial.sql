-- Apply only after reviewing the target schema and coordinating the client update.
begin;

create or replace function public.list_own_tournament_history()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  player public.players%rowtype;
  history jsonb;
  duplicate_entries boolean;
begin
  if auth.uid() is null then
    raise exception 'Se requiere una sesión de jugador.' using errcode = '42501';
  end if;
  select * into player from public.players where auth_user_id = auth.uid();
  if not found then
    raise exception 'La cuenta no pertenece a un jugador.' using errcode = '42501';
  end if;

  with candidates as materialized (
    select tournament.*, entry.value as player_entry
    from public.billar_tournaments as tournament
    cross join lateral jsonb_array_elements(tournament.entries) as entry(value)
    where tournament.billar_id = player.billar_id
      and coalesce(entry.value->>'is_guest', 'false') not in ('true', '1')
      and (
        entry.value->>'registered_player_id' = player.id::text
        or (
          nullif(entry.value->>'registered_player_id', '') is null
          and nullif(player.player_code, '') is not null
          and entry.value->>'player_code' = player.player_code
        )
      )
  )
  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', tournament.id,
      'name', tournament.name,
      'tournament_format', tournament.tournament_format,
      'is_active', tournament.is_active,
      'created_at', tournament.created_at,
      'updated_at', tournament.updated_at,
      'entries', jsonb_build_array(jsonb_build_object('id', 'own', 'name', '')),
      'matches', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', 'own_match',
          'round', match.value->'round',
          'match_number', match.value->'match_number',
          'stage', match.value->'stage',
          'group_number', match.value->'group_number',
          'player1_id', case
            when match.value->>'player1_id' = tournament.player_entry->>'id' then 'own'
            when match.value->>'player1_id' is not null then 'rival'
          end,
          'player2_id', case
            when match.value->>'player2_id' = tournament.player_entry->>'id' then 'own'
            when match.value->>'player2_id' is not null then 'rival'
          end,
          'sets1', match.value->'sets1',
          'sets2', match.value->'sets2',
          'winner_entry_id', case
            when match.value->>'winner_entry_id' = tournament.player_entry->>'id' then 'own'
            when match.value->>'winner_entry_id' is not null then 'rival'
          end,
          'points', coalesce((
            select jsonb_agg(jsonb_build_object(
              'entry_id', case
                when point.value->>'entry_id' = tournament.player_entry->>'id' then 'own'
                else 'rival'
              end,
              'method', case
                when point.value->>'entry_id' = tournament.player_entry->>'id' then point.value->>'method'
                else 'rival'
              end,
              'set_number', point.value->'set_number'
            ) order by point.ordinality)
            from jsonb_array_elements(coalesce(match.value->'points', '[]'::jsonb))
              with ordinality as point(value, ordinality)
          ), '[]'::jsonb)
        ) order by match.ordinality)
        from jsonb_array_elements(tournament.matches)
          with ordinality as match(value, ordinality)
        where match.value->>'player1_id' = tournament.player_entry->>'id'
           or match.value->>'player2_id' = tournament.player_entry->>'id'
      ), '[]'::jsonb)
    ) order by tournament.created_at desc, tournament.id
  ), '[]'::jsonb),
    exists (select 1 from candidates group by id having count(*) > 1)
  into history, duplicate_entries
  from candidates as tournament;
  if duplicate_entries then
    raise exception 'El torneo contiene inscripciones duplicadas para el jugador.'
      using errcode = '23505';
  end if;
  return history;
end;
$$;
revoke all on function public.list_own_tournament_history() from public, anon, authenticated;
grant execute on function public.list_own_tournament_history() to authenticated;

commit;
