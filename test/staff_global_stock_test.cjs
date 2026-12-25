const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { PGlite } = require('@electric-sql/pglite');

const actorOne = '00000000-0000-0000-0000-000000000001';
const actorTwo = '00000000-0000-0000-0000-000000000002';

test('global stock requirements share promo and presentation components', async () => {
  const db = new PGlite();
  try {
    await db.exec(`
      create role authenticated nologin;
      create role anon nologin;
      create schema auth;
      create function auth.uid() returns uuid language sql stable as $$
        select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
      $$;
      create table public.business_memberships (
        user_id uuid not null, billar_id text not null, role text not null,
        is_active boolean not null default true,
        allowed_modules text[] not null default '{}'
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
      returns void language plpgsql security definer
      set search_path = public, pg_temp as $$
      begin
        if not public.has_staff_module_access(b, requested_module) then
          raise exception 'Sin permiso para esta operación de servicio.' using errcode = '42501';
        end if;
      end;
      $$;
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
        client_name text not null default '',
        items jsonb not null default '[]'::jsonb, actor_id uuid,
        updated_at timestamptz not null default now(),
        primary key (billar_id, client_key)
      );
      create table public.personal_clients (
        billar_id text not null, client_id text not null,
        is_active boolean not null default true,
        primary key (billar_id, client_id)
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
        actor_id uuid, product_name text, price double precision, recorded_at timestamptz,
        late boolean not null default false
      );
      create table public.billar_settings (
        billar_id text primary key,
        allow_negative_stock_sales boolean not null default false
      );
      insert into public.business_memberships values
        ('${actorOne}', 'B', 'manager', true,
          array['quick_sale', 'personal_account', 'personal_account_consume',
            'billiard_tables', 'billiard_tables_consume', 'dine_in', 'dine_in_consume']),
        ('${actorTwo}', 'B', 'manager', true,
          array['quick_sale', 'personal_account', 'personal_account_consume',
            'billiard_tables', 'billiard_tables_consume', 'dine_in', 'dine_in_consume']);
      insert into public.products (id, billar_id, name, is_promo, parent_id,
        pieces_per_unit, stock) values
        (1, 'B', 'Coca-Cola', 0, null, 1, 18),
        (2, 'B', 'Adobadas', 0, null, 1, 20),
        (3, 'B', 'Promo 1+1', 1, null, 1, 0),
        (4, 'B', 'Caja Coca-Cola', 0, 1, 6, 0);
      insert into public.promo_items values (3, 1, 1), (3, 2, 1);
      insert into public.billar_settings values ('B', false);
      insert into public.personal_clients values
        ('B', '40000000-0000-0000-0000-000000000001', true);
    `);

    const migration = fs.readFileSync(
      path.join(__dirname, '..', 'supabase', 'staff_global_stock_partial.sql'),
      'utf8',
    );
    await db.exec(migration);
    await db.exec(migration);
    await db.exec(fs.readFileSync(
      path.join(__dirname, '..', 'supabase', 'staff_global_stock_personal_partial.sql'),
      'utf8',
    ));
    await db.exec(fs.readFileSync(
      path.join(__dirname, '..', 'supabase', 'staff_global_stock_table_partial.sql'),
      'utf8',
    ));
    assert.equal(
      (await db.query(
        `select has_function_privilege(
           'authenticated', 'public.staff_stock_assert_change(text,jsonb,jsonb)', 'execute'
         ) as allowed`,
      )).rows[0].allowed,
      false,
    );
    assert.equal(
      (await db.query(
        `select has_function_privilege(
           'authenticated', 'public.staff_stock_reservation_lines(text,timestamp with time zone)', 'execute'
         ) as allowed`,
      )).rows[0].allowed,
      false,
    );
    assert.equal(
      (await db.query(
        `select has_function_privilege(
           'authenticated', 'public.staff_stock_context_quantities(text,text,text)', 'execute'
         ) as allowed`,
      )).rows[0].allowed,
      false,
    );
    assert.equal(
      (await db.query(
        `select has_function_privilege(
           'anon', 'public.staff_personal_save_account(text,text,text,jsonb)', 'execute'
         ) as allowed`,
      )).rows[0].allowed,
      false,
    );
    assert.equal(
      (await db.query(
        `select has_function_privilege(
           'anon',
           'public.staff_table_cancel_unconfirmed_consumption(uuid,text,uuid,text,bigint,text,double precision,double precision,timestamptz)',
           'execute'
         ) as allowed`,
      )).rows[0].allowed,
      false,
    );
    assert.equal(
      (await db.query(
        `select has_table_privilege(
           'authenticated', 'public.staff_table_consumption_cancellations', 'select'
         ) as allowed`,
      )).rows[0].allowed,
      false,
    );

    const promo = await db.query(
      `select * from public.staff_stock_requirements('B', 3, 1) order by product_id`,
    );
    assert.deepEqual(promo.rows, [
      { product_id: 1, quantity: 1 },
      { product_id: 2, quantity: 1 },
    ]);
    const packageStock = await db.query(
      `select * from public.staff_stock_requirements('B', 4, 1)`,
    );
    assert.deepEqual(packageStock.rows, [{ product_id: 1, quantity: 6 }]);

    await db.query(
      `insert into public.personal_customer_accounts (billar_id, client_key, items)
       values ('B', 'client:one', '[{"product_id":3,"quantity":2}]'::jsonb)`,
    );
    await db.query(
      `insert into public.billiard_tables (id, billar_id, is_occupied, orders)
       values (1, 'B', 1, '[{"productId":4,"quantity":1}]')`,
    );
    await db.query(
      `select set_config('request.jwt.claim.sub', $1, false)`,
      [actorOne],
    );
    const reservations = await db.query(
      `select * from public.staff_stock_reserved_quantities('B') order by product_id`,
    );
    assert.deepEqual(reservations.rows, [
      { product_id: 1, reserved_quantity: 8 },
      { product_id: 2, reserved_quantity: 2 },
    ]);
    await db.exec(`
      insert into public.products (id,billar_id,name,stock) values
        (5,'B','Sin reservar',7), (6,'otro','Ajeno',11);
    `);
    const snapshot = () => db.query(
      `select * from public.staff_stock_global_snapshot('B')`,
    );
    assert.deepEqual((await snapshot()).rows, [
      { product_id: 1, physical_stock: 18, reserved_quantity: 8 },
      { product_id: 2, physical_stock: 20, reserved_quantity: 2 },
      { product_id: 5, physical_stock: 7, reserved_quantity: 0 },
    ]);
    await db.exec(`set role authenticated`);
    assert.deepEqual((await snapshot()).rows[0], {
      product_id: 1, physical_stock: 18, reserved_quantity: 8,
    });
    assert.deepEqual(
      (await db.query(
        `select * from public.staff_stock_context_snapshot('B','all',null)`,
      )).rows,
      (await snapshot()).rows,
    );
    await assert.rejects(
      db.query(`select * from public.staff_stock_global_snapshot('otro')`),
      (error) => error.code === '42501',
    );
    await db.exec(`reset role; set role anon`);
    await assert.rejects(snapshot(), /permission denied/i);
    await db.exec(`reset role`);
    await db.query(
      `insert into public.business_memberships values ($1,'empty','manager',true,array['quick_sale'])`,
      [actorOne],
    );
    assert.deepEqual(
      (await db.query(
        `select * from public.staff_stock_context_snapshot('empty','all',null)`,
      )).rows,
      [],
    );
    await assert.rejects(
      db.query(`select * from public.staff_stock_context_snapshot('empty','owner_table','1')`),
      (error) => error.code === '42501',
    );
    await db.exec(`update public.products set stock='Infinity' where id=5`);
    await assert.rejects(snapshot(), (error) => error.code === 'PST01');
    await db.exec(`delete from public.products where id in (5,6)`);

    const ownReservation = '10000000-0000-0000-0000-000000000099';
    const ownService = '20000000-0000-0000-0000-000000000099';
    const admin = '00000000-0000-0000-0000-000000000003';
    const otherReservations = async (context, contextId) =>
      (await db.query(
        `select * from public.staff_stock_reserved_other_quantities('B', $1, $2)`,
        [context, contextId],
      )).rows;
    const contextSnapshot = async (context, contextId) =>
      (await db.query(
        `select * from public.staff_stock_context_snapshot('B', $1, $2)`,
        [context, contextId],
      )).rows;
    await db.query(
      `update public.personal_customer_accounts set actor_id=$1
       where billar_id='B' and client_key='client:one'`, [actorOne],
    );
    await db.query(
      `insert into public.business_memberships values ($1,'B','admin',true,'{}')`,
      [admin],
    );
    await db.query(
      `select public.staff_quick_sale_stock_reserve($1,'B',$2::jsonb)`,
      [ownReservation, '[{"product_id":1,"quantity":2}]'],
    );
    assert.deepEqual(await otherReservations('all', null), [
      { product_id: 1, reserved_quantity: 10 },
      { product_id: 2, reserved_quantity: 2 },
    ]);
    assert.deepEqual(await otherReservations('quick_sale', ownReservation), reservations.rows);
    assert.deepEqual(await contextSnapshot('quick_sale', ownReservation), [
      { product_id: 1, physical_stock: 18, reserved_quantity: 8 },
      { product_id: 2, physical_stock: 20, reserved_quantity: 2 },
    ]);
    assert.deepEqual(await contextSnapshot('all', null), [
      { product_id: 1, physical_stock: 18, reserved_quantity: 10 },
      { product_id: 2, physical_stock: 20, reserved_quantity: 2 },
    ]);
    assert.deepEqual(await otherReservations('personal_account', 'client:one'), [
      { product_id: 1, reserved_quantity: 8 },
    ]);
    assert.deepEqual(await contextSnapshot('personal_account', 'client:one'), [
      { product_id: 1, physical_stock: 18, reserved_quantity: 8 },
      { product_id: 2, physical_stock: 20, reserved_quantity: 0 },
    ]);
    await db.exec(`
      update public.personal_customer_accounts
      set items='[{"product_id":3,"quantity":0}]'::jsonb
      where billar_id='B' and client_key='client:one';
    `);
    await assert.rejects(
      otherReservations('personal_account', 'client:one'),
      (error) => error.code === 'PST01',
    );
    await assert.rejects(
      contextSnapshot('personal_account', 'client:one'),
      (error) => error.code === 'PST01',
    );
    await db.exec(`
      update public.personal_customer_accounts
      set items='[{"product_id":3,"quantity":2}]'::jsonb
      where billar_id='B' and client_key='client:one';
    `);
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [actorTwo]);
    await assert.rejects(otherReservations('quick_sale', ownReservation), /no está disponible/);
    await assert.rejects(otherReservations('personal_account', 'client:one'), /no está disponible/);
    await assert.rejects(otherReservations('owner_table', '1'), /no está disponible/);
    await assert.rejects(contextSnapshot('quick_sale', ownReservation), /no está disponible/);
    await assert.rejects(contextSnapshot('personal_account', 'client:one'), /no está disponible/);
    await assert.rejects(
      db.query(`select * from public.staff_stock_reserved_other_quantities('other','all',null)`),
      (error) => error.code === '42501',
    );
    await db.query(
      `update public.business_memberships
       set allowed_modules = array_append(allowed_modules,'personal_account_view_all')
       where user_id=$1 and billar_id='B'`, [actorTwo],
    );
    assert.deepEqual(await otherReservations('personal_account', 'client:one'), [
      { product_id: 1, reserved_quantity: 8 },
    ]);
    await db.query(
      `update public.business_memberships
       set allowed_modules = array_remove(allowed_modules,'personal_account_view_all')
       where user_id=$1 and billar_id='B'`, [actorTwo],
    );
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [admin]);
    assert.deepEqual(await otherReservations('owner_table', '1'), [
      { product_id: 1, reserved_quantity: 4 },
      { product_id: 2, reserved_quantity: 2 },
    ]);
    assert.deepEqual(await contextSnapshot('owner_table', '1'), [
      { product_id: 1, physical_stock: 18, reserved_quantity: 4 },
      { product_id: 2, physical_stock: 20, reserved_quantity: 2 },
    ]);
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [actorOne]);
    await db.exec(`
      insert into public.staff_table_service_requests
        (service_id,billar_id,table_id,state,actor_id,table_type)
      values ('${ownService}','B',2,'active','${actorOne}','Billar');
      insert into public.staff_table_service_consumptions
        (request_id,billar_id,service_id,product_id,quantity,late)
      values ('30000000-0000-0000-0000-000000000099','B','${ownService}',3,2,false),
             ('30000000-0000-0000-0000-000000000098','B','${ownService}',1,5,true);
    `);
    assert.deepEqual(await otherReservations('table_service', ownService), [
      { product_id: 1, reserved_quantity: 10 },
      { product_id: 2, reserved_quantity: 2 },
    ]);
    assert.deepEqual(await contextSnapshot('table_service', ownService), [
      { product_id: 1, physical_stock: 18, reserved_quantity: 10 },
      { product_id: 2, physical_stock: 20, reserved_quantity: 2 },
    ]);
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [actorTwo]);
    await assert.rejects(otherReservations('table_service', ownService), /no está disponible/);
    await assert.rejects(otherReservations('table_service', 'not-a-uuid'), /no está disponible/);
    await assert.rejects(otherReservations('all', 'unexpected'), /no es válido/);
    await db.query(
      `update public.business_memberships
       set allowed_modules = array_append(allowed_modules,'billiard_tables_view_all')
       where user_id=$1 and billar_id='B'`, [actorTwo],
    );
    await db.exec(`set role authenticated`);
    assert.deepEqual(await otherReservations('table_service', ownService), [
      { product_id: 1, reserved_quantity: 10 },
      { product_id: 2, reserved_quantity: 2 },
    ]);
    await db.exec(`reset role`);
    await db.query(
      `update public.staff_table_service_requests set table_id=1 where service_id=$1`,
      [ownService],
    );
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [admin]);
    await assert.rejects(otherReservations('owner_table', '1'), /no está disponible/);
    await db.query(
      `update public.staff_table_service_requests set table_id=2 where service_id=$1`,
      [ownService],
    );
    await db.exec(`set role anon`);
    await assert.rejects(otherReservations('all', null), /permission denied/i);
    await assert.rejects(contextSnapshot('all', null), /permission denied/i);
    await db.exec(`reset role`);
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [actorOne]);
    await db.exec(`
      delete from public.staff_table_service_consumptions where service_id='${ownService}';
      delete from public.staff_table_service_requests where service_id='${ownService}';
      update public.personal_customer_accounts set actor_id=null
        where billar_id='B' and client_key='client:one';
      update public.staff_quick_sale_stock_reservations
        set expires_at=clock_timestamp()-interval '1 second'
        where reservation_id='${ownReservation}';
    `);
    assert.deepEqual(await otherReservations('quick_sale', ownReservation), reservations.rows);
    assert.deepEqual(await contextSnapshot('quick_sale', ownReservation), [
      { product_id: 1, physical_stock: 18, reserved_quantity: 8 },
      { product_id: 2, physical_stock: 20, reserved_quantity: 2 },
    ]);
    assert.deepEqual(
      await contextSnapshot('quick_sale', '10000000-0000-0000-0000-000000000098'),
      await contextSnapshot('all', null),
    );
    await db.query(
      `delete from public.staff_quick_sale_stock_reservations where reservation_id=$1`,
      [ownReservation],
    );

    await db.exec(`
      insert into public.staff_table_service_requests
        (service_id, billar_id, table_id, state)
      values ('20000000-0000-0000-0000-000000000001', 'B', 1, 'conflict');
      insert into public.staff_table_service_consumptions
        (request_id, billar_id, service_id, product_id, quantity)
      values ('30000000-0000-0000-0000-000000000001', 'B',
        '20000000-0000-0000-0000-000000000001', 3, 2);
    `);
    const withConflict = await db.query(
      `select * from public.staff_stock_reserved_quantities('B') order by product_id`,
    );
    assert.deepEqual(withConflict.rows, [
      { product_id: 1, reserved_quantity: 10 },
      { product_id: 2, reserved_quantity: 4 },
    ]);

    await db.exec(`
      insert into public.staff_table_service_requests
        (service_id, billar_id, table_id, state)
      values ('20000000-0000-0000-0000-000000000002', 'B', 1, 'active');
      insert into public.staff_table_service_consumptions
        (request_id, billar_id, service_id, product_id, quantity)
      values ('30000000-0000-0000-0000-000000000002', 'B',
        '20000000-0000-0000-0000-000000000002', 1, 3);
    `);
    const withActiveAndConflict = await db.query(
      `select * from public.staff_stock_reserved_quantities('B') order by product_id`,
    );
    assert.deepEqual(withActiveAndConflict.rows, [
      { product_id: 1, reserved_quantity: 7 },
      { product_id: 2, reserved_quantity: 4 },
    ]);
    await db.exec(`
      delete from public.staff_table_service_consumptions;
      delete from public.staff_table_service_requests;
    `);

    const reservationOne = '10000000-0000-0000-0000-000000000001';
    const reservationTwo = '10000000-0000-0000-0000-000000000002';
    const accountKey = 'client:40000000-0000-0000-0000-000000000001';
    const accountItems = (quantity) => JSON.stringify([
      { product_id: 3, quantity, price: 1 },
    ]);
    const saveAccount = (items) => db.query(
      `select public.staff_personal_save_account('B', $1, 'CLIENTE', $2::jsonb)`,
      [accountKey, items],
    );
    const activeService = '20000000-0000-0000-0000-000000000003';
    const conflictService = '20000000-0000-0000-0000-000000000004';
    const closedService = '20000000-0000-0000-0000-000000000005';
    await db.query(
      `insert into public.staff_table_service_requests
        (service_id,billar_id,table_id,state,actor_id,table_type)
       values ($1,'B',2,'active',$4,'Billar'),
              ($2,'B',1,'conflict',$4,'Billar'),
              ($3,'B',3,'closed',$4,'Comanda')`,
      [activeService, conflictService, closedService, actorOne],
    );
    const addConsumption = async (id, serviceId, tableType, quantity) =>
      (await db.query(
        `select public.staff_table_add_consumption(
           $1,'B',$2,$3,3,'Promo 1+1',$4,1,'2026-01-01T00:00:00Z'::timestamptz
         ) as data`,
        [id, serviceId, tableType, quantity],
      )).rows[0].data;
    const cancelConsumption = async (id, serviceId, tableType, quantity) =>
      (await db.query(
        `select public.staff_table_cancel_unconfirmed_consumption(
           $1,'B',$2,$3,3,'Promo 1+1',$4,1,'2026-01-01T00:00:00Z'::timestamptz
         ) as data`,
        [id, serviceId, tableType, quantity],
      )).rows[0].data;
    const firstItem = '30000000-0000-0000-0000-000000000003';
    const nextItem = '30000000-0000-0000-0000-000000000004';
    const confirmed = await addConsumption(firstItem, activeService, 'Billar', 2);
    assert.deepEqual(await addConsumption(firstItem, activeService, 'Billar', 2), confirmed);
    await assert.rejects(
      addConsumption(firstItem, activeService, 'Billar', 3),
      /identificador de consumo ya fue utilizado/,
    );
    await assert.rejects(
      addConsumption(nextItem, activeService, 'Billar', 9),
      /Existencias insuficientes/,
    );
    assert.equal(
      (await cancelConsumption(firstItem, activeService, 'Billar', 2)).status,
      'confirmed',
    );
    const cancelled = await cancelConsumption(nextItem, activeService, 'Billar', 9);
    assert.equal(cancelled.status, 'cancelled');
    assert.deepEqual(await cancelConsumption(nextItem, activeService, 'Billar', 9), cancelled);
    await assert.rejects(
      cancelConsumption(nextItem, activeService, 'Billar', 8),
      /identificador de consumo ya fue utilizado/,
    );
    assert.equal(
      (await db.query(
        `select quantity from public.staff_table_consumption_cancellations where request_id = $1`,
        [nextItem],
      )).rows[0].quantity,
      9,
    );
    await assert.rejects(
      addConsumption(nextItem, activeService, 'Billar', 1),
      /consumo fue retirado tras revisión/,
    );
    assert.equal(
      (await db.query(`select count(*)::int as n from public.staff_table_service_consumptions`))
        .rows[0].n,
      1,
    );
    await db.query(
      `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
      [reservationOne, '[{"product_id":3,"quantity":8}]'],
    );
    await assert.rejects(saveAccount(accountItems(1)), /Existencias insuficientes/);
    await db.query(
      `select public.staff_quick_sale_stock_reserve($1, 'B', '[]'::jsonb)`,
      [reservationOne],
    );
    const rejectedConflictItem = '30000000-0000-0000-0000-000000000005';
    await assert.rejects(
      addConsumption(rejectedConflictItem, conflictService, 'Billar', 20),
      error => error.code === 'PST04',
    );
    assert.equal(
      (await db.query(
        `select count(*)::int as n from public.staff_table_service_consumptions
         where request_id = $1`,
        [rejectedConflictItem],
      )).rows[0].n,
      0,
    );
    const conflictItem = '30000000-0000-0000-0000-000000000007';
    const confirmedConflict = await addConsumption(
      conflictItem, conflictService, 'Billar', 1,
    );
    assert.equal(confirmedConflict.service_state, 'conflict');
    await db.query(`update public.products set stock = 0 where id = 1`);
    assert.deepEqual(
      await addConsumption(conflictItem, conflictService, 'Billar', 1),
      confirmedConflict,
    );
    await db.query(`update public.products set stock = 18 where id = 1`);
    const lateItem = '30000000-0000-0000-0000-000000000006';
    assert.equal((await addConsumption(lateItem, closedService, 'Comanda', 20)).late, true);
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [actorTwo]);
    await assert.rejects(
      addConsumption(firstItem, activeService, 'Billar', 2),
      /servicio no está disponible/,
    );
    await assert.rejects(
      cancelConsumption(nextItem, activeService, 'Billar', 9),
      /servicio no está disponible/,
    );
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [actorOne]);
    await db.exec(`
      delete from public.staff_table_service_consumptions;
      delete from public.staff_table_service_requests;
    `);

    await saveAccount(accountItems(3));
    await saveAccount(accountItems(3));
    await assert.rejects(
      db.query(
        `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
        [reservationOne, '[{"product_id":3,"quantity":8}]'],
      ),
      /Existencias insuficientes/,
    );
    await saveAccount(accountItems(2));
    await assert.rejects(saveAccount(accountItems(11)), /Existencias insuficientes/);
    assert.deepEqual(
      (await db.query(
        `select items from public.personal_customer_accounts
         where billar_id = 'B' and client_key = $1`,
        [accountKey],
      )).rows[0].items,
      [{ product_id: 3, quantity: 2, price: 1 }],
    );
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [actorTwo]);
    await assert.rejects(saveAccount('[]'), /pertenece a otro personal/);
    await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [actorOne]);
    await saveAccount(JSON.stringify([{ product_id: 1, quantity: 4, price: 1 }]));
    assert.deepEqual(
      (await db.query(
        `select * from public.staff_stock_reserved_quantities('B') order by product_id`,
      )).rows,
      [
        { product_id: 1, reserved_quantity: 12 },
        { product_id: 2, reserved_quantity: 2 },
      ],
    );
    await saveAccount(accountItems(2));
    await db.query(`update public.products set is_active = false where id = 3`);
    await saveAccount('[]');
    await db.query(`update public.products set is_active = true where id = 3`);
    assert.equal(
      (await db.query(`select stock from public.products where id = 1`)).rows[0].stock,
      18,
    );

    await db.query(
      `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
      [reservationOne, '[{"product_id":3,"quantity":8}]'],
    );
    await db.query(
      `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
      [reservationOne, '[{"product_id":3,"quantity":8}]'],
    );
    await assert.rejects(
      db.query(
        `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
        [reservationOne, '[{"product_id":3,"quantity":11}]'],
      ),
      /Existencias insuficientes/,
    );
    assert.deepEqual(
      (await db.query(
        `select items from public.staff_quick_sale_stock_reservations
         where reservation_id = $1`,
        [reservationOne],
      )).rows[0].items,
      [{ product_id: 3, quantity: 8 }],
    );
    await db.query(
      `insert into public.personal_customer_accounts (billar_id, client_key, items)
       values ('B', 'client:extra', '[{"product_id":1,"quantity":6}]'::jsonb)`,
    );
    await db.query(
      `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
      [reservationOne, '[{"product_id":3,"quantity":7}]'],
    );
    await assert.rejects(
      db.query(
        `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
        [reservationOne, '[{"product_id":3,"quantity":8}]'],
      ),
      /Existencias insuficientes/,
    );
    await db.query(
      `delete from public.personal_customer_accounts
       where billar_id = 'B' and client_key = 'client:extra'`,
    );
    await db.query(
      `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
      [reservationOne, '[{"product_id":3,"quantity":8}]'],
    );
    const expiry = await db.query(
      `select expires_at > clock_timestamp() + interval '14 minutes'
          and expires_at <= clock_timestamp() + interval '15 minutes'
          as expires_after_fifteen_minutes
       from public.staff_quick_sale_stock_reservations
       where reservation_id = $1`,
      [reservationOne],
    );
    assert.equal(expiry.rows[0].expires_after_fifteen_minutes, true);
    await db.query(
      `select set_config('request.jwt.claim.sub', $1, false)`,
      [actorTwo],
    );
    await assert.rejects(
      db.query(
        `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
        [reservationTwo, '[{"product_id":3,"quantity":3}]'],
      ),
      /Existencias insuficientes/,
    );

    await db.query(
      `select set_config('request.jwt.claim.sub', $1, false)`,
      [actorOne],
    );
    await db.query(
      `select public.staff_quick_sale_stock_reserve($1, 'B', '[]'::jsonb)`,
      [reservationOne],
    );
    await db.query(
      `select set_config('request.jwt.claim.sub', $1, false)`,
      [actorTwo],
    );
    await db.query(
      `select public.staff_quick_sale_stock_reserve($1, 'B', $2::jsonb)`,
      [reservationTwo, '[{"product_id":3,"quantity":1}]'],
    );
    await db.query(
      `update public.staff_quick_sale_stock_reservations
       set expires_at = clock_timestamp() - interval '1 second'
       where reservation_id = $1`,
      [reservationTwo],
    );
    const afterExpiry = await db.query(
      `select * from public.staff_stock_reserved_quantities('B')
       order by product_id`,
    );
    assert.deepEqual(afterExpiry.rows, [
      { product_id: 1, reserved_quantity: 8 },
      { product_id: 2, reserved_quantity: 2 },
    ]);
  } finally {
    await db.close();
  }
});
