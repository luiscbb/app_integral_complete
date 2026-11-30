const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { test } = require('node:test');

const container = process.env.PLAYER_MATCH_POSTGRES_CONTAINER;
const database = `player_match_concurrency_${process.pid}_${Date.now()}`;
const staff = '20000000-0000-4000-8000-000000000003';
const player1 = '10000000-0000-4000-8000-000000000001';
const player2 = '10000000-0000-4000-8000-000000000002';
const player3 = '10000000-0000-4000-8000-000000000003';

function runPsql(targetDatabase, sql) {
  return new Promise((resolve) => {
    const docker = process.env.DOCKER_PATH || 'docker';
    const child = spawn(
      docker,
      [
        'exec', '-i', container, 'psql', '-X', '-U', 'postgres',
        '-d', targetDatabase, '-v', 'ON_ERROR_STOP=1', '-qAt',
      ],
      { windowsHide: true },
    );
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (chunk) => { stdout += chunk; });
    child.stderr.on('data', (chunk) => { stderr += chunk; });
    child.on('error', (error) => resolve({ code: 1, stdout, stderr: error.message }));
    child.on('close', (code) => resolve({
      code: code ?? 1,
      stdout: stdout.trim(),
      stderr: stderr.trim(),
    }));
    child.stdin.end(sql);
  });
}

async function mustPsql(targetDatabase, sql) {
  const result = await runPsql(targetDatabase, sql);
  assert.equal(result.code, 0, `psql failed:\n${result.stderr}\n${result.stdout}`);
  return result.stdout;
}

function authenticated(actor, statement) {
  return `set role authenticated;
    select set_config('request.jwt.claim.sub', '${actor}', false);
    set lock_timeout = '10s';
    ${statement}`;
}

function reta(requestId, won = true) {
  return authenticated(
    staff.replace(/3$/, '1'),
    `select public.record_player_reta(
      '${requestId}', 'Bola 9', ${won}, '${won ? 'normal' : 'rival'}', ${won ? 1 : 0},
      ${won ? 0 : 1}, 10
    );`,
  );
}

function manual(requestId, first, second, winner, date) {
  return authenticated(
    staff,
    `select public.record_manual_player_match(
      '${requestId}', 'A', '${first}', '${second}', ${winner ? `'${winner}'` : 'null'},
      'Bola 8', false, false, false, 'concurrency fixture',
      '${date}'::timestamptz
    );`,
  );
}

test(
  'real PostgreSQL serializes player stats, idempotent retries and overlapping manual matches',
  { skip: !container && 'Set PLAYER_MATCH_POSTGRES_CONTAINER to an isolated local PostgreSQL container.' },
  async () => {
    const request = (number) =>
      `30000000-0000-4000-8000-${String(number).padStart(12, '0')}`;
    await mustPsql('postgres', `create database ${database};`);
    try {
      await mustPsql(database, `
        do $$ begin
          create role authenticated nologin;
        exception when duplicate_object then null;
        end $$;
        do $$ begin
          create role anon nologin;
        exception when duplicate_object then null;
        end $$;
        create schema auth;
        create function auth.uid() returns uuid language sql stable as $$
          select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
        $$;
        create function public.has_staff_module_access(billar text, module text)
        returns boolean language sql stable as $$
          select auth.uid() = '${staff}'::uuid and billar = 'A' and module = 'players'
        $$;
        create table public.players (
          id uuid primary key,
          auth_user_id uuid unique,
          billar_id text not null,
          is_active boolean not null default true,
          archived_at timestamptz,
          must_change_password boolean not null default false,
          expires_at timestamptz not null default now() + interval '1 year',
          wins integer not null default 0,
          losses integer not null default 0,
          draws integer not null default 0,
          total_matches integer not null default 0,
          golden_breaks integer not null default 0,
          break_and_run integer not null default 0,
          opponent_8_ball_foul integer not null default 0,
          high_run integer not null default 0,
          current_streak integer not null default 0,
          best_streak integer not null default 0
        );
        create table public.match_results (
          id uuid primary key,
          game_type text not null,
          player1_id uuid references public.players(id) on delete cascade,
          player2_id uuid references public.players(id) on delete cascade,
          winner_id uuid references public.players(id) on delete set null,
          is_draw boolean not null default false,
          player_score integer not null default 0,
          opponent_score integer not null default 0,
          accuracy double precision not null default 0,
          efficiency double precision not null default 0,
          golden_break boolean not null default false,
          break_and_run boolean not null default false,
          notes text,
          match_date timestamptz not null default now(),
          billar_id text,
          source_module text,
          win_method text
        );
        insert into public.players(id, auth_user_id, billar_id) values
          ('${player1}', '20000000-0000-4000-8000-000000000001', 'A'),
          ('${player2}', null, 'A'),
          ('${player3}', null, 'B');
        grant usage on schema public, auth to authenticated, anon;
        grant select, insert, update, delete on public.players to authenticated;
        grant select, insert, update, delete on public.match_results to authenticated;
        grant execute on function auth.uid() to authenticated, anon;
      `);
      const sql = fs.readFileSync(
        path.join(__dirname, '..', 'supabase', 'player_reta_partial.sql'),
        'utf8',
      );
      await mustPsql(database, sql);
      assert.equal(
        await mustPsql(database, `
          select
            has_function_privilege('authenticated', 'public.record_player_reta(uuid,text,boolean,text,integer,integer,double precision)', 'execute')
            and has_function_privilege('authenticated', 'public.record_manual_player_match(uuid,text,uuid,uuid,uuid,text,boolean,boolean,boolean,text,timestamptz)', 'execute')
            and has_function_privilege('authenticated', 'public.list_player_retas()', 'execute')
            and not has_function_privilege('anon', 'public.record_player_reta(uuid,text,boolean,text,integer,integer,double precision)', 'execute')
            and not has_function_privilege('anon', 'public.record_manual_player_match(uuid,text,uuid,uuid,uuid,text,boolean,boolean,boolean,text,timestamptz)', 'execute')
            and not has_function_privilege('anon', 'public.list_player_retas()', 'execute')
            and not has_function_privilege('authenticated', 'public.refresh_player_match_streak(uuid)', 'execute')
            and not has_function_privilege('anon', 'public.refresh_player_match_streak(uuid)', 'execute')
            and not has_table_privilege('authenticated', 'public.player_match_streak_baselines', 'select')
            and not has_table_privilege('anon', 'public.player_match_streak_baselines', 'select');
        `),
        't',
      );
      await mustPsql(database, `
        create function public.test_slow_player_stats() returns trigger
        language plpgsql as $$
        begin
          perform pg_sleep(0.35);
          return new;
        end $$;
        create trigger test_slow_player_stats
          before update on public.players
          for each row execute function public.test_slow_player_stats();
      `);

      const duplicateRequest = request(1);
      const sameReta = await Promise.all([
        runPsql(database, reta(duplicateRequest)),
        runPsql(database, reta(duplicateRequest)),
      ]);
      assert.deepEqual(
        sameReta.map((result) => result.code), [0, 0],
        sameReta.map((result) => result.stderr).join('\n'),
      );
      assert.equal(
        await mustPsql(database, `select count(*) from public.match_results where id = '${duplicateRequest}';`),
        '1',
      );
      assert.equal(
        await mustPsql(database, `select wins from public.players where id = '${player1}';`),
        '1',
      );

      const concurrentRetas = await Promise.all([
        runPsql(database, reta(request(2))),
        runPsql(database, reta(request(3), false)),
      ]);
      assert.deepEqual(
        concurrentRetas.map((result) => result.code), [0, 0],
        concurrentRetas.map((result) => result.stderr).join('\n'),
      );

      const mixed = await Promise.all([
        runPsql(database, reta(request(4))),
        runPsql(database, manual(
          request(5), player1, player2, player1, '2026-01-02T10:00:00Z',
        )),
      ]);
      assert.deepEqual(
        mixed.map((result) => result.code), [0, 0],
        mixed.map((result) => result.stderr).join('\n'),
      );

      const overlappingManual = await Promise.all([
        runPsql(database, manual(
          request(6), player1, player2, player1, '2026-01-03T10:00:00Z',
        )),
        runPsql(database, manual(
          request(7), player2, player1, player2, '2026-01-03T10:01:00Z',
        )),
      ]);
      assert.deepEqual(
        overlappingManual.map((result) => result.code),
        [0, 0],
        overlappingManual.map((result) => result.stderr).join('\n'),
      );

      const duplicateManualId = request(8);
      const sameManual = await Promise.all([
        runPsql(database, manual(
          duplicateManualId, player1, player2, player1, '2026-01-04T10:00:00Z',
        )),
        runPsql(database, manual(
          duplicateManualId, player1, player2, player1, '2026-01-04T10:00:00Z',
        )),
      ]);
      assert.deepEqual(
        sameManual.map((result) => result.code), [0, 0],
        sameManual.map((result) => result.stderr).join('\n'),
      );

      const totals = (await mustPsql(database, `
        select id, wins, losses, draws, total_matches, current_streak, best_streak
        from public.players where id in ('${player1}', '${player2}')
        order by id;
      `)).split('\n').map((line) => line.split('|'));
      assert.deepEqual(
        totals.map(([id, wins, losses, draws, total]) => [
          id, wins, losses, draws, total,
        ]),
        [
          [player1, '6', '2', '0', '8'],
          [player2, '1', '3', '0', '4'],
        ],
      );
      const firstStreak = totals[0].slice(5).map(Number);
      assert.ok(firstStreak[0] >= 1 && firstStreak[0] <= 6);
      assert.ok(firstStreak[1] >= 2 && firstStreak[1] >= firstStreak[0]);
      assert.deepEqual(totals[1].slice(5), ['0', '1']);
      assert.equal(
        await mustPsql(database, `select count(*) from public.match_results where source_module in ('manual', 'reta');`),
        '8',
      );
      assert.equal(
        await mustPsql(database, `select count(*) from public.player_match_streak_baselines;`),
        '2',
      );
      assert.equal(
        await mustPsql(database, `select wins from public.players where id = '${player3}';`),
        '0',
      );
      await mustPsql(database, `begin; ${reta(request(9))} rollback;`);
      assert.equal(
        await mustPsql(database, `select count(*) from public.match_results where id = '${request(9)}';`),
        '0',
      );
      assert.equal(
        await mustPsql(database, `select wins from public.players where id = '${player1}';`),
        '6',
      );
      for (const statement of [
        `update public.match_results set notes = 'changed' where id = '${request(1)}';`,
        `delete from public.match_results where id = '${request(5)}';`,
        `insert into public.match_results (id, game_type, source_module)
          values ('${request(11)}', 'Bola 9', 'manual');`,
      ]) {
        const directWrite = await runPsql(database, authenticated(staff, statement));
        assert.notEqual(directWrite.code, 0);
        assert.match(directWrite.stderr, /Los resultados confirmados solo se modifican/);
      }
      await mustPsql(database, authenticated(staff, `
        insert into public.match_results (id, game_type)
          values ('${request(10)}', 'Bola 9');
        update public.match_results set notes = 'legacy' where id = '${request(10)}';
        delete from public.match_results where id = '${request(10)}';
      `));
      const deletePlayer = await runPsql(database, authenticated(staff, `
        begin;
        delete from public.players where id = '${player2}';
        rollback;
      `));
      assert.notEqual(deletePlayer.code, 0, 'deleting a player must not cascade through confirmed results');
      assert.match(deletePlayer.stderr, /No se puede eliminar un jugador con partidas confirmadas/);
      await mustPsql(database, authenticated(staff, `
        begin;
        delete from public.players where id = '${player3}';
        rollback;
      `));
      const staleWrite = await runPsql(
        database,
        authenticated(
          staff.replace(/3$/, '1'),
          `update public.players set wins = 999 where id = '${player1}';`,
        ),
      );
      assert.notEqual(staleWrite.code, 0, 'direct stale stats write must be rejected');
      assert.match(staleWrite.stderr, /Las estadísticas de partidas solo se actualizan/);
      assert.equal(
        await mustPsql(database, `select wins from public.players where id = '${player1}';`),
        '6',
      );
    } finally {
      await mustPsql(
        'postgres',
        `select pg_terminate_backend(pid)
          from pg_stat_activity
          where datname = '${database}' and pid <> pg_backend_pid();
        drop database ${database};`,
      );
    }
  },
);
