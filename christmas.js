// Christmas decorations for both studios. Everything here is decoration only:
// it never covers data (snow falls behind the cards, characters sit in empty
// corners) and ignores the mouse. html[data-season="xmas"] (set in theme-init.js)
// switches it on; the sidebar button switches it on/off for this device.
(function () {
    const html = document.documentElement;
    const reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    // ---- Original characters (drawn for Team Flow) ------------------------------
    const CHARACTERS = {
        // อีนิล's little ghost in a Santa hat
        ghost: `<svg viewBox="0 0 100 112" aria-hidden="true">
            <path d="M18 62 Q18 26 50 26 Q82 26 82 62 L82 96 Q75 106 68 96 Q61 86 54 96 Q47 106 40 96 Q33 86 26 96 Q22 102 18 96 Z" fill="#F7FBFF" stroke="#C9D6E6" stroke-width="2"/>
            <path d="M18 66 Q8 70 10 80 Q16 76 20 76 Z M82 66 Q92 70 90 80 Q84 76 80 76 Z" fill="#F7FBFF" stroke="#C9D6E6" stroke-width="2"/>
            <ellipse cx="39" cy="60" rx="5" ry="7" fill="#1E2433"/><ellipse cx="61" cy="60" rx="5" ry="7" fill="#1E2433"/>
            <circle cx="40.5" cy="57.5" r="1.8" fill="#fff"/><circle cx="62.5" cy="57.5" r="1.8" fill="#fff"/>
            <ellipse cx="31" cy="71" rx="5" ry="3" fill="#FF9BB0" opacity=".8"/><ellipse cx="69" cy="71" rx="5" ry="3" fill="#FF9BB0" opacity=".8"/>
            <path d="M45 72 Q50 77 55 72" fill="none" stroke="#1E2433" stroke-width="2.4" stroke-linecap="round"/>
            <path d="M24 36 Q34 4 66 10 Q84 14 90 28 L76 32 Q70 22 60 24 Q46 26 44 38 Z" fill="#E2384D"/>
            <rect x="20" y="31" width="58" height="11" rx="5.5" fill="#fff" transform="rotate(-6 49 36)"/>
            <circle cx="88" cy="28" r="7" fill="#fff"/>
        </svg>`,
        snowman: `<svg viewBox="0 0 100 120" aria-hidden="true">
            <path d="M24 74 L6 58 M76 74 L94 56 M10 62 L4 56 M90 60 L97 54" stroke="#7A4E2D" stroke-width="3.5" stroke-linecap="round"/>
            <circle cx="50" cy="92" r="26" fill="#fff" stroke="#C9D6E6" stroke-width="2"/>
            <circle cx="50" cy="48" r="20" fill="#fff" stroke="#C9D6E6" stroke-width="2"/>
            <path d="M28 62 Q50 72 72 62 L72 69 Q50 79 28 69 Z" fill="#E2384D"/>
            <path d="M60 68 L66 88 L57 88 L54 70 Z" fill="#C92A3E"/>
            <circle cx="43" cy="44" r="3" fill="#1E2433"/><circle cx="57" cy="44" r="3" fill="#1E2433"/>
            <path d="M50 49 L64 53 L50 54 Z" fill="#FF8A2B"/>
            <path d="M44 56 Q50 60 56 56" fill="none" stroke="#1E2433" stroke-width="2" stroke-linecap="round"/>
            <circle cx="50" cy="86" r="3" fill="#2FB57A"/><circle cx="50" cy="98" r="3" fill="#E2384D"/>
            <path d="M32 30 Q50 14 68 30 Z" fill="#2FB57A"/><rect x="30" y="28" width="40" height="7" rx="3.5" fill="#F5C451"/>
            <circle cx="50" cy="16" r="5" fill="#F5C451"/>
        </svg>`,
        gingerbread: `<svg viewBox="0 0 100 112" aria-hidden="true">
            <path d="M50 8 a19 19 0 0 1 12 34 L82 46 a8 8 0 0 1 0 16 L66 60 L72 94 a8 8 0 0 1 -15 4 L50 80 L43 98 a8 8 0 0 1 -15 -4 L34 60 L18 62 a8 8 0 0 1 0 -16 L38 42 A19 19 0 0 1 50 8 Z" fill="#C8814A" stroke="#9C5F31" stroke-width="2"/>
            <path d="M14 54 Q18 50 22 54 M78 54 Q82 50 86 54 M33 90 Q37 86 41 90 M59 90 Q63 86 67 90" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/>
            <circle cx="43" cy="24" r="3" fill="#3B2314"/><circle cx="57" cy="24" r="3" fill="#3B2314"/>
            <path d="M43 32 Q50 38 57 32" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/>
            <ellipse cx="37" cy="30" rx="3.5" ry="2.2" fill="#FF9BB0" opacity=".9"/><ellipse cx="63" cy="30" rx="3.5" ry="2.2" fill="#FF9BB0" opacity=".9"/>
            <path d="M50 46 L40 40 L40 52 Z M50 46 L60 40 L60 52 Z" fill="#E2384D"/><circle cx="50" cy="46" r="3" fill="#C92A3E"/>
            <circle cx="50" cy="60" r="3.4" fill="#2FB57A"/><circle cx="50" cy="71" r="3.4" fill="#F5C451"/>
        </svg>`,
        reindeer: `<svg viewBox="0 0 100 104" aria-hidden="true">
            <path d="M34 34 L26 14 M26 14 L16 10 M26 14 L22 4 M29 22 L20 22 M66 34 L74 14 M74 14 L84 10 M74 14 L78 4 M71 22 L80 22" stroke="#8A5A35" stroke-width="4" stroke-linecap="round" fill="none"/>
            <ellipse cx="24" cy="44" rx="11" ry="6" fill="#A8744A" transform="rotate(-25 24 44)"/><ellipse cx="76" cy="44" rx="11" ry="6" fill="#A8744A" transform="rotate(25 76 44)"/>
            <ellipse cx="50" cy="60" rx="25" ry="28" fill="#A8744A"/>
            <ellipse cx="50" cy="76" rx="16" ry="12" fill="#E9CBA7"/>
            <circle cx="41" cy="54" r="3.6" fill="#1E2433"/><circle cx="59" cy="54" r="3.6" fill="#1E2433"/>
            <circle cx="42.2" cy="52.6" r="1.2" fill="#fff"/><circle cx="60.2" cy="52.6" r="1.2" fill="#fff"/>
            <circle class="xmas-nose" cx="50" cy="70" r="7" fill="#E2384D"/>
            <path d="M45 81 Q50 85 55 81" fill="none" stroke="#5A3A22" stroke-width="2" stroke-linecap="round"/>
            <path d="M30 86 Q50 96 70 86 L70 92 Q50 102 30 92 Z" fill="#2FB57A"/><circle cx="50" cy="95" r="4" fill="#F5C451"/>
        </svg>`,
        sleigh: `<svg viewBox="0 0 150 44" aria-hidden="true">
            <path d="M8 30 L28 30 M34 30 L54 30" stroke="#F5C451" stroke-width="1.5"/>
            <g fill="#8A5A35"><ellipse cx="18" cy="24" rx="9" ry="5"/><circle cx="27" cy="17" r="4"/><path d="M12 27 l-2 8 M24 27 l2 8" stroke="#8A5A35" stroke-width="2"/></g>
            <g fill="#8A5A35"><ellipse cx="44" cy="24" rx="9" ry="5"/><circle cx="53" cy="17" r="4"/><path d="M38 27 l-2 8 M50 27 l2 8" stroke="#8A5A35" stroke-width="2"/></g>
            <path d="M27 14 l-2 -7 M27 14 l3 -6 M53 14 l-2 -7 M53 14 l3 -6" stroke="#8A5A35" stroke-width="1.6" stroke-linecap="round"/>
            <circle cx="30" cy="17" r="1.8" fill="#E2384D"/><circle cx="56" cy="17" r="1.8" fill="#E2384D"/>
            <path d="M62 30 L80 30 Q72 18 86 16 L118 16 Q124 30 112 34 L70 34 Z" fill="#E2384D"/>
            <path d="M64 38 L118 38 Q128 38 128 30" fill="none" stroke="#F5C451" stroke-width="2.4" stroke-linecap="round"/>
            <rect x="92" y="6" width="12" height="11" rx="1.5" fill="#2FB57A"/><rect x="104" y="9" width="10" height="8" rx="1.5" fill="#F5C451"/>
            <path d="M98 6 V17 M92 11 H104" stroke="#F5C451" stroke-width="1.4"/>
        </svg>`,
    };
    const STUDIO_CAST = { enil: ['ghost', 'snowman'], ladyploy: ['gingerbread', 'reindeer'] };

    function el(tag, className, htmlText) {
        const node = document.createElement(tag);
        node.className = className;
        if (htmlText) node.innerHTML = htmlText; // only our own constant SVG strings
        node.setAttribute('aria-hidden', 'true');
        return node;
    }
    function character(name, extra) { return el('span', 'xmas-char xmas-' + name + (extra ? ' ' + extra : ''), CHARACTERS[name]); }

    // ---- Decorations ---------------------------------------------------------------
    let built = false, snow = null;
    function build() {
        if (built) return;
        built = true;
        const main = document.querySelector('.main-content');
        // Light garland across the top, with a sleigh flying past now and then.
        const garland = el('div', 'xmas-garland');
        const bulbs = el('div', 'xmas-bulbs');
        for (let i = 0; i < 70; i++) { const b = el('span', 'xmas-bulb'); b.style.setProperty('--i', i); bulbs.append(b); }
        garland.append(bulbs, el('span', 'xmas-sleigh', CHARACTERS.sleigh));
        main.prepend(garland);
        // A character pair in each studio's hero banner.
        document.querySelectorAll('.studio-hero').forEach(hero => {
            const cast = hero.classList.contains('lp-hero') ? STUDIO_CAST.ladyploy : STUDIO_CAST.enil;
            const group = el('div', 'xmas-hero-cast');
            group.append(character(cast[0], 'bob'), character(cast[1], 'bob late'));
            hero.append(group);
        });
        // A little scene in the sidebar above the theme buttons.
        const scene = el('div', 'xmas-sidebar-scene');
        scene.append(character('ghost', 'bob'), character('snowman', 'bob late'), character('gingerbread', 'bob'), character('reindeer', 'bob late'));
        document.getElementById('themeToggle').before(scene);
        snow = startSnow();
    }
    function teardown() {
        if (!built) return;
        built = false;
        document.querySelectorAll('.xmas-garland, .xmas-hero-cast, .xmas-sidebar-scene, .xmas-snow').forEach(n => n.remove());
        if (snow) { snow.stop(); snow = null; }
    }

    // Snow falls on a canvas behind the page content, so it only shows between cards.
    function startSnow() {
        if (reduceMotion) return null;
        const canvas = el('canvas', 'xmas-snow');
        document.body.prepend(canvas);
        const ctx = canvas.getContext('2d');
        let w = 0, h = 0, raf = 0, flakes = [];
        function resize() {
            const dpr = Math.min(window.devicePixelRatio || 1, 2);
            w = window.innerWidth; h = window.innerHeight;
            canvas.width = w * dpr; canvas.height = h * dpr;
            ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
            const count = Math.round(Math.min(110, w * h / 14000));
            while (flakes.length < count) flakes.push(newFlake(true));
            flakes.length = count;
        }
        function newFlake(anywhere) {
            return { x: Math.random() * w, y: anywhere ? Math.random() * h : -10, r: 1 + Math.random() * 2.6,
                vy: 0.35 + Math.random() * 0.9, phase: Math.random() * 6.28, sway: 0.3 + Math.random() * 0.7 };
        }
        function frame(t) {
            ctx.clearRect(0, 0, w, h);
            ctx.fillStyle = getComputedStyle(html).getPropertyValue('--x-flake').trim() || '#fff';
            for (const f of flakes) {
                f.y += f.vy;
                f.x += Math.sin(t / 1400 + f.phase) * f.sway * 0.5;
                if (f.y > h + 6) Object.assign(f, newFlake(false));
                ctx.globalAlpha = 0.45 + f.r / 6;
                ctx.beginPath(); ctx.arc(f.x, f.y, f.r, 0, 6.283); ctx.fill();
            }
            raf = requestAnimationFrame(frame);
        }
        function visibility() { cancelAnimationFrame(raf); if (!document.hidden) raf = requestAnimationFrame(frame); }
        resize();
        window.addEventListener('resize', resize);
        document.addEventListener('visibilitychange', visibility);
        raf = requestAnimationFrame(frame);
        return { stop() { cancelAnimationFrame(raf); window.removeEventListener('resize', resize); document.removeEventListener('visibilitychange', visibility); } };
    }

    // ---- On/off switch in the sidebar ----------------------------------------------
    const toggle = document.createElement('button');
    toggle.type = 'button';
    toggle.className = 'theme-toggle xmas-toggle';
    function label() {
        const on = html.dataset.season === 'xmas';
        toggle.innerHTML = '<i class="fas fa-tree"></i> <span>ธีมคริสต์มาส: ' + (on ? 'เปิด' : 'ปิด') + '</span>';
        toggle.setAttribute('aria-pressed', String(on));
    }
    toggle.onclick = () => {
        const on = html.dataset.season !== 'xmas';
        if (on) html.dataset.season = 'xmas'; else delete html.dataset.season;
        try { localStorage.setItem('teamflow_xmas', on ? 'on' : 'off'); } catch (_) { /* per-device only */ }
        if (on) build(); else teardown();
        label();
    };
    document.getElementById('themeToggle').after(toggle);
    label();
    if (html.dataset.season === 'xmas') build();
})();
