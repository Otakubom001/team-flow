// Run: node tests/inbox-page.cjs   (helpers of the "งานติดต่อ" page, inbox.js)
const assert = require('node:assert/strict');
const { timeAgo, gmailLink, staleDays, initials, inTab } = require('../inbox.js');

let passed = 0;
function check(name, fn) { fn(); passed++; console.log('  ok  ' + name); }
const NOW = Date.parse('2026-12-07T10:00:00Z');

check('time ago in Thai', () => {
  assert.equal(timeAgo('2026-12-07T09:59:40Z', NOW), 'เมื่อสักครู่');
  assert.equal(timeAgo('2026-12-07T09:50:00Z', NOW), '10 นาทีก่อน');
  assert.equal(timeAgo('2026-12-07T07:00:00Z', NOW), '3 ชั่วโมงก่อน');
  assert.equal(timeAgo('2026-12-06T08:00:00Z', NOW), 'เมื่อวาน');
  assert.equal(timeAgo('nope', NOW), '');
});
check('Gmail link opens the channel account', () => {
  assert.equal(gmailLink('channel@gmail.com', '18c5f2a3b4d5e6f0'), 'https://mail.google.com/mail/?authuser=channel%40gmail.com#all/18c5f2a3b4d5e6f0');
  assert.equal(gmailLink(null, '18c5f2a3b4d5e6f0'), 'https://mail.google.com/mail/#all/18c5f2a3b4d5e6f0');
  assert.equal(gmailLink('channel@gmail.com', 'javascript:alert(1)'), '');
});
check('talking for 2+ days is stale', () => {
  assert.equal(staleDays({ status: 'talking', status_changed_at: '2026-12-04T09:00:00Z' }, NOW), 3);
  assert.equal(staleDays({ status: 'talking', status_changed_at: '2026-12-06T12:00:00Z' }, NOW), 0);
  assert.equal(staleDays({ status: 'agreed', status_changed_at: '2026-11-01T00:00:00Z' }, NOW), 0);
});
check('avatar letters', () => {
  assert.equal(initials('Kids Snack', 'x@y.co'), 'KS');
  assert.equal(initials('แบรนด์ ขนม', 'x@y.co'), 'แ');
  assert.equal(initials('', 'marketing@y.co'), 'M');
});
check('tabs', () => {
  assert.equal(inTab({ status: 'not_work' }, 'all'), false);
  assert.equal(inTab({ status: 'not_work' }, 'closed'), true);
  assert.equal(inTab({ status: 'talking' }, 'talking'), true);
});
console.log('\n' + passed + ' passed');
