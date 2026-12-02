// Apply the saved preference before paint; Midnight is the default for new visitors.
try {
    document.documentElement.dataset.theme = localStorage.getItem('teamflow_theme') === 'light' ? 'light' : 'dark';
} catch (_) {
    document.documentElement.dataset.theme = 'dark';
}
// Apply the last-used studio before paint so its theme never flashes. The app
// confirms the database supports studios before loading any non-default studio.
try {
    document.documentElement.dataset.studio = localStorage.getItem('teamflow_studio') === 'ladyploy' ? 'ladyploy' : 'enil';
} catch (_) {
    document.documentElement.dataset.studio = 'enil';
}
// Christmas decorations: on by default from 1 Dec to 6 Jan (Thai time); each device can switch them on/off.
(function () {
    var thai = new Date(Date.now() + 7 * 3600000), m = thai.getUTCMonth() + 1, d = thai.getUTCDate();
    var season = m === 12 || (m === 1 && d <= 6), choice = null;
    try { choice = localStorage.getItem('teamflow_xmas'); } catch (_) { /* per-device preference only */ }
    if (choice === 'on' || (choice !== 'off' && season)) document.documentElement.dataset.season = 'xmas';
})();
