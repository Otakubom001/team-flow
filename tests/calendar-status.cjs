const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const html = fs.readFileSync(require('node:path').join(__dirname, '../index.html'), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];
new vm.Script(script);
const code = script.slice(script.indexOf('const metaPattern'), script.indexOf('function toggleColumn'));
const dashboardCode = script.slice(script.indexOf('function isCalendarScheduled'), script.indexOf('let dashboardView'));

async function roundTrip(status) {
    let stored = {id: 'test', title: 'Test', content: '<p>Body</p>', status,
        created_at: '2026-11-01', updated_at: '2026-11-14', post_date: null};
    let pending, conflict = false;
    const query = {
        update(row) { pending = row; return this; },
        eq() { return this; }, is() { return this; }, select() { return this; },
        async maybeSingle() {
            if (conflict) return {data: null, error: null};
            stored = {...pending}; return {data: stored, error: null};
        }
    };
    // Studio helpers as on a database without the studios migration (อีนิล only).
    const ctx = vm.createContext({originalRows: new Map(), sb: {from: () => query},
        currentStudio: 'enil', studiosEnabled: false, rowStudio: r => r.studio_id || 'enil', scoped: q => q,
        STATUS_LABELS: {waiting_clip: 'Waiting', making_clip: 'Clip', making_image: 'Image', ready: 'Ready', posted: 'Posted'},
        isReadyToPost: c => c.status === 'ready',
        loadData: () => ({contents: []}), genId: () => 'test', showToast() {}});
    vm.runInContext(code, ctx);
    vm.runInContext(dashboardCode, ctx);
    ctx.row = stored;
    vm.runInContext("var item=unpackContent(row);item.calendarPreviousStatus=item.status;setQueuePosition(item,'posted');item.postDate='2026-11-15'", ctx);
    assert.equal(await vm.runInContext('saveContent(item)', ctx), true);
    assert.equal(stored.status, 'posted');
    assert.equal(vm.runInContext('dashboardViews.scheduled[1](item)', ctx), true);
    assert.equal(vm.runInContext('dashboardViews.posted[1](item)', ctx), false);
    assert.ok(vm.runInContext('item.postedAt > 0', ctx));
    // Reload from persisted metadata, then move to another calendar date.
    ctx.row = stored;
    vm.runInContext("item=unpackContent(row);item.postDate='2026-11-16'", ctx);
    await vm.runInContext('saveContent(item)', ctx);
    assert.equal(vm.runInContext('item.calendarPreviousStatus', ctx), status);
    assert.equal(vm.runInContext('dashboardViews.scheduled[1](item)', ctx), true);
    // Conflicting removal must leave the persisted status/date intact.
    conflict = true;
    vm.runInContext('item.postDate=null;restoreCalendarStatus(item)', ctx);
    assert.equal(await vm.runInContext('saveContent(item)', ctx), false);
    assert.equal(stored.status, 'posted');
    assert.equal(stored.post_date, '2026-11-16');
    conflict = false;
    vm.runInContext('item.postDate=null;restoreCalendarStatus(item)', ctx);
    assert.equal(await vm.runInContext('saveContent(item)', ctx), true);
    assert.equal(stored.status, status);
    assert.equal(stored.post_date, null);
    assert.equal(vm.runInContext('item.postedAt', ctx), 0);
    assert.equal(vm.runInContext('item.calendarPreviousStatus', ctx), null);
    assert.equal(vm.runInContext('dashboardViews.scheduled[1](item)', ctx), false);
    assert.equal(vm.runInContext('dashboardViews.posted[1](item)', ctx), false);
    assert.equal(vm.runInContext('dashboardViews.waiting[1](item)', ctx), status === 'waiting_clip');
    assert.equal(vm.runInContext('dashboardViews.unscheduled[1](item)', ctx), status === 'ready');
    assert.equal(vm.runInContext('item.content', ctx), '<p>Body</p>');
    // Legacy metadata stays readable and can use an explicitly selected status.
    ctx.row = {...stored, content: '<!--teamflow-queue:v1 m 123--><p>Old</p>', status: 'posted'};
    assert.equal(vm.runInContext('dashboardViews.posted[1](unpackContent(row))', ctx), true);
    vm.runInContext("item=unpackContent(row);restoreCalendarStatus(item,'ready')", ctx);
    assert.equal(vm.runInContext('item.status', ctx), 'ready');
    assert.equal(vm.runInContext('item.content', ctx), '<p>Old</p>');
}
// Per-studio statuses: real STUDIOS config + helpers from index.html.
function studioStatuses() {
    const studioCode = script.slice(script.indexOf('const STUDIOS'), script.indexOf('const DEFAULT_STUDIO'));
    const tabCode = script.slice(script.indexOf('function storyTab'), script.indexOf('function showDashboardQueue'));
    const labels = script.slice(script.indexOf('const STATUS_LABELS'), script.indexOf('const STATUS_COLORS'));
    const options = [];
    const select = {replaceChildren() { options.length = 0; }, add(o) { options.push(o); }, value: ''};
    const ctx = vm.createContext({Option: function (label, value) { this.label = label; this.value = value; }});
    vm.runInContext(labels + studioCode + tabCode + ';var currentStudio="ladyploy";function studio(){return STUDIOS[currentStudio];}', ctx);
    const run = expr => vm.runInContext(expr, ctx);
    ctx.select = select;
    // Ladyploy: exactly three steps, both "ready" steps count as ready to post.
    run('fillStatusSelect(select, "making_image")');
    assert.deepEqual(options.map(o => o.label), ['คอนเทนต์ภาพพร้อมโพสต์', 'คอนเทนต์วิดีโอพร้อมโพสต์', 'โพสต์แล้ว']);
    assert.equal(select.value, 'making_image');
    assert.equal(run('statusLabel("ready")'), 'คอนเทนต์วิดีโอพร้อมโพสต์');
    assert.equal(run('studio().defaultStatus'), 'making_image');
    assert.deepEqual(['making_image', 'ready', 'posted'].map(s => run('storyTab({status:"' + s + '"})')), ['ready', 'ready', 'archive']);
    assert.equal(run('workingTab()'), 'ready');
    // An older status is kept selectable instead of being changed silently.
    run('fillStatusSelect(select, "waiting_clip")');
    assert.equal(options.at(-1).value, 'waiting_clip');
    assert.equal(select.value, 'waiting_clip');
    // อีนิล keeps its five steps unchanged.
    run('currentStudio="enil"; fillStatusSelect(select, null, {all:"ทุกสถานะ", skipPosted:true})');
    assert.deepEqual(options.map(o => o.value), ['all', 'waiting_clip', 'making_clip', 'making_image', 'ready']);
    assert.equal(run('statusLabel("making_image")'), 'ทำคอนเทนต์ภาพ');
    assert.deepEqual(['waiting_clip', 'making_image', 'ready'].map(s => run('storyTab({status:"' + s + '"})')), ['active', 'active', 'ready']);
    assert.equal(run('workingTab()'), 'active');
}
(async () => {
    for (const status of ['waiting_clip', 'making_clip', 'making_image', 'ready']) await roundTrip(status);
    studioStatuses();
    console.log('PASS: all original statuses, reload, move date, conflict rollback, removal and legacy records, per-studio statuses (Ladyploy 3 steps, อีนิล unchanged)');
})().catch(error => { console.error(error); process.exitCode = 1; });
