// "คลังสกิล" page: every version of the team's Claude skills kept in Google Drive
// "WORK 🎬 > 4.คลังสกิล" (written by tools/skillhub/skillhub.ps1 on each computer).
// The list comes from the Supabase function (action "skills"); this page only shows it
// and hands out ready-made lines to give Claude. Installing/sending happens on each computer.
(function (root) {
    const DRIVE_FUNCTION = 'swift-api';

    function thaiDate(iso) {
        const t = Date.parse(iso);
        if (!Number.isFinite(t)) return '';
        return new Intl.DateTimeFormat('th-TH', { timeZone: 'Asia/Bangkok', day: 'numeric', month: 'short', year: '2-digit', hour: '2-digit', minute: '2-digit' }).format(t) + ' น.';
    }
    function sizeText(bytes) {
        const n = Number(bytes) || 0;
        return n >= 1048576 ? (n / 1048576).toFixed(1) + ' MB' : Math.max(1, Math.round(n / 1024)) + ' KB';
    }
    // Buttons open the helper installed on each computer (tools/skillhub/skillhub.ps1, "link" command).
    const LINK = 'teamflow-skill:';
    const SKILL_NAME = /^[a-z0-9][a-z0-9-]{0,63}$/;
    function hubLink(action, name, version) {
        if (action === 'new') return LINK + 'new';
        if (!SKILL_NAME.test(String(name))) return '';
        return LINK + action + '/' + name + (action === 'install' && Number.isInteger(version) && version > 0 ? '/v' + version : '');
    }

    const api = { sizeText, hubLink };
    if (typeof module === 'object' && module.exports) { module.exports = api; return; }

    const $ = id => document.getElementById(id);
    let state = { status: 'idle', data: null }, loadedAt = 0, loading = false;

    function el(tag, className, text) {
        const node = document.createElement(tag);
        if (className) node.className = className;
        if (text !== undefined) node.textContent = text;
        return node;
    }
    // A button that opens the helper on this computer. If the browser stays in front, the helper is
    // probably not installed yet, so say how to set it up.
    let hintTimer = 0;
    function hubButton(action, name, version, label, icon, primary) {
        const a = el('a', 'btn btn-sm skill-hub-link' + (primary ? ' btn-primary' : ''));
        const href = hubLink(action, name, version);
        if (!href) return a;
        a.href = href;
        a.append(el('i', 'fas ' + icon), document.createTextNode(' ' + label));
        return a;
    }
    // The browser cannot see which version is on this computer, so it remembers the version last
    // installed from this browser. Until that reaches the newest one, the install button stands out.
    const SEEN = 'teamflow-skill-installed:';
    function installedHere(name) {
        try { return Number(localStorage.getItem(SEEN + name)) || 0; } catch { return 0; }
    }
    function rememberInstall(name, version) {
        try { localStorage.setItem(SEEN + name, String(version)); } catch { /* private mode: no memory */ }
    }
    function installButton(s, latest) {
        const isNew = installedHere(s.name) < latest.version;
        const a = hubButton('install', s.name, 0, isNew ? 'มีอัปเดตใหม่ v' + latest.version + ' · ติดตั้งเลย' : 'ติดตั้ง / อัปเดต', isNew ? 'fa-circle-arrow-down' : 'fa-download', !isNew);
        a.dataset.skill = s.name; a.dataset.version = String(latest.version);
        if (isNew) { a.classList.add('skill-update-new'); a.title = 'ในคลังมี v' + latest.version + ' ที่เครื่องนี้ยังไม่ได้กดติดตั้ง'; }
        return a;
    }
    function markInstalled(a) {
        const name = a.dataset.skill, version = Number(a.dataset.version);
        if (!name || !version) return;
        const before = installedHere(name);
        rememberInstall(name, version);
        // Going back to an older version: redraw so the newest one stands out again.
        if (version < before) { setTimeout(draw, 0); return; }
        if (!a.classList.contains('skill-update-new')) return;
        a.classList.remove('skill-update-new'); a.classList.add('btn-primary'); a.removeAttribute('title');
        a.replaceChildren(el('i', 'fas fa-download'), document.createTextNode(' ติดตั้ง / อัปเดต'));
    }
    function watchHubLinks(scope) {
        scope.addEventListener('click', e => {
            const a = e.target.closest && e.target.closest('a.skill-hub-link');
            if (!a || !a.href) return;
            markInstalled(a);
            const note = $('skills-hint');
            if (note) note.hidden = true;
            clearTimeout(hintTimer);
            const blurred = () => { clearTimeout(hintTimer); };
            root.addEventListener('blur', blurred, { once: true });
            hintTimer = setTimeout(() => {
                root.removeEventListener('blur', blurred);
                if (note && document.hasFocus()) note.hidden = false;
            }, 2500);
        });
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

    // Preview pictures come through the same function (Drive files are private); fetched once each, on demand.
    const images = new Map();
    function imageData(name, version) {
        const key = name + '@' + version;
        if (!images.has(key)) {
            images.set(key, sb.functions.invoke(DRIVE_FUNCTION, { body: { action: 'skill-image', skill: name, version } })
                .then(({ data }) => (data && data.ok && /^image\/(jpeg|png|webp)$/.test(data.mime) && typeof data.data === 'string') ? 'data:' + data.mime + ';base64,' + data.data : null)
                .catch(() => null));
        }
        return images.get(key);
    }
    function picture(name, v, className) {
        const fig = el('figure', className);
        const img = el('img');
        img.alt = 'ภาพตัวอย่างงานจาก ' + name + ' v' + v.version;
        img.loading = 'lazy'; img.decoding = 'async';
        fig.append(img, el('figcaption', '', 'ตัวอย่างงานจาก v' + v.version));
        fig.classList.add('is-loading');
        imageData(name, v.version).then(src => { if (src) { img.src = src; fig.classList.remove('is-loading'); } else fig.remove(); });
        return fig;
    }

    function skillCard(s) {
        const latest = s.versions[0];
        const isTool = s.kind === 'tool';
        const card = el('article', 'card skill-card' + (isTool ? ' is-tool' : ''));
        if (latest && latest.has_image) card.append(picture(s.name, latest, 'skill-picture'));
        const head = el('div', 'skill-head');
        const names = el('div', 'skill-names');
        names.append(el('h3', 'skill-name', s.title || s.name));
        if (s.title) names.append(el('code', 'skill-code', s.name));
        head.append(names, el('span', 'skill-badge', latest ? 'v' + latest.version : 'ยังไม่มีเวอร์ชัน'));
        card.append(head);
        card.append(el('span', 'skill-kind', isTool ? 'ตัวช่วยระบบ' : 'สกิลทำงาน'));
        if (s.about) card.append(el('p', 'skill-about', s.about));
        if ((s.maintainers || []).length) card.append(el('p', 'skill-meta', 'ผู้ดูแล (ส่งเวอร์ชันใหม่ได้): ' + s.maintainers.join(', ')));
        if (latest) {
            card.append(el('p', 'skill-meta', 'ล่าสุดโดย ' + (latest.author || '—') + ' · ' + thaiDate(latest.published_at) + (latest.file_count ? ' · ' + latest.file_count + ' ไฟล์' : '') + ' · ' + sizeText(latest.size)));
            if (latest.notes) {
                const notes = el('p', 'skill-notes');
                notes.append(el('strong', '', 'v' + latest.version + ' เปลี่ยนอะไร: '), document.createTextNode(latest.notes));
                card.append(notes);
            }
            const actions = el('div', 'skill-actions');
            actions.append(installButton(s, latest), hubButton('publish', s.name, 0, 'ส่งเวอร์ชันใหม่', 'fa-cloud-arrow-up', false));
            // Helper tools run scripts on the computer, so a claude.ai upload would not work.
            if (!isTool) actions.append(link(latest.link, 'ดาวน์โหลด zip (claude.ai)'));
            card.append(actions);
        }
        (s.issues || []).forEach(i => card.append(el('p', 'drive-note', '⚠ ' + i)));
        if (s.versions.length > 1) {
            const more = el('details', 'skill-history');
            more.append(el('summary', '', 'เวอร์ชันก่อนหน้า (' + (s.versions.length - 1) + ')'));
            const list = el('ol', 'skill-versions');
            const pics = [];
            s.versions.slice(1).forEach(v => {
                const li = el('li');
                const text = el('div', 'skill-version-text');
                text.append(el('strong', '', 'v' + v.version), document.createTextNode(' · ' + (v.author || '—') + ' · ' + thaiDate(v.published_at) + (v.notes ? ' — ' + v.notes : '') + ' '));
                if (!isTool) text.append(link(v.link, 'zip'), document.createTextNode(' '));
                const back = hubButton('install', s.name, v.version, 'ย้อนไปเวอร์ชันนี้', 'fa-clock-rotate-left', false);
                back.dataset.skill = s.name; back.dataset.version = String(v.version);
                text.append(back);
                li.append(text);
                if (v.has_image) pics.push([li, v]);
                list.append(li);
            });
            // Older pictures load only when the history is opened, side by side with their version.
            more.addEventListener('toggle', () => {
                if (!more.open) return;
                pics.splice(0).forEach(([li, v]) => li.prepend(picture(s.name, v, 'skill-thumb')));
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
        if (!skills.length) { box.append(el('div', 'empty-state', 'ยังไม่มีสกิลในคลัง กดปุ่ม "ส่งสกิลใหม่ขึ้นคลัง" ด้านบนเพื่อส่งสกิลแรก')); return; }
        skills.forEach(s => box.append(skillCard(s)));
    }

    function render() {
        const page = $('page-skills');
        if (page && !page.dataset.ready) {
            page.dataset.ready = '1';
            watchHubLinks(page);
            const reload = $('skills-reload');
            if (reload) reload.onclick = () => load(true);
        }
        draw();
        load(false);
    }
    root.SkillsPage = { render };
})(typeof window !== 'undefined' ? window : globalThis);
