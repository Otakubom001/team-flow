// Run: node tests/gmail-inbox.cjs   (the email sorter in tools/gmail-inbox/Code.gs; all senders are made up)
const assert = require('node:assert/strict');
const { classifyInquiry, inquirySnippet, parseSender } = require('../tools/gmail-inbox/Code.gs');

let passed = 0;
function check(name, fn) { fn(); passed++; console.log('  ok  ' + name); }
const c = (subject, body, extra = {}) => classifyInquiry({ from_email: 'person@brand-example.co', subject, body, bulk: false, ...extra });

check('Thai sponsor pitch is clear', () => {
  const r = c('ติดต่อสปอนเซอร์ช่องอีนิล', 'สวัสดีค่ะ ทางแบรนด์สนใจเป็นสปอนเซอร์คลิปการ์ตูนของช่อง รบกวนขอเรทราคาด้วยค่ะ');
  assert.equal(r.confidence, 'clear'); assert.equal(r.category, 'sponsor');
});
check('English collaboration with budget is clear', () => {
  const r = c('Collaboration inquiry — Halloween campaign', "We'd love to discuss a sponsored short. Budget and brief attached.");
  assert.equal(r.confidence, 'clear'); assert.equal(r.category, 'collab');
});
check('product review request is review', () => {
  const r = c('ขอเสนอรีวิวสินค้า Kids Snack', 'อยากส่งสินค้าไปให้รีวิวในคลิปค่ะ');
  assert.equal(r.category, 'review'); assert.equal(r.confidence, 'clear');
});
check('asking to use a clip is license', () => {
  const r = c('สอบถามครับ', 'ขออนุญาตนำคลิปไปเปิดในงานโรงเรียนได้ไหมครับ');
  assert.ok(r); assert.equal(r.category, 'license');
});
check('rate card question is found', () => {
  const r = c('Rate card', 'Hi, could you share your rate card for one video?');
  assert.ok(r); assert.equal(r.category, 'rate');
});
check('friend chatting is ignored', () => assert.equal(c('ไปกินข้าวกัน', 'เย็นนี้ว่างไหม'), null));
check('a viewer comment is ignored', () => assert.equal(c('ชอบคลิปมากค่ะ', 'ดูทุกตอนเลย สนุกมาก'), null));
check('YouTube notification is ignored', () =>
  assert.equal(classifyInquiry({ from_email: 'no-reply@youtube.com', subject: 'New sponsor comment on your video', body: 'sponsor campaign brand', bulk: false }), null));
check('noreply senders are ignored', () =>
  assert.equal(classifyInquiry({ from_email: 'noreply@shop-example.com', subject: 'Sponsorship', body: 'sponsor', bulk: false }), null));
check('receipts are ignored', () => assert.equal(c('ใบเสร็จรับเงิน สปอนเซอร์', 'sponsor budget'), null));
check('newsletter needs much stronger signals', () => {
  assert.equal(c('Monthly marketing news', 'brand content tips for creators', { bulk: true }), null);
  assert.ok(c('Sponsorship offer for your channel', 'paid partnership, budget attached', { bulk: true }));
});
check('weak words alone only give maybe or nothing', () => {
  const r = c('สนใจคลิปของช่อง', 'อยากคุยเรื่องคอนเทนต์');
  assert.ok(r === null || r.confidence === 'maybe');
});
check('snippet drops quoted replies and signatures', () => {
  const s = inquirySnippet('สวัสดีครับ\nสนใจร่วมงาน\n\n> ข้อความเก่า\nOn Mon, 1 Dec 2026 someone wrote:\nเก่ามาก');
  assert.equal(s, 'สวัสดีครับ สนใจร่วมงาน');
});
check('snippet is at most 240 characters', () => assert.equal(Array.from(inquirySnippet('ก'.repeat(500))).length, 240));
check('sender is split into name and address', () => {
  assert.deepEqual(parseSender('"Kids Snack Team" <Marketing@Brand-Example.co>'), { name: 'Kids Snack Team', email: 'marketing@brand-example.co' });
  assert.deepEqual(parseSender('solo@example.com'), { name: '', email: 'solo@example.com' });
});

console.log('\n' + passed + ' passed');
