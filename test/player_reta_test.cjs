const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { PGlite } = require('@electric-sql/pglite');

test('reta recording is player-scoped, atomic and idempotent', async () => {
  const db = new PGlite();
  try {
    await db.exec(`
      create role authenticated nologin;
      create role anon nologin;
      create schema auth;
      grant usage on schema auth, public to authenticated, anon;
      create function auth.uid() returns uuid language sql stable as $$
        select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
      $$;
      create function public.has_staff_module_access(billar text, module text)
      returns boolean language sql stable as $$
        select auth.uid() = '20000000-0000-4000-8000-000000000003'::uuid
          and billar = 'A' and module = 'players'
          and coalesce(current_setting('test.staff_allowed', true), 'true') = 'true'
      $$;
      create table public.players (
        id uuid primary key, auth_user_id uuid unique, billar_id text,
        is_active boolean not null default true, archived_at timestamptz,
        must_change_password boolean not null default false,
        expires_at timestamptz not null default now() + interval '1 day',
        wins integer not null default 0, losses integer not null default 0,
        draws integer not null default 0, total_matches integer not null default 0,
        golden_breaks integer not null default 0, break_and_run integer not null default 0,
        high_run integer not null default 0,
        current_streak integer not null default 0, best_streak integer not null default 0
      );
      grant select, insert, update on public.players to authenticated;
      create table public.match_results (
        id uuid primary key, game_type text not null, player1_id uuid,
        player2_id uuid, winner_id uuid, is_draw boolean not null default false,
        player_score integer not null,
        opponent_score integer not null, accuracy double precision not null,
        efficiency double precision not null, golden_break boolean not null,
        break_and_run boolean not null, notes text, billar_id text,
        match_date timestamptz not null default now()
      );
      grant select, insert, update, delete on public.match_results to authenticated;
      insert into public.players(id,auth_user_id,billar_id) values
        ('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','A'),
        ('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','B'),
        ('10000000-0000-4000-8000-000000000003',null,'A');
      insert into public.match_results(
        id, game_type, player1_id, player_score, opponent_score, accuracy,
        efficiency, golden_break, break_and_run, notes, billar_id
      ) values (
        '30000000-0000-4000-8000-000000000099', 'Bola 9',
        '10000000-0000-4000-8000-000000000001', 0, 0, 0, 0, false, false, 'legacy', 'A'
      );
    `);
    const sql = fs.readFileSync(
      path.join(__dirname, '..', 'supabase', 'player_reta_partial.sql'),
      'utf8',
    );
    await db.exec(sql);
    await db.exec(sql);
    const request = '30000000-0000-4000-8000-000000000001';
    const args = [request, 'Bola 8', true, 'early_eight', 1, 0, 0];
    const run = (values) => db.query(
      'select public.record_player_reta($1,$2,$3,$4,$5,$6,$7) as receipt',
      values,
    );
    await db.exec(`set role authenticated;
      select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);`);
    const receipt = (await run(args)).rows[0].receipt;
    assert.equal(receipt.player_id, '10000000-0000-4000-8000-000000000001');
    assert.deepEqual((await run(args)).rows[0].receipt, receipt);
    const guardError = /Los resultados confirmados solo se modifican/;
    await assert.rejects(db.query(
      'update public.match_results set notes=$1 where id=$2',
      ['changed', request],
    ), guardError);
    await assert.rejects(db.query(
      'delete from public.match_results where id=$1', [request],
    ), guardError);
    await assert.rejects(db.query(`
      insert into public.match_results(
        id, game_type, player_score, opponent_score, accuracy, efficiency,
        golden_break, break_and_run, source_module
      ) values ($1, 'Bola 9', 0, 0, 0, 0, false, false, 'manual')
    `, ['30000000-0000-4000-8000-000000000010']), guardError);
    await assert.rejects(db.query(
      "update public.match_results set source_module='reta' where id=$1",
      ['30000000-0000-4000-8000-000000000099'],
    ), guardError);
    await db.query(
      'update public.match_results set notes=notes where id=$1',
      ['30000000-0000-4000-8000-000000000099'],
    );
    await run(['30000000-0000-4000-8000-000000000003', 'Bola 9', false, 'rival', 1, 1, 25]);
    const history = (await db.query('select public.list_player_retas() as history')).rows[0].history;
    assert.equal(history.length, 2);
    assert.equal(history[0].won, false);
    await assert.rejects(run([request, 'Bola 8', false, 'rival', 1, 0, 0]));
    await assert.rejects(run(['30000000-0000-4000-8000-000000000002', 'Bola 9', true, 'early_eight', 1, 0, 0]));
    await db.exec(`select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',false);`);
    await assert.rejects(run(args));
    assert.deepEqual((await db.query('select public.list_player_retas() as history')).rows[0].history, []);
    await db.exec(`reset role;
      create function public.reject_test_update() returns trigger language plpgsql as $$
      begin raise exception 'test rollback'; end $$;
      create trigger reject_test_update before update on public.players
        for each row execute function public.reject_test_update();
      set role authenticated;
      select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',false);`);
    await assert.rejects(run(['30000000-0000-4000-8000-000000000004', 'Bola 9', true, 'normal', 2, 1, 25]));
    await db.exec('reset role');
    const player = (await db.query('select * from public.players where id=$1', [receipt.player_id])).rows[0];
    assert.equal(player.wins, 1);
    assert.equal(player.total_matches, 2);
    assert.equal(player.losses, 1);
    assert.equal(player.opponent_8_ball_foul, 1);
    const saved = (await db.query('select * from public.match_results')).rows;
    assert.equal(saved.length, 3);
    assert.equal(saved.find(row => row.id === request).win_method, 'early_eight');
    assert.equal(saved.find(row => row.id === request).player2_id, null);
    assert.equal(saved.find(row => row.notes === 'legacy').source_module, null);
    assert.equal(saved.some(row => row.id === '30000000-0000-4000-8000-000000000004'), false);
    assert.equal((await db.query(`select has_function_privilege('anon',
      'public.record_player_reta(uuid,text,boolean,text,integer,integer,double precision)', 'execute') as allowed`)).rows[0].allowed, false);

    await db.exec(`drop trigger reject_test_update on public.players;
      set role authenticated;
      select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);`);
    const manualRequest = '30000000-0000-4000-8000-000000000005';
    const manual = [
      manualRequest, 'A', receipt.player_id,
      '10000000-0000-4000-8000-000000000003',
      '10000000-0000-4000-8000-000000000003',
      'Bola 9', true, false, false, 'manual', '2026-01-01T10:00:00Z',
    ];
    const runManual = values => db.query(
      'select public.record_manual_player_match($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) as receipt',
      values,
    );
    assert.equal((await runManual(manual)).rows[0].receipt.request_id, manualRequest);
    assert.equal((await runManual(manual)).rows[0].receipt.request_id, manualRequest);
    await db.exec("select set_config('test.staff_allowed','false',false)");
    assert.equal((await runManual(manual)).rows[0].receipt.request_id, manualRequest);
    await assert.rejects(runManual([
      '30000000-0000-4000-8000-000000000007', ...manual.slice(1),
    ]));
    await db.exec("select set_config('test.staff_allowed','true',false)");
    await assert.rejects(runManual([...manual.slice(0, 9), 'different', manual[10]]));
    await assert.rejects(runManual([
      '30000000-0000-4000-8000-000000000006', 'A', receipt.player_id,
      '10000000-0000-4000-8000-000000000002',
      receipt.player_id, 'Bola 9', false, false, false, '', '2026-01-01T10:00:00Z',
    ]));
    await assert.rejects(db.query('update public.players set wins=0 where id=$1', [
      '10000000-0000-4000-8000-000000000003',
    ]));
    await assert.rejects(db.query(
      'insert into public.players(id,billar_id,wins) values ($1,$2,$3)',
      ['10000000-0000-4000-8000-000000000004', 'A', 99],
    ));
    await db.query('update public.players set billar_id=billar_id where id=$1', [
      '10000000-0000-4000-8000-000000000003',
    ]);
    await db.exec('reset role');
    const manualPlayers = (await db.query(
      'select id,wins,losses,total_matches,golden_breaks from public.players where id in ($1,$2) order by id',
      [receipt.player_id, '10000000-0000-4000-8000-000000000003'],
    )).rows;
    assert.equal(manualPlayers[0].losses, 2);
    assert.equal(manualPlayers[0].total_matches, 3);
    assert.equal(manualPlayers[1].wins, 1);
    assert.equal(manualPlayers[1].golden_breaks, 1);
    await db.exec(`set role authenticated;
      select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);`);
    const draw = [
      '30000000-0000-4000-8000-000000000008', 'A', receipt.player_id,
      '10000000-0000-4000-8000-000000000003', null, 'Carambola',
      false, false, false, '', '2026-01-01T11:00:00Z',
    ];
    await runManual(draw);
    await runManual(draw);
    await db.exec('reset role');
    assert.equal((await db.query('select is_draw from public.match_results where id=$1', [draw[0]])).rows[0].is_draw, true);
    const drawnPlayers = (await db.query(
      'select draws,total_matches from public.players where id in ($1,$2) order by id',
      [receipt.player_id, '10000000-0000-4000-8000-000000000003'],
    )).rows;
    assert.deepEqual(drawnPlayers.map(p => p.draws), [1, 1]);
    assert.deepEqual(drawnPlayers.map(p => p.total_matches), [4, 2]);
    await db.exec(`set role authenticated;
      select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000003',false);`);
    const lateWin = [
      '30000000-0000-4000-8000-000000000009', 'A', receipt.player_id,
      '10000000-0000-4000-8000-000000000003',
      '10000000-0000-4000-8000-000000000003', 'Bola 9',
      false, false, false, '', '2026-01-01T10:30:00Z',
    ];
    await runManual(lateWin);
    await db.exec('reset role');
    const streak = (await db.query(
      'select current_streak,best_streak from public.players where id=$1',
      ['10000000-0000-4000-8000-000000000003'],
    )).rows[0];
    assert.equal(streak.current_streak, 0);
    assert.equal(streak.best_streak, 2);
  } finally {
    await db.close();
  }
});
