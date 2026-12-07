// Run: deno test tests/mail-inbox.test.ts
import { assert, assertEquals } from 'jsr:@std/assert@1';
import { cleanMessage, createHandler } from '../supabase/functions/mail-inbox/index.ts';

const NOW = Date.parse('2026-12-07T10:00:00Z');
const SECRET = 's'.repeat(40);
const msg = (over: Record<string, unknown> = {}) => ({ id: '18c5f2a3b4d5e6f7', thread: '18c5f2a3b4d5e6f0', from_name: 'Kids Snack', from_email: 'Marketing@Brand-Example.co',
  subject: 'ขอเสนอรีวิวสินค้า', snippet: 'สนใจร่วมงาน', category: 'review', confidence: 'clear', has_attachment: false, received_at: '2026-12-07T09:42:00Z', ...over });

Deno.test('clean message keeps the fields and lowercases the sender', () => {
  const r = cleanMessage(msg(), NOW)!;
  assertEquals(r.from_email, 'marketing@brand-example.co');
  assertEquals(r.category, 'review');
  assertEquals(r.received_at, '2026-12-07T09:42:00.000Z');
});
Deno.test('bad messages are refused', () => {
  for (const bad of [msg({ id: 'not-hex!' }), msg({ from_email: 'nobody' }), msg({ category: 'hack' }), msg({ confidence: 'sure' }),
    msg({ received_at: '2020-01-01T00:00:00Z' }), msg({ received_at: 'soon' }), null, 'x']) assertEquals(cleanMessage(bad, NOW), null);
});
Deno.test('long text is cut and control characters removed', () => {
  const r = cleanMessage(msg({ subject: 'a\u0000b' + 'ข'.repeat(400), snippet: 'ค'.repeat(500) }), NOW)!;
  assert(!r.subject.includes('\u0000'));
  assertEquals(Array.from(r.subject).length, 300);
  assertEquals(Array.from(r.snippet).length, 240);
});

function setup(store: { ignored?: string[]; existing?: string[] } = {}) {
  const calls: { url: string; method: string; body?: any; headers: Record<string, string> }[] = [];
  const fakeFetch = (async (url: string, init: RequestInit = {}) => {
    const body = init.body ? JSON.parse(String(init.body)) : undefined;
    calls.push({ url, method: init.method || 'GET', body, headers: init.headers as Record<string, string> });
    if (url.includes('inbox_ignored_senders')) return new Response(JSON.stringify((store.ignored || []).map(email => ({ email }))));
    if (url.includes('business_inquiries')) return new Response(JSON.stringify(body.filter((r: any) => !(store.existing || []).includes(r.gmail_message_id)).map(() => ({ id: 'x' }))), { status: 201 });
    if (url.includes('inbox_runs')) return new Response(null, { status: 201 });
    return new Response('nope', { status: 500 });
  }) as typeof fetch;
  const env: Record<string, string> = { SUPABASE_URL: 'https://db.example', SUPABASE_SERVICE_ROLE_KEY: 'service', INBOX_INGEST_SECRET: SECRET };
  return { calls, handler: createHandler({ env: n => env[n], fetch: fakeFetch, now: () => NOW }) };
}
const post = (body: unknown, headers: Record<string, string> = { 'x-inbox-secret': SECRET }) =>
  new Request('https://fn.example/mail-inbox', { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: JSON.stringify(body) });

Deno.test('wrong or missing secret is refused before touching the database', async () => {
  const { calls, handler } = setup();
  assertEquals((await handler(post({ action: 'ingest', messages: [] }, { 'x-inbox-secret': 'wrong' }))).status, 401);
  assertEquals((await handler(post({ action: 'ingest', messages: [] }, {}))).status, 401);
  assertEquals(calls.length, 0);
});
Deno.test('browsers are refused', async () => {
  const { handler } = setup();
  assertEquals((await handler(post({ action: 'ingest', messages: [] }, { 'x-inbox-secret': SECRET, origin: 'https://evil.example' }))).status, 403);
});
Deno.test('new messages are stored, duplicates and ignored senders are not', async () => {
  const { calls, handler } = setup({ ignored: ['spam@other-example.com'], existing: ['18c5f2a3b4d5e6f1'] });
  const res = await handler(post({ action: 'ingest', mailbox: 'channel@gmail.com', messages: [
    msg(), msg({ id: '18c5f2a3b4d5e6f1' }), msg({ id: '18c5f2a3b4d5e6f2', from_email: 'spam@other-example.com' }), msg({ id: 'bad' }), msg() ] }));
  const out = await res.json();
  assertEquals(res.status, 200);
  assertEquals(out, { ok: true, added: 1, skipped: 2, rejected: 2 });
  const insert = calls.find(c => c.url.includes('business_inquiries'))!;
  assertEquals(insert.body.length, 2);
  assert(insert.headers.Prefer.includes('ignore-duplicates'));
  assertEquals(insert.body[0].studio_id, 'enil');
  assert(!('status' in insert.body[0]), 'never overwrites the team status');
  assertEquals(calls.find(c => c.url.includes('inbox_runs'))!.body.mailbox, 'channel@gmail.com');
});
Deno.test('an empty check still records the time', async () => {
  const { calls, handler } = setup();
  const res = await handler(post({ action: 'ingest', mailbox: 'channel@gmail.com', messages: [] }));
  assertEquals(res.status, 200);
  assertEquals(calls.map(c => c.url.split('/rest/v1/')[1].split('?')[0]), ['inbox_runs']);
});
Deno.test('too many messages at once is refused', async () => {
  const { handler } = setup();
  assertEquals((await handler(post({ action: 'ingest', messages: Array(51).fill(msg()) }))).status, 400);
});
Deno.test('missing server secret means not configured', async () => {
  const h = createHandler({ env: n => ({ SUPABASE_URL: 'https://db.example', SUPABASE_SERVICE_ROLE_KEY: 'k' } as Record<string, string>)[n], fetch });
  assertEquals((await h(post({ action: 'ingest', messages: [] }))).status, 503);
});
