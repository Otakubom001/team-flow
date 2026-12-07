// "งานติดต่อ" page: business emails to the อีนิล channel, sorted by the Apps Script in the channel's Gmail
// (tools/gmail-inbox/Code.gs) and stored by the mail-inbox function. The tables are readable only by
// signed-in team members (Supabase Auth + inbox_members), never with the public anon key or the PIN.
(function (root) {
    const CATS = {
        sponsor: ['สปอนเซอร์', 'fa-handshake'], review: ['รีวิวสินค้า', 'fa-box-open'], ads: ['โฆษณา', 'fa-bullhorn'],
        collab: ['ร่วมงาน', 'fa-people-arrows'], license: ['ขอใช้คลิป / ลิขสิทธิ์', 'fa-copyright'], rate: ['ขอเรทราคา', 'fa-tags'], other: ['อื่นๆ', 'fa-envelope'],
    };
    const STATUS = { new: 'ใหม่', talking: 'กำลังคุย', agreed: 'ตกลงแล้ว', closed: 'ปิด / ไม่รับ', not_work: 'ไม่ใช่งาน' };
    const TABS = [['new', 'ใหม่'], ['talking', 'กำลังคุย'], ['agreed', 'ตกลงแล้ว'], ['closed', 'ปิดแล้ว'], ['all', 'ทั้งหมด']];
    const STALE_DAYS = 2;

    function timeAgo(iso, now) {
        const t = Date.parse(iso);
        if (!Number.isFinite(t)) return '';
        const min = Math.max(0, Math.round((now - t) / 60000));
        if (min < 1) return 'เมื่อสักครู่';
        if (min < 60) return min + ' นาทีก่อน';
        if (min < 1440) return Math.round(min / 60) + ' ชั่วโมงก่อน';
        if (min < 2880) return 'เมื่อวาน';
        return new Intl.DateTimeFormat('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short' }).format(t);
    }
    // Opens the thread in the channel's Gmail account even when another Google account is the default one.
    function gmailLink(mailbox, thread) {
        if (!/^[0-9a-f]{8,32}$/.test(String(thread))) return '';
        const who = /^[^\s@]+@[^\s@]+$/.test(String(mailbox || '')) ? '?authuser=' + encodeURIComponent(mailbox) : '';
        return 'https://mail.google.com/mail/' + who + '#all/' + thread;
    }
    // Being talked about but untouched for a while: remind the person looking after it.
    function staleDays(item, now) {
        if (item.status !== 'talking') return 0;
        const d = Math.floor((now - Date.parse(item.status_changed_at)) / 86400000);
        return d >= STALE_DAYS ? d : 0;
    }
    function initials(name, email) {
        const words = String(name || '').trim().split(/\s+/).filter(Boolean);
        if (words.length >= 2 && /^[A-Za-z]/.test(words[0]) && /^[A-Za-z]/.test(words[1])) return (words[0][0] + words[1][0]).toUpperCase();
        const first = Array.from(words[0] || String(email || '?'))[0] || '?';
        return first.toUpperCase();
    }
    function inTab(item, tab) {
        if (tab === 'all') return item.status !== 'not_work';
        if (tab === 'closed') return item.status === 'closed' || item.status === 'not_work';
        return item.status === tab;
    }

    const api = { timeAgo, gmailLink, staleDays, initials, inTab };
    if (typeof module === 'object' && module.exports) { module.exports = api; return; }

    const $ = id => document.getElementById(id);
    const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text !== undefined) n.textContent = text; return n; };
    const icon = name => { const i = el('i', 'fas ' + name); i.setAttribute('aria-hidden', 'true'); return i; };
    const client = () => root.TeamflowAuth && root.TeamflowAuth.client;
    const reduced = () => root.matchMedia && root.matchMedia('(prefers-reduced-motion: reduce)').matches;

    const S = { phase: 'loading', items: [], me: null, members: [], run: null, tab: 'new', seen: null, arriving: new Set(), busy: new Set(), message: '', entering: true };
    let loading = false, pollTimer = 0;

    async function load(quiet) {
        const c = client();
        if (!c || loading) return;
        loading = true;
        if (!quiet && S.phase !== 'ready') { S.phase = 'loading'; draw(); }
        try {
            const { data: { session } } = await c.auth.getSession();
            if (!session) { S.phase = 'signed-out'; S.items = []; return; }
            const members = await c.from('inbox_members').select('user_id,display_name');
            if (members.error) throw members.error;
            S.members = members.data || [];
            S.me = S.members.find(m => m.user_id === session.user.id) || null;
            if (!S.me) { S.phase = 'not-member'; S.items = []; return; }
            const [items, runs] = await Promise.all([
                c.from('business_inquiries').select('id,gmail_thread_id,from_name,from_email,subject,snippet,category,confidence,has_attachment,received_at,status,assignee,status_changed_at').order('received_at', { ascending: false }).limit(200),
                c.from('inbox_runs').select('checked_at,mailbox').order('checked_at', { ascending: false }).limit(1),
            ]);
            if (items.error || runs.error) throw items.error || runs.error;
            const fresh = items.data || [];
            // Mail that came in while the page was open flies in from the envelope.
            if (S.seen) fresh.forEach(i => { if (!S.seen.has(i.id)) S.arriving.add(i.id); });
            S.seen = new Set(fresh.map(i => i.id));
            S.items = fresh; S.run = (runs.data || [])[0] || null; S.phase = 'ready'; S.message = '';
        } catch {
            S.phase = 'error';
        } finally {
            loading = false;
            draw(); badge();
            root.dispatchEvent(new Event('inboxchange'));
        }
    }

    function counts() {
        const n = { new: 0, talking: 0, agreed: 0, closed: 0, all: 0 };
        S.items.forEach(i => { TABS.forEach(([t]) => { if (inTab(i, t)) n[t]++; }); });
        return n;
    }
    function badge() {
        const b = $('inbox-nav-count');
        if (!b) return;
        const n = S.phase === 'ready' ? counts().new : 0;
        b.textContent = n > 99 ? '99+' : String(n);
        b.hidden = n === 0;
        const env = $('inbox-envelope'), count = $('inbox-env-count');
        if (env) env.classList.toggle('has-mail', n > 0);
        if (count) count.textContent = n ? String(n) : '';
    }
    function deliver() {
        const env = $('inbox-envelope');
        if (!env || reduced()) return;
        env.classList.remove('is-delivering'); void env.offsetWidth; env.classList.add('is-delivering');
    }

    async function update(item, patch, extra) {
        const c = client();
        if (!c || S.busy.has(item.id)) return;
        S.busy.add(item.id); draw();
        try {
            const { error } = await c.from('business_inquiries').update(patch).eq('id', item.id);
            if (error) throw error;
            if (extra) await extra(c);
            Object.assign(item, patch, patch.status && patch.status !== item.status ? { status_changed_at: new Date().toISOString() } : {});
            S.message = '';
        } catch {
            S.message = 'บันทึกไม่สำเร็จ ลองใหม่อีกครั้ง หรือเข้าสู่ระบบใหม่';
        } finally {
            S.busy.delete(item.id); draw(); badge();
        }
    }
    function accept(item, card) {
        if (card && !reduced()) {
            card.classList.add('is-stamped');
            setTimeout(() => update(item, { status: 'talking', assignee: S.me.display_name }), 650);
        } else update(item, { status: 'talking', assignee: S.me.display_name });
    }
    function notWork(item) {
        if (!confirm('ย้าย "' + (item.subject || item.from_email) + '" ไปที่ไม่ใช่งาน?\nเมลจาก ' + item.from_email + ' จะไม่เข้ากล่องนี้อีก')) return;
        update(item, { status: 'not_work' }, async c => {
            const { error } = await c.from('inbox_ignored_senders').insert({ email: item.from_email });
            if (error && error.code !== '23505') throw error;
        });
    }

    function card(item, index) {
        const now = Date.now();
        const [catName, catIcon] = CATS[item.category] || CATS.other;
        const c = el('article', 'inbox-card status-' + item.status + (S.arriving.has(item.id) ? ' is-arriving' : '') + (S.busy.has(item.id) ? ' is-busy' : ''));
        c.style.setProperty('--i', String(Math.min(index, 12)));
        const av = el('div', 'inbox-avatar cat-' + item.category, initials(item.from_name, item.from_email));
        av.setAttribute('aria-hidden', 'true');
        const main = el('div', 'inbox-main');
        main.append(el('h3', 'inbox-subject', item.subject || '(ไม่มีหัวเรื่อง)'));
        const meta = el('p', 'inbox-meta');
        meta.append(document.createTextNode((item.from_name ? item.from_name + ' · ' : '') + item.from_email + ' · ' + timeAgo(item.received_at, now)));
        main.append(meta);
        if (item.snippet) main.append(el('p', 'inbox-snippet', item.snippet));
        const tags = el('div', 'inbox-tags');
        const cat = el('span', 'inbox-tag cat-' + item.category); cat.append(icon(catIcon), document.createTextNode(' ' + catName)); tags.append(cat);
        if (item.confidence === 'maybe' && item.status === 'new') tags.append(el('span', 'inbox-tag is-maybe', 'น่าจะใช่ ช่วยดูหน่อย'));
        if (item.has_attachment) { const a = el('span', 'inbox-tag'); a.append(icon('fa-paperclip'), document.createTextNode(' มีไฟล์แนบ')); tags.append(a); }
        if (item.status !== 'new') tags.append(el('span', 'inbox-tag status-tag status-' + item.status, STATUS[item.status]));
        if (item.assignee) { const a = el('span', 'inbox-tag'); a.append(icon('fa-user'), document.createTextNode(' ' + item.assignee + ' ดูแล')); tags.append(a); }
        const stale = staleDays(item, now);
        if (stale) { const s = el('span', 'inbox-tag is-stale'); s.append(icon('fa-clock'), document.createTextNode(' ไม่ได้อัปเดต ' + stale + ' วัน')); tags.append(s); }
        main.append(tags);

        const act = el('div', 'inbox-actions');
        const busy = S.busy.has(item.id);
        if (item.status === 'new') {
            const ok = el('button', 'btn btn-sm btn-primary inbox-accept'); ok.type = 'button'; ok.disabled = busy;
            ok.append(icon('fa-hand'), document.createTextNode(' รับเรื่อง')); ok.onclick = () => accept(item, c);
            act.append(ok);
        } else if (item.status !== 'not_work') {
            const sel = el('select', 'inbox-select'); sel.setAttribute('aria-label', 'สถานะของ ' + (item.subject || item.from_email)); sel.disabled = busy;
            ['talking', 'agreed', 'closed'].forEach(s => { const o = el('option', '', STATUS[s]); o.value = s; o.selected = item.status === s; sel.append(o); });
            sel.onchange = () => update(item, { status: sel.value });
            const who = el('select', 'inbox-select'); who.setAttribute('aria-label', 'ผู้ดูแล'); who.disabled = busy;
            const none = el('option', '', 'ยังไม่มีคนดูแล'); none.value = ''; who.append(none);
            S.members.forEach(m => { const o = el('option', '', m.display_name); o.value = m.display_name; o.selected = item.assignee === m.display_name; who.append(o); });
            who.onchange = () => update(item, { assignee: who.value || null });
            act.append(sel, who);
        } else {
            const back = el('button', 'btn btn-sm'); back.type = 'button'; back.disabled = busy; back.textContent = 'ย้ายกลับเป็นใหม่';
            back.onclick = () => update(item, { status: 'new', assignee: null }); act.append(back);
        }
        const href = gmailLink(S.run && S.run.mailbox, item.gmail_thread_id);
        if (href) { const g = el('a', 'btn btn-sm'); g.href = href; g.target = '_blank'; g.rel = 'noopener noreferrer'; g.append(icon('fa-arrow-up-right-from-square'), document.createTextNode(' เปิดใน Gmail')); act.append(g); }
        if (item.status === 'new') {
            const no = el('button', 'btn btn-sm inbox-quiet'); no.type = 'button'; no.disabled = busy; no.textContent = 'ไม่ใช่งาน'; no.onclick = () => notWork(item);
            act.append(no);
        }
        c.append(av, main, act, el('span', 'inbox-stamp', 'รับเรื่องแล้ว'));
        return c;
    }

    function signIn(box) {
        const form = el('form', 'card inbox-signin');
        form.append(el('h3', '', 'เข้าสู่ระบบเพื่อดูงานติดต่อ'),
            el('p', 'inbox-help', 'เมลติดต่องานมีข้อมูลของคนนอก จึงต้องเข้าสู่ระบบด้วยบัญชีทีม (บัญชีเดียวกับหน้าเผยแพร่คอนเทนต์) รหัส PIN ของเว็บอย่างเดียวเปิดไม่ได้'));
        const email = el('input'); email.type = 'email'; email.required = true; email.autocomplete = 'username';
        const pass = el('input'); pass.type = 'password'; pass.required = true; pass.autocomplete = 'current-password';
        const l1 = el('label', 'pub-field', 'อีเมล'), l2 = el('label', 'pub-field', 'รหัสผ่าน'); l1.append(email); l2.append(pass);
        const go = el('button', 'btn btn-primary', 'เข้าสู่ระบบ'); go.type = 'submit';
        const msg = el('p', 'inbox-help'); msg.setAttribute('role', 'status');
        form.append(l1, l2, go, msg);
        form.onsubmit = async e => {
            e.preventDefault(); form.inert = true;
            try {
                const { error } = await client().auth.signInWithPassword({ email: email.value.trim(), password: pass.value });
                pass.value = '';
                if (error) throw error;
                if (root.TeamflowAuth.refresh) root.TeamflowAuth.refresh();
                await load();
            } catch { msg.textContent = 'เข้าสู่ระบบไม่ได้ กรุณาตรวจอีเมลและรหัสผ่าน'; } finally { form.inert = false; }
        };
        box.append(form);
    }

    function draw() {
        const box = $('inbox-body');
        if (!box) return;
        box.replaceChildren();
        if (S.phase === 'loading') { box.append(el('div', 'empty-state', 'กำลังเปิดกล่องงานติดต่อ…')); return; }
        if (S.phase === 'signed-out') { signIn(box); return; }
        if (S.phase === 'not-member') { box.append(el('div', 'empty-state', 'บัญชีนี้ยังไม่ได้รับสิทธิ์ดูงานติดต่อ ให้ผู้ดูแลเพิ่มชื่อในรายชื่อสมาชิกกล่องงานติดต่อ (inbox_members)')); return; }
        if (S.phase === 'error') { box.append(el('div', 'empty-state', 'เปิดกล่องงานติดต่อไม่สำเร็จ ลองกด "โหลดใหม่" อีกครั้ง')); return; }

        const n = counts(), now = Date.now();
        const info = el('p', 'inbox-run');
        info.append(icon('fa-rotate'), document.createTextNode(S.run ? ' เช็คเมลล่าสุด ' + timeAgo(S.run.checked_at, now) : ' ยังไม่เคยเช็คเมล: ตั้งค่า Apps Script ใน Gmail ของช่องตาม supabase/INBOX-SETUP.md'));
        if (S.run && now - Date.parse(S.run.checked_at) > 3 * 3600000) { info.classList.add('is-late'); info.append(document.createTextNode(' · ระบบเช็คเมลหยุดไปนานแล้ว ตรวจ Apps Script ของช่อง')); }
        box.append(info);

        const stats = el('div', 'inbox-stats');
        [['new', 'ใหม่ ยังไม่มีคนรับ'], ['talking', 'กำลังคุย'], ['agreed', 'ตกลงแล้ว'], ['closed', 'ปิด / ไม่ใช่งาน']].forEach(([k, label]) => {
            const s = el('button', 'inbox-stat stat-' + k + (S.tab === k ? ' is-on' : '')); s.type = 'button';
            s.append(el('strong', '', String(n[k])), el('span', '', label));
            s.onclick = () => { S.tab = k; S.entering = true; draw(); };
            stats.append(s);
        });
        box.append(stats);

        const tabs = el('div', 'inbox-tabs'); tabs.setAttribute('role', 'tablist');
        TABS.forEach(([k, label]) => {
            const t = el('button', 'inbox-tab' + (S.tab === k ? ' is-on' : ''), label + (n[k] ? ' ' + n[k] : '')); t.type = 'button';
            t.setAttribute('role', 'tab'); t.setAttribute('aria-selected', String(S.tab === k));
            t.onclick = () => { S.tab = k; S.entering = true; draw(); };
            tabs.append(t);
        });
        box.append(tabs);
        if (S.message) box.append(el('p', 'inbox-error', S.message));

        // Cards slide in when the page opens or the tab changes, not on every quiet refresh.
        const list = el('div', 'inbox-list' + (S.entering ? ' is-entering' : ''));
        S.entering = false;
        const shown = S.items.filter(i => inTab(i, S.tab));
        if (!shown.length) {
            const empty = el('div', 'inbox-empty');
            empty.append(icon(S.tab === 'new' ? 'fa-mug-hot' : 'fa-inbox'), el('p', '', S.tab === 'new' ? 'ไม่มีงานติดต่อใหม่ รับเรื่องครบหมดแล้ว' : 'ยังไม่มีเรื่องในหมวดนี้'));
            list.append(empty);
        }
        shown.forEach((i, x) => list.append(card(i, x)));
        box.append(list);
        if (S.arriving.size) { deliver(); setTimeout(() => S.arriving.clear(), 1600); }
    }

    function render() {
        const page = $('page-inbox');
        if (page && !page.dataset.ready) {
            page.dataset.ready = '1';
            const reload = $('inbox-reload');
            if (reload) reload.onclick = () => load();
        }
        S.entering = true;
        draw();
        load(S.phase === 'ready');
    }
    function start() {
        // Keeps the menu count fresh; the page itself refreshes every minute while open.
        root.addEventListener('publisherchange', () => load(true));
        clearInterval(pollTimer);
        pollTimer = setInterval(() => {
            const open = $('page-inbox') && $('page-inbox').classList.contains('active');
            if (document.visibilityState === 'visible' && (open || S.phase === 'ready')) load(true);
        }, 60000);
        setTimeout(() => load(true), 1500);
    }
    // For the dashboard card: only counts, and only once a member is signed in.
    function summary() {
        if (S.phase !== 'ready') return { phase: S.phase };
        const now = Date.now(), n = counts();
        return { phase: 'ready', new: n.new, talking: n.talking, stale: S.items.filter(i => staleDays(i, now)).length };
    }
    root.InboxPage = { render, summary };
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
})(typeof window !== 'undefined' ? window : globalThis);
