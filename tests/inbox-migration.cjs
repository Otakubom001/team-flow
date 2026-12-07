// Tests supabase/migrations/202612070001_business_inbox.sql on a real Postgres engine (PGlite).
// Run: NODE_PATH=<folder containing node_modules/@electric-sql/pglite> node tests/inbox-migration.cjs
const fs = require('fs'), path = require('path'), assert = require('assert');
const { pathToFileURL } = require('url');

const root = path.join(__dirname, '..');
const migration = fs.readFileSync(path.join(root, 'supabase/migrations/202612070001_business_inbox.sql'), 'utf8');
const rollback = fs.readFileSync(path.join(root, 'supabase/migrations/202612070001_business_inbox_rollback.sql'), 'utf8');

// Just enough of Supabase: roles, auth.users, auth.uid() from the request's JWT subject, and the studios table.
const baseline = `
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create table public.studios (id text primary key); insert into public.studios values ('enil'), ('ladyploy');
grant usage on schema public, auth to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;
`;
const BOM = '11111111-1111-1111-1111-111111111111', PLOY = '22222222-2222-2222-2222-222222222222', STRANGER = '33333333-3333-3333-3333-333333333333';

async function as(db, role, uid, sql, params) {
  await db.query("select set_config('request.jwt.claim.sub', $1, false)", [uid || '']);
  await db.exec('set role ' + role);
  try { return await db.query(sql, params); } finally { await db.exec('reset role'); }
}
async function rejects(promise, pattern, label) {
  try { await promise; } catch (e) { assert.match(e.message, pattern, label); return; }
  assert.fail(label + ': expected an error');
}
const row = (id, extra = '') => `insert into public.business_inquiries (gmail_message_id, gmail_thread_id, from_email, subject, snippet, category, confidence, received_at${extra ? ', ' + extra.split('=')[0] : ''})
  values ('${id}', '18c5f2a3b4d5e6f0', 'marketing@brand-example.co', 'ขอเสนอรีวิวสินค้า', 'สนใจร่วมงาน', 'review', 'clear', now()${extra ? ', ' + extra.split('=')[1] : ''})`;

(async () => {
  const { PGlite } = await import(pathToFileURL(require.resolve('@electric-sql/pglite')).href);
  const db = new PGlite();
  await db.exec(baseline);
  await db.exec(migration);
  await db.exec(migration); // can be run twice
  await db.exec(`insert into auth.users values ('${BOM}', 'bom@example.com'), ('${PLOY}', 'ploy@example.com'), ('${STRANGER}', 'x@example.com');
    insert into public.inbox_members values ('${BOM}', 'บอม'), ('${PLOY}', 'พลอย');`);

  // The server function (service role) stores mail; the same message twice is skipped, not overwritten.
  await as(db, 'service_role', '', row('18c5f2a3b4d5e6f7'));
  await as(db, 'service_role', '', row('18c5f2a3b4d5e6f8'));
  const dup = await as(db, 'service_role', '', row('18c5f2a3b4d5e6f7') + ' on conflict (gmail_message_id) do nothing returning id');
  assert.equal(dup.rows.length, 0, 'duplicate skipped');
  await rejects(as(db, 'service_role', '', row('not-a-gmail-id')), /check constraint/, 'gmail id format');
  await rejects(as(db, 'service_role', '', row('18c5f2a3b4d5e6f9', "status='hacked'")), /check constraint/, 'status values');

  // The public anon key (in the website, visible to anyone) gets nothing at all.
  for (const t of ['business_inquiries', 'inbox_members', 'inbox_ignored_senders', 'inbox_runs'])
    await rejects(as(db, 'anon', '', 'select * from public.' + t), /permission denied/, 'anon cannot read ' + t);
  await rejects(as(db, 'anon', '', "update public.business_inquiries set status = 'closed'"), /permission denied/, 'anon cannot update');

  // Signed in but not on the member list: sees nothing, changes nothing.
  assert.equal((await as(db, 'authenticated', STRANGER, 'select * from public.business_inquiries')).rows.length, 0, 'stranger sees none');
  assert.equal((await as(db, 'authenticated', STRANGER, 'select * from public.inbox_members')).rows.length, 0, 'stranger sees no members');
  const touched = await as(db, 'authenticated', STRANGER, "update public.business_inquiries set status = 'closed' returning id");
  assert.equal(touched.rows.length, 0, 'stranger updates nothing');
  await rejects(as(db, 'authenticated', STRANGER, "insert into public.inbox_ignored_senders (email) values ('a@b.co')"), /row-level security/, 'stranger cannot ignore senders');

  // Members see everything and can change only status and who looks after it.
  assert.equal((await as(db, 'authenticated', PLOY, 'select * from public.business_inquiries')).rows.length, 2, 'member sees all');
  assert.equal((await as(db, 'authenticated', PLOY, 'select * from public.inbox_members')).rows.length, 2, 'member sees members');
  const before = (await db.query("select status_changed_at from public.business_inquiries where gmail_message_id = '18c5f2a3b4d5e6f7'")).rows[0].status_changed_at;
  await new Promise(r => setTimeout(r, 20));
  await db.exec('begin'); // now() is fixed per transaction; use a fresh one
  await db.exec('commit');
  const upd = await as(db, 'authenticated', PLOY, "update public.business_inquiries set status = 'talking', assignee = 'พลอย' where gmail_message_id = '18c5f2a3b4d5e6f7' returning status, assignee, status_changed_at");
  assert.equal(upd.rows[0].status, 'talking');
  assert.ok(upd.rows[0].status_changed_at > before, 'status change time recorded');
  await rejects(as(db, 'authenticated', PLOY, "update public.business_inquiries set subject = 'changed'"), /permission denied/, 'member cannot edit the mail itself');
  await rejects(as(db, 'authenticated', PLOY, row('18c5f2a3b4d5e6fa')), /permission denied/, 'member cannot add mail');
  await rejects(as(db, 'authenticated', PLOY, 'delete from public.business_inquiries'), /permission denied/, 'member cannot delete');

  // "ไม่ใช่งาน": a member adds the sender; it is recorded as theirs and cannot be faked as someone else.
  await as(db, 'authenticated', BOM, "insert into public.inbox_ignored_senders (email) values ('spam@other-example.com')");
  assert.equal((await db.query('select added_by from public.inbox_ignored_senders')).rows[0].added_by, BOM);
  await rejects(as(db, 'authenticated', BOM, `insert into public.inbox_ignored_senders (email, added_by) values ('b@c.co', '${PLOY}')`), /permission denied/, 'cannot set added_by');
  await rejects(as(db, 'authenticated', BOM, "insert into public.inbox_ignored_senders (email) values ('UPPER@c.co')"), /check constraint/, 'stored lowercase');

  // Rollback removes everything it added and nothing else.
  await db.exec(rollback);
  const left = await db.query("select table_name from information_schema.tables where table_schema = 'public' order by 1");
  assert.deepEqual(left.rows.map(r => r.table_name), ['studios']);
  console.log('PASS: anon key and non-members get nothing, members read all and change only status/assignee, server stores without overwriting, ignored senders are signed, rerun and rollback are clean');
})().catch(e => { console.error('FAIL: ' + e.message); process.exit(1); });
