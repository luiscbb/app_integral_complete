const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { PGlite } = require('@electric-sql/pglite');

test('player tournament history contains only the authenticated player results', async () => {
  const db = new PGlite();
  try {
    await db.exec(`
      create role authenticated nologin;
      create role anon nologin;
      create schema auth;
      create function auth.uid() returns uuid language sql stable as $$
        select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
      $$;
      create table public.players (
        id uuid primary key, auth_user_id uuid unique, billar_id text, player_code text
      );
      create table public.billar_tournaments (
        id uuid primary key, billar_id text, name text, tournament_format text,
        is_active boolean, created_at timestamptz, updated_at timestamptz,
        entries jsonb, matches jsonb, prizes jsonb
      );
      alter table public.players enable row level security;
      alter table public.billar_tournaments enable row level security;
      insert into public.players values
        ('10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'A', 'PLAYER-A'),
        ('10000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', 'B', 'PLAYER-B');
      grant usage on schema public, auth to authenticated, anon;
      grant select on public.players, public.billar_tournaments to authenticated;
      grant execute on function auth.uid() to authenticated, anon;
    `);
    const ownEntry = {
      id: 'entry-own', registered_player_id: '10000000-0000-4000-8000-000000000001',
      player_code: 'PLAYER-A', name: 'own-private-name',
    };
    const otherEntry = {
      id: 'entry-other', player_code: 'other-private-code', name: 'other-private-name',
    };
    const ownMatch = {
      id: 'match-own', round: 1, match_number: 1, stage: 'bracket',
      player1_id: 'entry-own', player2_id: 'entry-other', winner_entry_id: 'entry-own',
      sets1: 1, sets2: 0,
      points: [
        { entry_id: 'entry-own', method: 'combination', set_number: 1 },
        { entry_id: 'entry-other', method: 'other-private-method', set_number: 1 },
      ],
    };
    const otherMatch = {
      id: 'other-private-match', player1_id: 'entry-other', player2_id: 'third',
      points: [{ entry_id: 'entry-other', method: 'other-private-result' }],
    };
    const insertTournament = (id, billar, entries, matches) => db.query(`
      insert into public.billar_tournaments values
      ($1, $2, 'COPA', 'single', true, now(), now(), $3::jsonb, $4::jsonb, $5::jsonb)
    `, [id, billar, JSON.stringify(entries), JSON.stringify(matches), '["private-prize"]']);
    await insertTournament('30000000-0000-4000-8000-000000000001', 'A', [ownEntry, otherEntry], [ownMatch, otherMatch]);
    await insertTournament('30000000-0000-4000-8000-000000000002', 'B', [ownEntry], [ownMatch]);
    await insertTournament('30000000-0000-4000-8000-000000000003', 'A', [
      { ...ownEntry, id: 'guest', is_guest: true },
      { ...ownEntry, id: 'conflict', registered_player_id: '10000000-0000-4000-8000-000000000002' },
    ], []);
    await insertTournament('30000000-0000-4000-8000-000000000004', 'A', [
      { ...ownEntry, id: 'legacy', registered_player_id: null },
    ], []);
    const sql = fs.readFileSync(
      path.join(__dirname, '..', 'supabase', 'player_tournament_history_partial.sql'),
      'utf8',
    );
    await db.exec(sql);
    await db.exec(sql);
    const grants = (await db.query(`
      select has_function_privilege('authenticated', 'public.list_own_tournament_history()', 'execute') as authenticated,
             has_function_privilege('anon', 'public.list_own_tournament_history()', 'execute') as anon
    `)).rows[0];
    assert.deepEqual(grants, { authenticated: true, anon: false });
    await db.exec(`set role authenticated;
      select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', false);`);
    assert.equal((await db.query('select count(*)::int as count from public.billar_tournaments')).rows[0].count, 0);
    const history = (await db.query('select public.list_own_tournament_history() as history')).rows[0].history;
    assert.equal(history.length, 2);
    const ownHistory = history.find(row => row.id === '30000000-0000-4000-8000-000000000001');
    const legacyHistory = history.find(row => row.id === '30000000-0000-4000-8000-000000000004');
    assert.equal(legacyHistory.matches.length, 0);
    assert.deepEqual(ownHistory.entries, [{ id: 'own', name: '' }]);
    assert.equal(ownHistory.matches.length, 1);
    assert.deepEqual(ownHistory.matches[0].points, [
      { entry_id: 'own', method: 'combination', set_number: 1 },
      { entry_id: 'rival', method: 'rival', set_number: 1 },
    ]);
    assert.equal(ownHistory.matches[0].winner_entry_id, 'own');
    assert.doesNotMatch(JSON.stringify(history), /private|entry-other|entry-own|PLAYER-A/);
    await db.exec('reset role');
    await insertTournament('30000000-0000-4000-8000-000000000005', 'A', [
      ownEntry, { ...ownEntry, id: 'duplicate' },
    ], []);
    await db.exec('set role authenticated');
    await assert.rejects(db.query('select public.list_own_tournament_history()'), /inscripciones duplicadas/);
    await db.exec("select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', false)");
    assert.deepEqual((await db.query('select public.list_own_tournament_history() as history')).rows[0].history, []);
    await db.exec("select set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000003', false)");
    await assert.rejects(db.query('select public.list_own_tournament_history()'), /no pertenece a un jugador/);
    await db.exec("select set_config('request.jwt.claim.sub', '', false)");
    await assert.rejects(db.query('select public.list_own_tournament_history()'), /sesión de jugador/);
  } finally {
    await db.close();
  }
});
