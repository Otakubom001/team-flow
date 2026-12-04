// Google Drive card on the อีนิล dashboard: shows the latest automatic check of
// "WORK 🎬 > 1.การ์ตูนเรื่องสั้น AI" and lets the team check right now.
// The check itself runs in the Supabase function drive-sync (read-only Drive access);
// this page only reads drive_sync_runs / drive_imports and calls the function.
(function (root) {
    const STUDIO_ID = 'enil';
    const DRIVE_FUNCTION = 'swift-api'; // Dashboard deployed name of functions/drive-sync
    const STATE_LABELS = { imported: 'เพิ่มงานแล้ว', already_in_web: 'มีในเว็บอยู่แล้ว', incomplete: 'ไฟล์ยังไม่ครบ' };

    function thaiTime(iso) {
        const t = Date.parse(iso);
        if (!Number.isFinite(t)) return '';
        return new Intl.DateTimeFormat('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }).format(t) + ' น.';
    }
    // Turn the latest run row into what the card says.
    function describeRun(run) {
        if (!run) return { tone: 'idle', headline: 'ยังไม่เคยเช็ค Google Drive', incomplete: [], imported: [] };
        const results = Array.isArray(run.summary) ? run.summary : [];
        const when = thaiTime(run.started_at);
        const incomplete = results.filter(r => r && r.state === 'incomplete').map(r => ({ folder: String(r.folder || ''), missing: Array.isArray(r.missing) ? r.missing.map(String) : [] }));
        const imported = results.filter(r => r && r.state === 'imported').map(r => String(r.folder || ''));
        const moved = results.filter(r => r && r.state === 'moved_to_posted').map(r => String(r.folder || ''));
        const denied = results.some(r => r && r.state === 'move_denied');
        const noMatch = results.filter(r => r && r.state === 'no_match').map(r => String(r.folder || '').split(' / ').pop());
        const notShared = results.some(r => r && r.state === 'not_shared');
        if (!run.finished_at) return { tone: 'busy', headline: 'กำลังเช็ค (เริ่ม ' + when + ')', incomplete: [], imported: [] };
        if (run.ok === false) return { tone: 'error', headline: 'เช็คล่าสุด ' + when + ' ไม่สำเร็จ: ' + String(run.error || 'ไม่ทราบสาเหตุ'), incomplete, imported, moved, denied, noMatch, notShared };
        const count = Number(run.imported_count) || 0;
        return { tone: count ? 'new' : 'ok', headline: 'เช็คล่าสุด ' + when + (count ? ' · เพิ่มเรื่องใหม่ ' + count + ' เรื่อง' : ' · ไม่มีเรื่องใหม่'), incomplete, imported, moved, denied, noMatch, notShared };
    }

    const api = { describeRun, STATE_LABELS };
    if (typeof module === 'object' && module.exports) { module.exports = api; return; }

    const $ = id => document.getElementById(id);
    let state = { status: 'idle', run: null, recent: [] };
    let checking = false, note = '', loadToken = 0, loadedAt = 0;

    function el(tag, className, text) {
        const node = document.createElement(tag);
        if (className) node.className = className;
        if (text !== undefined) node.textContent = text;
        return node;
    }
    function isMissing(error) { return !!error && (error.code === '42P01' || error.code === 'PGRST205' || error.status === 404); }

    async function load() {
        const token = ++loadToken;
        const [runs, imports] = await Promise.all([
            sb.from('drive_sync_runs').select('started_at,finished_at,ok,imported_count,summary,error').order('started_at', { ascending: false }).limit(1),
            sb.from('drive_imports').select('series_title,status,updated_at').eq('studio_id', STUDIO_ID).eq('status', 'imported').order('updated_at', { ascending: false }).limit(3),
        ]);
        if (token !== loadToken) return;
        const error = runs.error || imports.error;
        if (error) { state = { status: isMissing(error) ? 'not_installed' : 'error', run: null, recent: [] }; return; }
        state = { status: 'ready', run: runs.data[0] || null, recent: imports.data };
    }

    function draw() {
        const box = $('dashboard-drive');
        if (!box || currentStudio !== STUDIO_ID) return;
        box.replaceChildren();
        if (state.status === 'not_installed') { box.append(el('div', 'empty-state', 'ยังไม่ได้ติดตั้งการเชื่อม Google Drive (ดู supabase/STUDIOS-SETUP.md)')); return; }
        if (state.status === 'error') { box.append(el('div', 'empty-state', 'โหลดผลการเช็ค Google Drive ไม่สำเร็จ')); return; }
        if (state.status !== 'ready') { box.append(el('div', 'empty-state', 'กำลังโหลด…')); return; }
        const d = describeRun(state.run);
        const head = el('p', 'drive-headline', d.headline);
        head.dataset.tone = d.tone;
        box.append(head, el('p', 'pub-help', 'ระบบเช็คแฟ้ม 1.การ์ตูนเรื่องสั้น AI ทุกชั่วโมง เรื่อง 3 ตอนที่มีไฟล์ครบ 8 ไฟล์จะได้งานพร้อมโพสต์ 4 งาน เรื่องเดียวจบครบ 4 ไฟล์ได้ 2 งาน (แนวตั้ง + แนวนอน) เรื่องที่เลยวันโพสต์ทุกงานแล้วจะย้ายแฟ้มเข้า 0.ลงแล้ว (แฟ้ม 2.หนังสั้น ทำเอง ย้ายเข้า ลงเเล้ว ของแฟ้มนั้น)'));
        if (d.incomplete.length) {
            const list = el('ul', 'drive-list');
            d.incomplete.slice(0, 5).forEach(r => {
                const li = el('li');
                li.append(el('strong', '', r.folder), document.createTextNode(' — ขาด ' + r.missing.join(', ')));
                list.append(li);
            });
            box.append(el('p', 'drive-sub', 'ยังรอไฟล์:'), list);
        }
        if (d.moved && d.moved.length) box.append(el('p', 'drive-sub', 'ย้ายเข้า 0.ลงแล้ว: ' + d.moved.join(' · ')));
        if (d.denied) box.append(el('p', 'drive-note', 'มีเรื่องที่โพสต์ครบแล้วแต่ย้ายแฟ้มไม่ได้: ให้ service account เป็น Editor ของแฟ้ม 1.การ์ตูนเรื่องสั้น AI'));
        if (d.noMatch && d.noMatch.length) box.append(el('p', 'drive-note', 'แฟ้มใน 2.หนังสั้น ทำเอง ที่หางานในเว็บไม่เจอ (ชื่อแฟ้มต้องสะกดตรงกับชื่องาน): ' + d.noMatch.join(' · ')));
        if (d.notShared) box.append(el('p', 'drive-note', 'ระบบยังไม่เห็นแฟ้ม 2.หนังสั้น ทำเอง: แชร์แฟ้มนี้ให้ service account เป็น Editor'));
        if (state.recent.length) {
            box.append(el('p', 'drive-sub', 'เพิ่มจาก Drive ล่าสุด: ' + state.recent.map(r => r.series_title + ' (' + thaiTime(r.updated_at) + ')').join(' · ')));
        }
        if (note) box.append(el('p', 'drive-note', note));
        const btn = el('button', 'btn btn-sm', checking ? 'กำลังเช็ค…' : 'เช็ค Google Drive ตอนนี้');
        btn.type = 'button';
        btn.disabled = checking;
        btn.onclick = checkNow;
        box.append(btn);
    }

    async function checkNow() {
        if (checking) return;
        checking = true; note = ''; draw();
        let added = 0;
        try {
            const { data, error } = await sb.functions.invoke(DRIVE_FUNCTION, { body: { action: 'sync' } });
            if (error) {
                const status = error.context && error.context.status;
                note = status === 404 ? 'ยังไม่ได้ติดตั้งฟังก์ชัน drive-sync ใน Supabase' : 'เช็คไม่สำเร็จ กรุณาลองใหม่ภายหลัง';
            } else if (data && data.skipped) {
                note = 'เพิ่งเช็คไปเมื่อไม่ถึง 1 นาทีก่อน แสดงผลล่าสุด';
            } else if (data && data.ok === false) {
                note = 'เช็คไม่สำเร็จ: ' + String(data.error || '');
            } else if (data) {
                added = Number(data.imported) || 0;
                note = added ? 'เพิ่มเรื่องใหม่ ' + added + ' เรื่อง (' + added * 4 + ' งาน) แล้ว' : 'เช็คแล้ว ไม่มีเรื่องใหม่';
            }
        } catch (_) {
            note = 'ติดต่อระบบเช็ค Google Drive ไม่ได้ กรุณาลองใหม่ภายหลัง';
        } finally {
            checking = false;
            loadedAt = Date.now();
            await load().catch(() => { state = { status: 'error', run: null, recent: [] }; });
            if (added && currentStudio === STUDIO_ID) { root.showToast(note); await root.loadStudioData(); }
            draw();
        }
    }

    root.DriveSync = {
        renderDashboard() {
            if (currentStudio !== STUDIO_ID) return;
            if (!studiosEnabled) { state = { status: 'not_installed', run: null, recent: [] }; draw(); return; }
            draw();
            // The dashboard redraws often; re-read the check result at most every 30 seconds.
            if (checking || (state.status === 'ready' && Date.now() - loadedAt < 30000)) return;
            loadedAt = Date.now();
            load().then(draw, () => { state = { status: 'error', run: null, recent: [] }; draw(); });
        },
        reset() { loadToken++; loadedAt = 0; note = ''; state = { status: 'idle', run: null, recent: [] }; },
    };
})(typeof window === 'object' ? window : globalThis);
