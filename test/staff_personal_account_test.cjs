const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { PGlite } = require('@electric-sql/pglite');

test('personal account is scoped, validates prices and never charges or changes stock', async () => {
  const db = new PGlite();
  try {
    await db.exec(`
      create role authenticated nologin;
      create role anon nologin;
      create schema auth;
      create function auth.uid() returns uuid language sql stable as $$
        select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
      $$;
      grant usage on schema auth, public to authenticated, anon;
      create table public.products (
        id bigint primary key,
        billar_id text not null,
        barcode text,
        name text not null,
        description text default '',
        price double precision not null,
        stock double precision not null,
        image_path text,
        is_promo integer not null default 0,
        parent_id bigint,
        pieces_per_unit integer not null default 1,
        category text default '',
        presentation text default '',
        is_active boolean not null default true
      );
      create table public.business_memberships (
        user_id uuid,
        billar_id text,
        role text,
        is_active boolean not null default true,
        must_change_password boolean not null default false,
        username text,
        full_name text,
        job_title text,
        allowed_modules text[] not null default '{}'
      );
      insert into public.business_memberships values
        ('00000000-0000-4000-8000-000000000001', 'A', 'manager', true, false,
         'mesero1', 'Mesero Uno', 'Mesero',
         array['personal_account','personal_account_open',
               'personal_account_consume','personal_account_transfer']),
        ('00000000-0000-4000-8000-000000000002', 'A', 'manager', true, false,
         'mesero2', 'Mesero Dos', 'Mesero',
         array['personal_account','personal_account_consume',
               'personal_account_transfer']),
        ('00000000-0000-4000-8000-000000000003', 'A', 'manager', false, false,
         'inactivo', 'Personal Inactivo', 'Mesero',
         array['personal_account']),
        ('00000000-0000-4000-8000-000000000004', 'B', 'manager', true, false,
         'otro', 'Otro Negocio', 'Mesero',
         array['personal_account']);
      create table public.personal_clients (
        billar_id text not null,
        client_id text not null,
        name text not null,
        phone text not null default '',
        email text not null default '',
        notes text not null default '',
        is_active boolean not null default true,
        created_at timestamptz not null default now(),
        updated_at timestamptz not null default now(),
        primary key (billar_id, client_id)
      );
      create table public.personal_customer_accounts (
        billar_id text not null,
        client_key text not null,
        client_name text not null,
        items jsonb not null default '[]',
        updated_at timestamptz not null default now(),
        primary key (billar_id, client_key)
      );
      create function public.has_staff_module_access(
        requested_billar_id text, requested_module text
      ) returns boolean language sql stable as $$
        select exists (
          select 1 from public.business_memberships m
          where m.user_id =
              nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
            and m.billar_id = requested_billar_id
            and m.is_active
            and not m.must_change_password
            and requested_module = any(m.allowed_modules)
        )
      $$;
      insert into public.products (
        id,billar_id,name,price,stock,is_promo,parent_id,pieces_per_unit,is_active
      ) values
        (1,'A','Agua',12,10,0,null,1,true),
        (2,'B','Ajeno',20,10,0,null,1,true),
        (3,'A','Inactivo',15,10,0,null,1,false);
    `);
    const sql = fs.readFileSync(
      path.join(__dirname, '..', 'supabase', 'staff_personal_account_partial.sql'),
      'utf8',
    );
    const oldSql = sql.replaceAll('p.is_active;', 'p.is_active in (1, 2);');
    assert.equal((oldSql.match(/p\.is_active in \(1, 2\);/g) || []).length, 2);
    await db.exec(oldSql);
    const fix = fs.readFileSync(
      path.join(__dirname, '..', 'supabase', 'staff_personal_active_fix.sql'),
      'utf8',
    );
    await db.exec(fix);
    await db.exec(fix);
    assert.equal(
      (await db.query("select has_function_privilege('anon', 'public.staff_personal_account_read(text)', 'EXECUTE') as allowed")).rows[0].allowed,
      false,
    );
    assert.equal(
      (await db.query("select has_function_privilege('authenticated', 'public.staff_personal_account_read(text)', 'EXECUTE') as allowed")).rows[0].allowed,
      true,
    );
    await db.exec(`set role authenticated;
      select set_config(
        'request.jwt.claim.sub',
        '00000000-0000-4000-8000-000000000001',
        false
      );`);

    const clientId = '10000000-0000-4000-8000-000000000001';
    const accountKey = `client:${clientId}`;
    const savedClient = (
      await db.query(
        'select public.staff_personal_save_client($1,$2,$3,$4,$5,$6) as data',
        ['A', clientId, 'Juan', '5512345678', 'JUAN@EXAMPLE.COM', ''],
      )
    ).rows[0].data;
    assert.equal(savedClient.client_id, clientId);
    assert.equal(savedClient.is_active, true);

    const initial = (
      await db.query(
        "select public.staff_personal_account_read('A') as data",
      )
    ).rows[0].data;
    assert.deepEqual(initial.products.map((item) => item.id), [1]);
    assert.deepEqual(initial.clients.map((item) => item.client_id), [clientId]);
    assert.deepEqual(initial.accounts, []);
    assert.deepEqual(
      initial.transfer_targets.map((item) => item.user_id),
      ['00000000-0000-4000-8000-000000000002'],
    );

    await assert.rejects(
      db.query(
        'select public.staff_personal_save_account($1,$2,$3,$4::jsonb)',
        [
          'A',
          accountKey,
          'Juan',
          JSON.stringify([{ product_id: 3, product_name: 'Inactivo', price: 15, quantity: 1 }]),
        ],
      ),
      /producto o precio cambió/i,
    );
    await assert.rejects(
      db.query(
        'select public.staff_personal_save_account($1,$2,$3,$4::jsonb)',
        [
          'A',
          accountKey,
          'Juan',
          JSON.stringify([{ product_id: 1, product_name: 'Agua', price: 11, quantity: 1 }]),
        ],
      ),
      /precio cambió/i,
    );
    const account = (
      await db.query(
        'select public.staff_personal_save_account($1,$2,$3,$4::jsonb) as data',
        [
          'A',
          accountKey,
          'Juan',
          JSON.stringify([{ product_id: 1, product_name: 'Agua', price: 12, quantity: 1 }]),
        ],
      )
    ).rows[0].data;
    assert.equal(account.items.length, 1);
    assert.equal(
      account.actor_id,
      '00000000-0000-4000-8000-000000000001',
    );
    await db.exec('reset role');
    assert.equal(
      (
        await db.query("select stock from public.products where id=1")
      ).rows[0].stock,
      10,
    );
    await db.exec('set role authenticated');
    await assert.rejects(
      db.query(
        "select public.staff_personal_archive_client('A',$1)",
        [clientId],
      ),
      /Cierra primero/i,
    );

    await db.query(
      'select public.staff_personal_save_account($1,$2,$3,$4::jsonb)',
      ['A', accountKey, 'Juan', '[]'],
    );
    await db.query(
      'select public.staff_personal_save_account($1,$2,$3,$4::jsonb)',
      [
        'A',
        accountKey,
        'Juan',
        JSON.stringify([
          { product_id: 1, product_name: 'Agua', price: 12, quantity: 1 },
        ]),
      ],
    );
    await assert.rejects(
      db.query(
        'select public.staff_personal_transfer_account($1,$2,$3::uuid)',
        ['A', accountKey, '00000000-0000-4000-8000-000000000003'],
      ),
      /destinatario/i,
    );
    const transferred = (
      await db.query(
        'select public.staff_personal_transfer_account($1,$2,$3::uuid) as data',
        ['A', accountKey, '00000000-0000-4000-8000-000000000002'],
      )
    ).rows[0].data;
    assert.equal(
      transferred.actor_id,
      '00000000-0000-4000-8000-000000000002',
    );
    const hiddenAfterTransfer = (
      await db.query("select public.staff_personal_account_read('A') as data")
    ).rows[0].data;
    assert.deepEqual(hiddenAfterTransfer.accounts, []);

    await db.exec(`select set_config(
      'request.jwt.claim.sub',
      '00000000-0000-4000-8000-000000000002',
      false
    );`);
    await db.query(
      'select public.staff_personal_transfer_account($1,$2,$3::uuid)',
      ['A', accountKey, '00000000-0000-4000-8000-000000000001'],
    );
    await assert.rejects(
      db.query(
        'select public.staff_personal_transfer_account($1,$2,$3::uuid)',
        ['A', accountKey, '00000000-0000-4000-8000-000000000002'],
      ),
      /otro personal/i,
    );

    await db.exec(`select set_config(
      'request.jwt.claim.sub',
      '00000000-0000-4000-8000-000000000001',
      false
    );`);
    await db.query(
      'select public.staff_personal_save_account($1,$2,$3,$4::jsonb)',
      ['A', accountKey, 'Juan', '[]'],
    );
    await db.query(
      "select public.staff_personal_archive_client('A',$1)",
      [clientId],
    );
    const closed = (
      await db.query(
        "select public.staff_personal_account_read('A') as data",
      )
    ).rows[0].data;
    assert.deepEqual(closed.accounts, []);
    assert.equal(closed.clients[0].is_active, false);

    await db.exec(`select set_config(
      'request.jwt.claim.sub',
      '00000000-0000-4000-8000-000000000005',
      false
    );`);
    await assert.rejects(
      db.query("select public.staff_personal_account_read('A')"),
      /Sin permiso/i,
    );
  } finally {
    await db.close();
  }
});
