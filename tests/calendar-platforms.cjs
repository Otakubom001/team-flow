// Platforms survive saving without touching the story, and lunar days match the published 2027 holy days.
const assert = require('node:assert/strict'), fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const script = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
const cut = (from, to) => script.slice(script.indexOf(from), script.indexOf(to, script.indexOf(from)));
let stored;
const q = { update: r => (stored = { ...stored, ...r }, q), insert: r => (stored = r, q), eq: () => q, is: () => q, select: () => q, maybeSingle: async () => ({ data: stored, error: null }) };
const ctx = vm.createContext({ originalRows: new Map(), sb: { from: () => q }, currentStudio: 'enil', studiosEnabled: false, rowStudio: () => 'enil', scoped: x => x,
    STATUS_LABELS: { ready: 'Ready', posted: 'Posted' }, loadData: () => ({ contents: [] }), genId: () => 'x', showToast() {} });
vm.runInContext(cut('const metaPattern', 'function toggleColumn'), ctx);
vm.runInContext(cut('const LUNAR_MONTH_STARTS', 'function importantDatesForYear'), ctx);
const run = code => vm.runInContext(code, ctx);
(async () => {
    for (const body of ['<p>Body</p>', '<!--teamflow-queue:v1 m 0 ready--><p>Body</p>']) {
        ctx.row = stored = { id: 'a', title: 'A', content: body, status: 'ready', created_at: '2026-12-01', updated_at: '2026-12-01' };
        run('var c = unpackContent(row)');
        assert.deepEqual([...run('c.platforms')], []);
        run("c.platforms = ['youtube', 'facebook', 'bogus']");
        assert.equal(await run('saveContent(c)'), true);
        assert.match(stored.content, /^<!--teamflow-queue:v1 \S+ 0-->|^<!--teamflow-queue:v1 \S+ 0<!--/);
        assert.deepEqual([...run('c.platforms')], ['facebook', 'youtube']);
        assert.equal(run('c.content'), '<p>Body</p>');
        run('delete c.platforms'); await run('saveContent(c)');
        assert.deepEqual([...run('c.platforms')], ['facebook', 'youtube'], 'a caller that does not know platforms keeps them');
        run('c.platforms = []'); await run('saveContent(c)');
        assert.ok(!stored.content.includes('platforms'));
    }
    // Separate days: post_date is the last one, and each move touches only its platform.
    ctx.row = stored = { id: 'b', title: 'B', content: '<p>Body</p>', status: 'ready', post_date: null, created_at: '2026-12-01', updated_at: '2026-12-01' };
    const reload = async () => { assert.equal(await run('saveContent(c)'), true); ctx.row = stored; run('c = unpackContent(row)'); return JSON.parse(run('JSON.stringify([c.postDate, c.platformDates, postDates(c), c.content])')); };
    run("c = unpackContent(row); movePlatforms(c, ['facebook', 'youtube'], '2027-01-06')");
    assert.deepEqual(await reload(), ['2027-01-06', null, ['2027-01-06'], '<p>Body</p>']);
    assert.ok(!stored.content.includes('dates'));
    run("movePlatforms(c, ['youtube'], '2027-01-08')");
    assert.deepEqual(await reload(), ['2027-01-08', { facebook: '2027-01-06', youtube: '2027-01-08' }, ['2027-01-06', '2027-01-08'], '<p>Body</p>']);
    assert.deepEqual([...run("platformsOn(c, '2027-01-06')")], ['facebook']);
    ctx.row = { ...stored, post_date: '2027-01-20' }; // moved as a whole from an older page
    assert.deepEqual([...run('postDates(unpackContent(row))')], ['2027-01-20']);
    ctx.row = stored; run('c = unpackContent(row)');
    run("movePlatforms(c, ['youtube'], null)");
    assert.deepEqual(await reload(), ['2027-01-06', null, ['2027-01-06'], '<p>Body</p>']);
    run("movePlatforms(c, ['facebook'], null)");
    assert.deepEqual(await reload(), [null, null, [], '<p>Body</p>']);
    assert.deepEqual([...run('c.platforms')], ['facebook'], 'the plan stays after leaving the calendar');
    // The "+" dialog: nothing already on the calendar, newest first, episodes in order.
    vm.runInContext(cut('function pickerStories', 'function renderPicker'), ctx);
    const s = (id, title, createdAt, more) => ({ id, title, createdAt, status: 'ready', postDate: null, ...more });
    ctx.list = [s('old', 'Old', '2026-11-01'), s('e2', 'Cat ตอนที่ 2', '2026-12-20T10:00:02Z'), s('e1', 'Cat ตอนที่ 1', '2026-12-20T10:00:01Z'), s('new', 'New', '2026-12-31'),
        s('dated', 'Dated', '2027-01-01', { postDate: '2027-01-03' }), s('posted', 'Posted', '2027-01-01', { status: 'posted' })];
    assert.deepEqual([...run("pickerStories(list, '').map(c => c.id)")], ['new', 'e1', 'e2', 'old']);
    assert.deepEqual([...run("pickerStories(list, 'dated')")], []);
    const holy = { 1: [1,7,15,22,30], 2: [6,14,21], 3: [1,7,15,22,30], 4: [6,14,21,29], 5: [5,13,20,28], 6: [4,12,19,27], 7: [3,11,18,26],
        8: [2,10,17,25,31], 9: [8,15,23,30], 10: [8,15,23,29], 11: [6,13,21,28], 12: [6,13,21,27] };
    for (let d = new Date(Date.UTC(2027, 0, 1)); d.getUTCFullYear() === 2027; d.setUTCDate(d.getUTCDate() + 1)) {
        const key = d.toISOString().slice(0, 10), l = run(`lunarDay('${key}')`);
        assert.equal(l.holy, holy[d.getUTCMonth() + 1].includes(d.getUTCDate()), key);
    }
    assert.equal(run("lunarDay('2027-02-21').text"), 'ขึ้น 15 ค่ำ');
    assert.equal(run("lunarDay('2026-12-27').text"), 'แรม 3 ค่ำ');
    assert.equal(run("lunarDay('2028-05-01')"), null);
    console.log('calendar platforms and lunar days: PASS');
})().catch(e => { console.error(e); process.exit(1); });
