const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { test } = require('node:test');

const container = process.env.STAFF_POSTGRES_DB_CONTAINER;
const database = `stock_concurrency_${process.pid}_${Date.now()}`;
const actorOne = '00000000-0000-0000-0000-000000000001';
const actorTwo = '00000000-0000-0000-0000-000000000002';
const reservationId = '10000000-0000-0000-0000-000000000001';
const serviceId = '20000000-0000-0000-0000-000000000001';
const consumptionId = '30000000-0000-0000-0000-000000000001';
const clientId = '40000000-0000-0000-0000-000000000001';

function runPsql(target, sql) {
  return new Promise((resolve) => {
    const child = spawn(
      process.env.DOCKER_PATH || 'docker',
      ['exec', '-i', container, 'psql', '-U', 'postgres', '-d', target,
        '-v', 'ON_ERROR_STOP=1', '-qAt'],
      { windowsHide: true },
    );
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (chunk) => { stdout += chunk; });
    child.stderr.on('data', (chunk) => { stderr += chunk; });
    child.on('error', (error) => resolve({ code: 1, stdout, stderr: error.message }));
    child.on('close', (code) => resolve({
      code: code ?? 1, stdout: stdout.trim(), stderr: stderr.trim(),
    }));
    child.stdin.on('error', () => {});
    child.stdin.end(`\\set VERBOSITY verbose\n${sql}`);
  });
}

async function mustPsql(target, sql) {
  const result = await runPsql(target, sql);
  assert.equal(result.code, 0, `psql failed:\n${result.stderr}\n${result.stdout}`);
  return result.stdout;
}

async function waitForActivity(applicationName, condition) {
  const deadline = Date.now() + 10000;
  while (Date.now() < deadline) {
    const count = await mustPsql(database, `
      select count(*) from pg_stat_activity
      where datname = current_database()
        and application_name = '${applicationName}' and ${condition};
    `);
    if (count === '1') return;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  assert.fail(`No se observó la actividad esperada: ${applicationName}`);
}

test(
  'real PostgreSQL serializes reservations across quick sale, tables and accounts',
  { skip: !container && 'Set STAFF_POSTGRES_DB_CONTAINER to run this integration test.' },
  async () => {
    await mustPsql('postgres', `create database ${database};`);
    try {
      await mustPsql(database, `
        create schema auth;
        create function auth.uid() returns uuid language sql stable as $$
          select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
        $$;
        grant usage on schema public, auth to authenticated;
        create table public.business_memberships (
          user_id uuid not null, billar_id text not null, role text not null,
          is_active boolean not null, allowed_modules text[] not null
        );
        create function public.has_billar_role(b text, r text[]) returns boolean
        language sql stable security definer set search_path = public, pg_temp as $$
          select exists (select 1 from public.business_memberships m
            where m.user_id = auth.uid() and m.billar_id = b and m.is_active
              and m.role = any(r))
        $$;
        create function public.has_staff_module_access(b text, requested_module text)
        returns boolean language sql stable security definer
        set search_path = public, pg_temp as $$
          select exists (select 1 from public.business_memberships m
            where m.user_id = auth.uid() and m.billar_id = b and m.is_active
              and (m.role = 'admin' or requested_module = any(m.allowed_modules)))
        $$;
        create function public.staff_table_require_permission(b text, requested_module text)
        returns void language plpgsql security definer set search_path = public, pg_temp as $$
        begin
          if not public.has_staff_module_access(b, requested_module) then
            raise exception 'Sin permiso' using errcode = '42501';
          end if;
        end $$;
        create table public.products (
          id bigint primary key, billar_id text not null, name text not null,
          is_active boolean not null default true, is_promo integer not null default 0,
          parent_id bigint, pieces_per_unit integer not null default 1,
          stock double precision not null, price double precision not null default 1
        );
        create table public.promo_items (
          parent_id bigint not null, child_id bigint not null, quantity integer not null
        );
        create table public.personal_customer_accounts (
          billar_id text not null, client_key text not null,
          client_name text not null default '', items jsonb not null default '[]',
          actor_id uuid, updated_at timestamptz not null default now(),
          primary key (billar_id, client_key)
        );
        create table public.personal_clients (
          billar_id text not null, client_id text not null,
          is_active boolean not null default true, primary key (billar_id, client_id)
        );
        create table public.billiard_tables (
          id bigint not null, billar_id text not null, is_occupied integer not null,
          is_deleted integer not null default 0, orders text,
          primary key (billar_id, id)
        );
        create table public.staff_table_service_requests (
          service_id uuid primary key, billar_id text not null, table_id bigint not null,
          state text not null, actor_id uuid, table_type text
        );
        create table public.staff_table_service_consumptions (
          request_id uuid primary key, billar_id text not null, service_id uuid not null,
          product_id bigint not null, quantity double precision not null,
          actor_id uuid, product_name text, price double precision,
          recorded_at timestamptz, late boolean not null default false
        );
        create table public.billar_settings (
          billar_id text primary key, allow_negative_stock_sales boolean not null default false
        );
        insert into public.business_memberships values
          ('${actorOne}', 'B', 'manager', true, array['quick_sale']),
          ('${actorTwo}', 'B', 'manager', true,
           array['personal_account','personal_account_consume','billiard_tables',
                 'billiard_tables_consume','dine_in','dine_in_consume']);
        insert into public.products (id,billar_id,name,is_promo,parent_id,pieces_per_unit,stock)
          values (1,'B','Base',0,null,1,10), (2,'B','Complemento',0,null,1,10),
                 (3,'B','Promoción',1,null,1,0), (4,'B','Caja',0,1,6,0);
        insert into public.promo_items values (3,1,1),(3,2,1);
        insert into public.billar_settings values ('B',false);
        insert into public.personal_clients values ('B','${clientId}',true);
      `);
      for (const file of [
        'staff_global_stock_partial.sql',
        'staff_global_stock_personal_partial.sql',
        'staff_global_stock_table_partial.sql',
      ]) {
        await mustPsql(database, fs.readFileSync(
          path.join(__dirname, '..', 'supabase', file), 'utf8',
        ));
      }

      for (const kind of ['account', 'Billar', 'Comanda']) {
        await mustPsql(database, `
          delete from public.staff_table_service_consumptions;
          delete from public.staff_table_service_requests;
          delete from public.personal_customer_accounts;
          delete from public.staff_quick_sale_stock_reservations;
          insert into public.staff_table_service_requests
            (service_id,billar_id,table_id,state,actor_id,table_type)
          values ('${serviceId}','B',1,'active','${actorTwo}',
                  '${kind === 'account' ? 'Billar' : kind}');
        `);
        const first = runPsql(database, `
          set application_name = 'stock_first';
          set role authenticated;
          select set_config('request.jwt.claim.sub', '${actorOne}', false);
          begin;
          select public.staff_quick_sale_stock_reserve(
            '${reservationId}', 'B', '[{"product_id":3,"quantity":6}]'::jsonb);
          select pg_sleep(${kind === 'account' ? 10 : 5});
          commit;
        `);
        await waitForActivity('stock_first', "wait_event = 'PgSleep'");
        const operation = kind === 'account'
          ? `select public.staff_personal_save_account(
              'B','client:${clientId}','CLIENTE',
              '[{"product_id":1,"quantity":6,"price":1}]'::jsonb);`
          : `select public.staff_table_add_consumption(
              '${consumptionId}','B','${serviceId}','${kind}',4,'Caja',
              1,1,'2026-01-01T00:00:00Z'::timestamptz);`;
        const second = runPsql(database, `
          set application_name = 'stock_second';
          set role authenticated;
          select set_config('request.jwt.claim.sub', '${actorTwo}', false);
          ${operation}
        `);
        await waitForActivity('stock_second', "wait_event_type = 'Lock'");
        let reader;
        if (kind === 'account') {
          reader = runPsql(database, `
            set application_name = 'stock_reader';
            set role authenticated;
            select set_config('request.jwt.claim.sub', '${actorTwo}', false);
            select product_id || ':' || reserved_quantity
            from public.staff_stock_reserved_other_quantities('B','all',null);
          `);
          await waitForActivity('stock_reader', "wait_event_type = 'Lock'");
        }
        const [accepted, rejected, snapshot] = await Promise.all([
          first, second, reader,
        ]);
        assert.equal(accepted.code, 0, accepted.stderr);
        assert.notEqual(rejected.code, 0);
        assert.match(rejected.stderr, /PST04/);
        if (reader) {
          assert.equal(snapshot.code, 0, snapshot.stderr);
          assert.deepEqual(snapshot.stdout.split('\n').slice(-2), ['1:6', '2:6']);
        }
        assert.equal(await mustPsql(database, `
          select (select count(*) from public.staff_quick_sale_stock_reservations),
                 (select count(*) from public.personal_customer_accounts),
                 (select count(*) from public.staff_table_service_consumptions),
                 (select stock from public.products where id = 1);
        `), '1|0|0|10');
        const ownerView = await mustPsql(database, `
          set role authenticated;
          select set_config('request.jwt.claim.sub', '${actorOne}', false);
          select count(*) from public.staff_stock_reserved_other_quantities(
            'B','quick_sale','${reservationId}');
        `);
        assert.equal(ownerView.split('\n').at(-1), '0');
        const otherView = await mustPsql(database, `
          set role authenticated;
          select set_config('request.jwt.claim.sub', '${actorTwo}', false);
          select product_id || ':' || reserved_quantity
          from public.staff_stock_reserved_other_quantities('B','all',null);
        `);
        assert.deepEqual(otherView.split('\n').slice(-2), ['1:6', '2:6']);
      }
      await mustPsql(database, `
        delete from public.staff_quick_sale_stock_reservations;
        update public.products set stock=10 where id=1;
        insert into public.staff_quick_sale_stock_reservations
          (reservation_id,billar_id,actor_id,items,updated_at,expires_at)
        values ('${reservationId}','B','${actorOne}',
          '[{"product_id":1,"quantity":4}]'::jsonb,
          clock_timestamp(),clock_timestamp()+interval '15 minutes');
        alter function public.staff_stock_requirements(text,bigint,double precision)
          rename to fixture_original_stock_requirements;
        create function public.staff_stock_requirements(text,bigint,double precision)
        returns table (product_id bigint, quantity double precision)
        language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp
        as $$
        begin
          perform pg_sleep(10);
          return query select r.product_id, r.quantity
            from public.fixture_original_stock_requirements($1,$2,$3) r;
        end $$;
      `);
      const coherentReader = runPsql(database, `
        set application_name = 'stock_snapshot_mvcc';
        set role authenticated;
        select set_config('request.jwt.claim.sub', '${actorOne}', false);
        select physical_stock || ':' || reserved_quantity
        from public.staff_stock_global_snapshot('B') where product_id=1;
      `);
      await waitForActivity('stock_snapshot_mvcc', "wait_event = 'PgSleep'");
      await mustPsql(database, `
        begin;
        update public.products set stock=4 where id=1;
        update public.staff_quick_sale_stock_reservations
          set items='[{"product_id":1,"quantity":6}]'::jsonb
          where reservation_id='${reservationId}';
        commit;
      `);
      const previousSnapshot = await coherentReader;
      assert.equal(previousSnapshot.code, 0, previousSnapshot.stderr);
      assert.equal(previousSnapshot.stdout.split('\n').at(-1), '10:4');
      const currentSnapshot = await mustPsql(database, `
        set role authenticated;
        select set_config('request.jwt.claim.sub', '${actorOne}', false);
        select physical_stock || ':' || reserved_quantity
        from public.staff_stock_global_snapshot('B') where product_id=1;
      `);
      assert.equal(currentSnapshot.split('\n').at(-1), '4:6');

      const otherReservation = '10000000-0000-0000-0000-000000000002';
      await mustPsql(database, `
        update public.products set stock=10 where id=1;
        update public.staff_quick_sale_stock_reservations
          set items='[{"product_id":1,"quantity":4}]'::jsonb
          where reservation_id='${reservationId}';
        insert into public.staff_quick_sale_stock_reservations
          (reservation_id,billar_id,actor_id,items,updated_at,expires_at)
        values ('${otherReservation}','B','${actorTwo}',
          '[{"product_id":1,"quantity":2}]'::jsonb,
          clock_timestamp(),clock_timestamp()+interval '15 minutes');
        create or replace function public.staff_stock_requirements(text,bigint,double precision)
        returns table (product_id bigint, quantity double precision)
        language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp
        as $$
        begin
          perform pg_sleep(2);
          return query select r.product_id, r.quantity
            from public.fixture_original_stock_requirements($1,$2,$3) r;
        end $$;
      `);
      const contextReader = runPsql(database, `
        set application_name = 'stock_context_mvcc';
        set role authenticated;
        select set_config('request.jwt.claim.sub', '${actorOne}', false);
        select physical_stock || ':' || reserved_quantity
        from public.staff_stock_context_snapshot('B','quick_sale','${reservationId}')
        where product_id=1;
      `);
      await waitForActivity('stock_context_mvcc', "wait_event = 'PgSleep'");
      await mustPsql(database, `
        begin;
        update public.products set stock=4 where id=1;
        update public.staff_quick_sale_stock_reservations
          set items='[{"product_id":1,"quantity":6}]'::jsonb
          where reservation_id='${reservationId}';
        update public.staff_quick_sale_stock_reservations
          set items='[{"product_id":1,"quantity":3}]'::jsonb
          where reservation_id='${otherReservation}';
        commit;
      `);
      const previousContext = await contextReader;
      assert.equal(previousContext.code, 0, previousContext.stderr);
      assert.equal(previousContext.stdout.split('\n').at(-1), '10:2');
      const currentContext = await mustPsql(database, `
        set role authenticated;
        select set_config('request.jwt.claim.sub', '${actorOne}', false);
        select physical_stock || ':' || reserved_quantity
        from public.staff_stock_context_snapshot('B','quick_sale','${reservationId}')
        where product_id=1;
      `);
      assert.equal(currentContext.split('\n').at(-1), '4:3');

      const lockHolder = runPsql(database, `
        set application_name = 'stock_permission_holder';
        begin;
        select pg_advisory_xact_lock(hashtext('B'));
        select pg_sleep(5);
        commit;
      `);
      await waitForActivity('stock_permission_holder', "wait_event = 'PgSleep'");
      const waitingReader = runPsql(database, `
        set application_name = 'stock_permission_reader';
        set role authenticated;
        select set_config('request.jwt.claim.sub', '${actorOne}', false);
        select * from public.staff_stock_context_snapshot('B','all',null);
      `);
      await waitForActivity('stock_permission_reader', "wait_event_type = 'Lock'");
      await mustPsql(database, `
        update public.business_memberships set is_active=false
        where user_id='${actorOne}' and billar_id='B';
      `);
      const [held, denied] = await Promise.all([lockHolder, waitingReader]);
      assert.equal(held.code, 0, held.stderr);
      assert.notEqual(denied.code, 0);
      assert.match(denied.stderr, /42501/);
    } finally {
      await mustPsql('postgres', `drop database ${database} with (force);`);
    }
  },
);
