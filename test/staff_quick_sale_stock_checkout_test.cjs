const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { PGlite } = require('@electric-sql/pglite');

const actor = '00000000-0000-0000-0000-000000000001';
const reservationId = '10000000-0000-4000-8000-000000000001';
const requestId = '20000000-0000-4000-8000-000000000001';

test('reserved quick-sale checkout validates and releases its reservation atomically', async () => {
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
        is_active boolean not null default true, allowed_modules text[] not null default '{}'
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
            and requested_module = any(m.allowed_modules))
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
        billar_id text not null, client_key text not null, client_name text not null default '',
        items jsonb not null default '[]'::jsonb, actor_id uuid,
        updated_at timestamptz not null default now(),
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
        product_id bigint not null, quantity double precision not null, actor_id uuid,
        product_name text, price double precision, recorded_at timestamptz,
        late boolean not null default false
      );
      create table public.billar_settings (
        billar_id text primary key,
        allow_negative_stock_sales boolean not null default false
      );
      create table public.staff_sale_requests (
        billar_id text not null, request_id uuid not null, actor_id uuid not null,
        request_payload jsonb not null, sale_id bigint not null, completed boolean not null,
        primary key (billar_id, request_id)
      );
      create function public.record_staff_sale(
        p_request_id uuid, p_billar_id text, p_source_module text, p_sale_type text,
        p_sale_date text, p_payment_method text, p_total double precision,
        p_paid double precision, p_customer_key text, p_items jsonb
      ) returns bigint language plpgsql security definer
      set search_path = public, pg_temp as $$
      declare
        request_payload jsonb := jsonb_build_object(
          'source_module', p_source_module, 'sale_type', p_sale_type,
          'sale_date', p_sale_date, 'payment_method', p_payment_method,
          'total', p_total, 'paid', p_paid, 'customer_key', p_customer_key,
          'items', p_items
        );
        existing public.staff_sale_requests%rowtype;
      begin
        select * into existing from public.staff_sale_requests
        where billar_id = p_billar_id and request_id = p_request_id for update;
        if found then
          if existing.actor_id <> auth.uid()
             or existing.request_payload <> request_payload then
            raise exception 'Request mismatch' using errcode = '23505';
          end if;
          return existing.sale_id;
        end if;
        insert into public.staff_sale_requests values (
          p_billar_id, p_request_id, auth.uid(), request_payload, 501, true
        );
        return 501;
      end;
      $$;
      insert into public.business_memberships values
        ('${actor}', 'B', 'manager', true, array['quick_sale']);
      insert into public.products (id, billar_id, name, stock) values
        (1, 'B', 'Producto', 10);
      insert into public.billar_settings values ('B', false);
    `);

    await db.exec(fs.readFileSync(
      path.join(__dirname, '..', 'supabase', 'staff_global_stock_partial.sql'),
      'utf8',
    ));

    const asStaff = async (sql) => {
      await db.exec(`
        set role authenticated;
        select set_config('request.jwt.claim.sub', '${actor}', false);
      `);
      try {
        return await db.query(sql);
      } finally {
        await db.exec('reset role');
      }
    };
    const checkout = async (quantity) => asStaff(`
      select public.staff_quick_sale_checkout_reserved(
        '${reservationId}', '${requestId}', 'B', 'Venta Rápida',
        '2026-12-21T12:00:00Z', 'Efectivo', ${quantity * 10}, ${quantity * 10},
        '[{"product_id":1,"product_name":"Producto","quantity":${quantity},"price_at_sale":10}]'
      );
    `);
    const reserve = (id, quantity) => asStaff(`
      select public.staff_quick_sale_stock_reserve(
        '${id}', 'B', '[{"product_id":1,"quantity":${quantity}}]'
      );
    `);

    assert.equal(
      (await db.query(`
        select has_function_privilege(
          'authenticated',
          'public.staff_quick_sale_checkout_reserved(uuid,uuid,text,text,text,text,double precision,double precision,jsonb)',
          'execute'
        ) as allowed
      `)).rows[0].allowed,
      true,
    );
    assert.equal(
      (await db.query(`
        select has_function_privilege(
          'anon',
          'public.staff_quick_sale_checkout_reserved(uuid,uuid,text,text,text,text,double precision,double precision,jsonb)',
          'execute'
        ) as allowed
      `)).rows[0].allowed,
      false,
    );

    await reserve(reservationId, 2);
    await assert.rejects(
      checkout(3),
      (error) => error.code === 'PST02',
    );
    assert.equal(
      (await db.query(
        'select count(*)::int as count from public.staff_sale_requests',
      )).rows[0].count,
      0,
    );
    assert.equal(
      (await db.query(
        'select count(*)::int as count from public.staff_quick_sale_stock_reservations',
      )).rows[0].count,
      1,
    );

    const first = await checkout(2);
    assert.equal(Number(first.rows.at(-1).staff_quick_sale_checkout_reserved), 501);
    assert.equal(
      (await db.query(
        'select count(*)::int as count from public.staff_quick_sale_stock_reservations',
      )).rows[0].count,
      0,
    );

    const recovered = await checkout(2);
    assert.equal(Number(recovered.rows.at(-1).staff_quick_sale_checkout_reserved), 501);
    assert.equal(
      (await db.query(
        'select count(*)::int as count from public.staff_quick_sale_stock_reservations',
      )).rows[0].count,
      0,
    );
    assert.equal(
      (await db.query(
        'select count(*)::int as count from public.staff_quick_sale_stock_reservations',
      )).rows[0].count,
      0,
    );
    assert.equal(
      (await db.query(
        'select count(*)::int as count from public.staff_sale_requests',
      )).rows[0].count,
      1,
    );
  } finally {
    await db.close();
  }
});
