// "คลังสกิล" page: every version of the team's Claude skills kept in Google Drive
// "WORK 🎬 > 4.คลังสกิล" (written by tools/skillhub/skillhub.ps1 on each computer).
// The list comes from the Supabase function (action "skills"); this page only shows it
// and hands out ready-made lines to give Claude. Installing/sending happens on each computer.
(function (root) {
    const DRIVE_FUNCTION = 'swift-api';
    const HUB_SKILL = 'teamflow-skill-hub';

    function thaiDate(iso) {
        const t = Date.parse(iso);
        if (!Number.isFinite(t)) return '';
        return new Intl.DateTimeFormat('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: '2-digit', hour: '2-digit', minute: '2-digit' }).format(t) + ' น.';
    }
    function sizeText(bytes) {
        const n = Number(bytes) || 0;
        return n >= 1048576 ? (n / 1048576).toFixed(1) + ' MB' : Math.max(1, Math.round(n / 1024)) + ' KB';
    }
    // What to tell Claude on a computer that has the hub skill.
    function installPrompt(name, version, latest) {
        return version === latest ? 'อัปเดตสกิล ' + name + ' จากคลังสกิลทีมเป็นเวอร์ชันล่าสุด'
            : 'ติดตั้งสกิล ' + name + ' v' + version + ' จากคลังสกิลทีม (ย้อนเวอร์ชัน)';
    }
    const FIRST_TIME = 'ติดตั้งตัวช่วยคลังสกิลทีมให้หน่อย: เปิดแฟ้ม "4.คลังสกิล" ใน Google Drive ของเครื่องนี้ (เช่น G:\\My Drive\\...) ' +
        'แล้วรัน powershell -NoProfile -ExecutionPolicy Bypass -File "<แฟ้ม 4.คลังสกิล>\\skillhub.ps1" install ' + HUB_SKILL;

    const api = { installPrompt, sizeText, FIRST_TIME };
    if (typeof module === 'object' && module.exports) { module.exports = api; return; }

    const $ = id => document.getElementById(id);
    let state = { status: 'idle', data: null }, loadedAt = 0, loading = false;

    function el(tag, className, text) {
        const node = document.createElement(tag);
        if (className) node.className = className;
        if (text !== undefined) node.textContent = text;
        return node;
    }
    function copyButton(label, text) {
        const b = el('button', 'btn btn-sm skill-copy');
        b.type = 'button';
        b.append(el('i', 'fas fa-copy'), document.createTextNode(' ' + label));
        b.onclick = async () => {
            try { await navigator.clipboard.writeText(text); b.lastChild.textContent = ' คัดลอกแล้ว'; }
            catch { root.prompt('คัดลอกข้อความนี้', text); }
            setTimeout(() => { b.lastChild.textContent = ' ' + label; }, 1800);
        };
        return b;
    }
    function link(href, text) {
        const a = el('a', 'skill-link', text);
        try { const u = new URL(href); if (u.protocol === 'https:' && /(^|\.)google\.com$/.test(u.hostname)) a.href = u.href; } catch { /* no link */ }
        a.target = '_blank'; a.rel = 'noopener noreferrer';
        return a;
    }

    async function load(force) {
        if (loading || (!force && Date.now() - loadedAt < 60000 && state.status === 'ready')) return;
        loading = true; state = { status: 'loading', data: state.data }; draw();
        try {
            const { data, error } = await sb.functions.invoke(DRIVE_FUNCTION, { body: { action: 'skills' } });
            if (error) state = { status: 'error', message: 'โหลดคลังสกิลไม่สำเร็จ กรุณาลองใหม่ภายหลัง' };
            else if (!data || data.ok === false) state = { status: 'error', message: 'โหลดคลังสกิลไม่สำเร็จ: ' + String((data && data.error) || '') };
            else { state = { status: 'ready', data }; loadedAt = Date.now(); }
        } catch { state = { status: 'error', message: 'โหลดคลังสกิลไม่สำเร็จ กรุณาลองใหม่ภายหลัง' }; }
        loading = false; draw();
    }

    function skillCard(s) {
        const latest = s.versions[0];
        const card = el('article', 'card skill-card');
        const head = el('div', 'skill-head');
        head.append(el('h3', 'skill-name', s.name), el('span', 'skill-badge', latest ? 'v' + latest.version : 'ยังไม่มีเวอร์ชัน'));
        card.append(head);
        if (latest) {
            card.append(el('p', 'skill-meta', 'ล่าสุดโดย ' + (latest.author || '—') + ' · ' + thaiDate(latest.published_at) + (latest.file_count ? ' · ' + latest.file_count + ' ไฟล์' : '') + ' · ' + sizeText(latest.size)));
            if (latest.notes) card.append(el('p', 'skill-notes', latest.notes));
            const actions = el('div', 'skill-actions');
            actions.append(copyButton('คำสั่งให้ Claude อัปเดต', installPrompt(s.name, latest.version, latest.version)), link(latest.link, 'ดาวน์โหลด zip (claude.ai)'));
            card.append(actions);
        }
        (s.issues || []).forEach(i => card.append(el('p', 'drive-note', '⚠ ' + i)));
        if (s.versions.length > 1) {
            const more = el('details', 'skill-history');
            more.append(el('summary', '', 'เวอร์ชันก่อนหน้า (' + (s.versions.length - 1) + ')'));
            const list = el('ol', 'skill-versions');
            s.versions.slice(1).forEach(v => {
                const li = el('li');
                li.append(el('strong', '', 'v' + v.version), document.createTextNode(' · ' + (v.author || '—') + ' · ' + thaiDate(v.published_at) + (v.notes ? ' — ' + v.notes : '') + ' '));
                li.append(link(v.link, 'zip'), document.createTextNode(' '), copyButton('ย้อนไปเวอร์ชันนี้', installPrompt(s.name, v.version, latest.version)));
                list.append(li);
            });
            more.append(list);
            card.append(more);
        }
        return card;
    }

    function draw() {
        const box = $('skills-list');
        if (!box) return;
        box.replaceChildren();
        if (state.status === 'loading' && !state.data) { box.append(el('div', 'empty-state', 'กำลังโหลดคลังสกิล…')); return; }
        if (state.status === 'error') { box.append(el('div', 'empty-state', state.message)); return; }
        const data = state.data;
        if (!data) return;
        if (!data.shared) {
            box.append(el('div', 'empty-state', data.ambiguous ? 'เจอแฟ้มชื่อ 4.คลังสกิล มากกว่า 1 แฟ้มใน Drive ให้เหลือแฟ้มเดียว'
                : 'ระบบยังไม่เห็นแฟ้ม 4.คลังสกิล ใน Google Drive: แชร์แฟ้มนี้ให้ service account (teamflow-drive@…) อย่างน้อยเป็น Viewer'));
            return;
        }
        const skills = data.skills.filter(s => s.versions.length || (s.issues || []).length);
        if (!skills.length) { box.append(el('div', 'empty-state', 'ยังไม่มีสกิลในคลัง ส่งสกิลแรกได้โดยบอก Claude ว่า "ส่งสกิล <ชื่อ> ขึ้นคลังสกิลทีม"')); return; }
        skills.forEach(s => box.append(skillCard(s)));
    }

    function render() {
        const firstTime = $('skills-first-time');
        if (firstTime && !firstTime.dataset.ready) {
            firstTime.dataset.ready = '1';
            firstTime.append(copyButton('คัดลอกคำสั่งติดตั้งครั้งแรก', FIRST_TIME));
            const reload = $('skills-reload');
            if (reload) reload.onclick = () => load(true);
        }
        draw();
        load(false);
    }

    root.SkillsPage = { render };
})(typeof window !== 'undefined' ? window : globalThis);
