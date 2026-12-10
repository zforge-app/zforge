/* Shared building blocks of the iPhone and iPhone Duo mock pages.
   Conventions (approved in iphone-duo-mocks.html):
   - Liquid Glass only on the control layer; content stays on standard backgrounds.
   - Tab bar = navigation, toolbar = actions, one prominent action at the trailing end.
   - iPhone Duo: bars rotate onto the side strip; top-bar items at its top, bottom-bar items at its bottom. */
const P = {
  folder: '<path d="M3 7.5A2.5 2.5 0 0 1 5.5 5h4l2 2.2h7A2.5 2.5 0 0 1 21 9.7v7.8A2.5 2.5 0 0 1 18.5 20h-13A2.5 2.5 0 0 1 3 17.5z" fill="currentColor" stroke="none"/>',
  zip: '<rect x="5" y="3" width="14" height="18" rx="2.5" fill="currentColor" stroke="none"/><path d="M12 5v2m0 2v2m0 2v2" stroke="#fff" stroke-width="2"/>',
  img: '<rect x="3" y="5" width="18" height="14" rx="2.5" fill="currentColor" stroke="none"/><path d="M6 16l4-4 3 3 2-2 3 3" stroke="#fff"/>',
  doc: '<path d="M7 3h7l4 4v12a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z" fill="currentColor" stroke="none"/><path d="M9 12h6M9 15h6" stroke="#fff"/>',
  back: '<path d="M15 5l-7 7 7 7"/>',
  chev: '<path d="M9 6l6 6-6 6"/>',
  chevd: '<path d="M6 9l6 6 6-6"/>',
  updown: '<path d="M8 9.5l4-4 4 4M8 14.5l4 4 4-4"/>',
  more: '<circle cx="5.5" cy="12" r="1.4" fill="currentColor"/><circle cx="12" cy="12" r="1.4" fill="currentColor"/><circle cx="18.5" cy="12" r="1.4" fill="currentColor"/>',
  share: '<path d="M12 15V4m0 0l-4 4m4-4l4 4M6 12v6a2 2 0 0 0 2 2h8a2 2 0 0 0 2-2v-6"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>',
  clock: '<circle cx="12" cy="12" r="9" fill="currentColor" stroke="none"/><path d="M12 7.5V12l3 2" stroke="#fff"/>',
  tag: '<path d="M4 5.5A1.5 1.5 0 0 1 5.5 4h6l8.5 8.5-7.5 7.5L4 11.5z"/><circle cx="8.5" cy="8.5" r="1" fill="currentColor"/>',
  extract: '<path d="M4 8h16v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z"/><path d="M3 4h18v4H3z"/><path d="M12 17v-6m0 0l-2.5 2.5M12 11l2.5 2.5"/>',
  compress: '<path d="M4 8h16v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z"/><path d="M3 4h18v4H3z"/><path d="M12 11v6m0 0l-2.5-2.5M12 17l2.5-2.5"/>',
  addarch: '<path d="M4 8h16v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z"/><path d="M3 4h18v4H3z"/><path d="M12 11.5v5M9.5 14h5"/>',
  archive: '<path d="M4 8h16v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z"/><path d="M3 4h18v4H3z"/><path d="M10 12.5h4"/>',
  grid: '<rect x="4" y="4" width="6.5" height="6.5" rx="1.6"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.6"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.6"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.6"/>',
  list: '<path d="M8.5 7H20M8.5 12H20M8.5 17H20M4 7h.5M4 12h.5M4 17h.5"/>',
  cols: '<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M9 5v14M15 5v14"/>',
  gallery: '<rect x="3" y="4" width="18" height="10" rx="2.5"/><path d="M4 18h3m3.5 0h3m3.5 0h3"/>',
  check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
  x: '<path d="M7 7l10 10M17 7L7 17"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  info: '<circle cx="12" cy="12" r="8.5"/><path d="M12 11v5.5M12 7.6v.2"/>',
  valid: '<circle cx="12" cy="12" r="8.5"/><path d="M8.3 12.3l2.5 2.5 4.8-5.2"/>',
  warn: '<path d="M12 4l9 16H3z"/><path d="M12 10v4.5M12 17.3v.2"/>',
  folderplus: '<path d="M21 12V9.7a2.5 2.5 0 0 0-2.5-2.5h-7L9.5 5h-4A2.5 2.5 0 0 0 3 7.5v10A2.5 2.5 0 0 0 5.5 20H13M18.5 15v6M15.5 18h6"/>',
  ofolder: '<path d="M3 7.5A2.5 2.5 0 0 1 5.5 5h4l2 2.2h7A2.5 2.5 0 0 1 21 9.7v7.8A2.5 2.5 0 0 1 18.5 20h-13A2.5 2.5 0 0 1 3 17.5z"/>',
  cloud: '<path d="M7 18.5a4 4 0 0 1-.6-8 5.6 5.6 0 0 1 10.8 1.3A3.4 3.4 0 0 1 17 18.5z"/>',
  drive: '<rect x="3" y="13" width="18" height="6" rx="2"/><path d="M5 13l2.5-7h9L19 13M16.5 16h.2"/>',
  server: '<rect x="4" y="4" width="16" height="6" rx="2"/><rect x="4" y="14" width="16" height="6" rx="2"/><path d="M7.5 7h.2M7.5 17h.2M12 10v4"/>',
  iphone: '<rect x="7" y="3" width="10" height="18" rx="2.6"/><path d="M10.5 18.3h3"/>',
  down: '<circle cx="12" cy="12" r="8.5"/><path d="M12 8v8M8.8 12.8L12 16l3.2-3.2"/>',
  trash: '<path d="M5 7h14M9.5 7V4.5h5V7M7 7l1 13h8l1-13"/>',
  pencil: '<path d="M4 20l1-4L16.5 4.5a2 2 0 0 1 3 3L8 19z"/>',
  copy: '<rect x="8" y="8" width="12" height="12" rx="2.5"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/>',
  dup: '<rect x="8" y="8" width="12" height="12" rx="2.5"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2M14 11.5v5M11.5 14h5"/>',
  eye: '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"/><circle cx="12" cy="12" r="3"/>',
  open: '<rect x="4" y="4" width="16" height="16" rx="3.5"/><path d="M9.5 14.5l5-5M10.5 9.5h4v4"/>',
  star: '<path d="M12 4l2.5 5 5.5.8-4 3.9.9 5.5-4.9-2.6-4.9 2.6.9-5.5-4-3.9 5.5-.8z"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M18.4 5.6l-2.1 2.1M7.7 16.3l-2.1 2.1"/>',
  lock: '<rect x="5" y="10.5" width="14" height="10" rx="2.5"/><path d="M8 10.5V8a4 4 0 0 1 8 0v2.5"/>',
  link: '<path d="M9 7h8v8M17 7L7 17"/>',
  shortcuts: '<rect x="4" y="4" width="11" height="11" rx="3"/><rect x="9" y="9" width="11" height="11" rx="3"/>',
  sort: '<path d="M7 5v14m0 0l-3-3m3 3l3-3M17 19V5m0 0l-3 3m3-3l3 3"/>',
  minus: '<circle cx="12" cy="12" r="9" fill="currentColor" stroke="none"/><path d="M8 12h8" stroke="#fff" stroke-width="2.2"/>',
};
const ic = (n, s = 22, c = 'currentColor') => `<svg width="${s}" height="${s}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" style="color:${c};flex:none">${P[n]}</svg>`;
const COLORS = { folder: '#3b9cf5', zip: '#f09a37', img: '#34c0a2', doc: '#9a9aa2' };

/* sample content: Downloads › Trip-2026.7z › Photos */
const FILES = [
  { t: 'folder', n: 'Lisbon', s: '48 items' },
  { t: 'folder', n: 'Porto', s: '31 items' },
  { t: 'zip', n: 'raw-backup.zip', s: 'ZIP archive · 1.2 GB' },
  { t: 'img', n: 'IMG_2041.heic', s: 'HEIF image · 3.2 MB' },
  { t: 'img', n: 'IMG_2042.heic', s: 'HEIF image · 2.9 MB' },
  { t: 'img', n: 'IMG_2043.heic', s: 'HEIF image · 3.4 MB' },
  { t: 'img', n: 'IMG_2044.heic', s: 'HEIF image · 3.0 MB' },
  { t: 'doc', n: 'itinerary.pdf', s: 'PDF document · 220 KB' },
  { t: 'doc', n: 'tickets.pdf', s: 'PDF document · 1.1 MB' },
  { t: 'doc', n: 'notes.txt', s: 'Plain text · 4 KB' },
  { t: 'img', n: 'IMG_2045.heic', s: 'HEIF image · 2.7 MB' },
];
const DOWN = [
  { t: 'folder', n: 'Projects', s: '14 items' },
  { t: 'zip', n: 'Trip-2026.7z', s: '7z archive · 2.8 GB' },
  { t: 'zip', n: 'old-site.zip', s: 'ZIP archive · 86 MB' },
  { t: 'zip', n: 'scans.7z.001', s: 'Split archive · 100 MB' },
  { t: 'zip', n: 'scans.7z.002', s: 'Split archive · 100 MB' },
  { t: 'zip', n: 'drivers.rar', s: 'RAR archive · 212 MB' },
  { t: 'doc', n: 'report.pdf', s: 'PDF document · 820 KB' },
  { t: 'img', n: 'receipt.jpg', s: 'JPEG image · 640 KB' },
  { t: 'doc', n: 'readme.txt', s: 'Plain text · 1 KB' },
  { t: 'zip', n: 'fonts.tar.gz', s: 'Gzip tar archive · 12 MB' },
  { t: 'doc', n: 'invoice.pdf', s: 'PDF document · 96 KB' },
];
const PATH = ['Downloads', 'Trip-2026.7z', 'Photos'];

const ck = (on) => `<span class="ck ${on ? 'on' : ''}">${on ? ic('check', 13, '#fff') : ''}</span>`;
const row = (f, o = {}) => `<div class="r ${o.sel ? 'sel' : ''}" style="${f.in ? `padding-left:${10 + f.in * 28}px;` : ''}${f.dim ? 'opacity:.45;' : ''}">${o.check != null ? ck(o.check) : ''}${f.disc ? ic(f.disc == 'open' ? 'chevd' : 'chev', 12, 'var(--l2)') : ''}${ic(f.t, f.small ? 24 : 30, f.c || COLORS[f.t] || 'var(--ac)')}<div class="rt"><b>${f.n}</b>${f.s ? `<i>${f.s}</i>` : ''}</div>${f.dot ? `<i class="dot" style="background:${f.dot}"></i>` : ''}${(f.nav || f.t == 'folder' || f.t == 'zip') && !f.disc && !f.nonav ? ic('chev', 14, 'var(--l3)') : ''}</div>`;
const list = (files, n, o = {}) => `<div class="list ${o.sm ? 'sm' : ''}">${files.slice(0, n).map((f, i) => row(f, { sel: o.sel === i, check: o.checks ? o.checks.includes(i) : undefined })).join('')}</div>`;
const crumb = (parts) => `<div class="crumb">${parts.map((p, i) => (/\.(7z|zip)$/.test(p) ? ic('zip', 13, COLORS.zip) : '') + (i == parts.length - 1 ? `<b>${p}</b>` : `${p} ›`)).join(' ')}</div>`;
const lt = (t, style = '') => `<div class="lt" style="${style}">${t}</div>`;
const sec = (t) => `<div class="sec">${t}</div>`;

/* bar items: one glass circle per item, or one shared glass capsule per group */
const gb = (i, cls = '') => `<span class="gb g ${cls}">${ic(i, 21)}</span>`;
const grp = (icons, v) => `<span class="gg g ${v ? 'v' : ''}">${icons.map(i => `<span class="gb">${ic(i, 21)}</span>`).join('')}</span>`;
const tab = (i, l, on) => `<span class="ti ${on ? 'on' : ''}">${ic(i, 21)}<small>${l}</small></span>`;
const tabs = (v, active = 'browse') => `<span class="tbc g ${v ? 'v' : ''}">${tab('clock', 'Recents', active == 'recents')}${tab('folder', 'Browse', active == 'browse')}</span>`;
const sb = `<div class="sb"><b>9:41</b><span class="pill"></span><span class="bat"></span></div>`;
const sbLive = `<div class="sb"><b>9:41</b><span class="pill live"><span class="ring"></span><span>62%</span></span><span class="bat"></span></div>`;
const nav = (l, r, t = '') => `<div class="nav"><span>${l || ''}</span><b>${t}</b><span>${r || ''}</span></div>`;
const fade = `<div class="fade"></div>`;
/* bottom bars: the tab bar on browse screens, a toolbar on item and selection screens */
const bar = (...items) => `<div class="bb">${items.join('')}</div>`;
const tabBarH = (active) => `${fade}<div class="bb c">${tabs(0, active)}<span class="gb g srch">${ic('search', 23)}</span></div>`;
const itemBarH = bar(gb('share'), grp(['tag', 'info']), gb('extract', 'prom'));
const tabBarV = (active) => `${tabs(1, active)}${gb('search')}`;
const itemBarV = `${gb('share')}${grp(['tag', 'info'], 1)}${gb('extract', 'prom')}`;
const tabMin = `<span class="tbc g v"><span class="ti on" style="height:44px;width:44px">${ic('folder', 21)}</span></span>`;
/* vertical bar = the bars rotated: top-bar items at the top, bottom-bar items at the bottom */
const rail = (top, bottom, o = {}) => `<div class="rail">${o.outer ? `<div class="isl ${o.live ? 'live' : ''}">${o.live ? '<span class="ring"></span><small>62%</small>' : ''}</div>` : ''}${o.noTime ? '<div style="height:15px"></div>' : `<div class="time">9:41</div>`}${top}<div class="sp"></div>${bottom}</div>`;

/* content pieces */
const info = `<div class="card"><h4>Information</h4><div class="kv"><span>Created</span><span>12 Aug 2026, 18:42</span></div><div class="kv"><span>Modified</span><span>12 Aug 2026, 18:42</span></div><div class="kv"><span>Last opened</span><span>Today, 9:38</span></div></div>`;
const chip = (c, t) => `<span class="chip"><i class="dot" style="background:${c}"></i>${t}</span>`;
const tags = `<div class="card"><h4>Tags</h4>${chip('#007aff', 'Travel')}${chip('#34c759', 'Portugal')}</div>`;
const hero = (h, style = '') => `<div class="hero" style="height:${h}px;${style}"></div>`;
const ttl = `<div class="ttl"><b>IMG_2041.heic</b><i>HEIF image · 3.2 MB · in Trip-2026.7z</i></div>`;
const empty = (i, t, m, btn = '') => `<div class="empty">${ic(i, 56, 'var(--l3)')}<b>${t}</b><p>${m}</p>${btn}</div>`;
const cbtn = (t, prom) => `<span class="cbtn ${prom ? 'prom' : ''}">${t}</span>`;
const cell = (f) => `<div class="cell"><div class="th">${f.t == 'img' ? '<div class="im"></div>' : ic(f.t, 70, COLORS[f.t])}</div><b>${f.n}</b><i>${f.s.split(' · ').pop()}</i></div>`;

/* overlays */
const dim = `<div class="dim"></div>`;
const tb = (t, prom) => `<span class="tbtn ${prom ? 'prom' : 'g'}">${t}</span>`;
const shead = (l, t, r) => `<div class="shead"><span>${l || ''}</span><b>${t}</b><span>${r || ''}</span></div>`;
/* iPhone sheet: inset (partial height) or large (attached to the bottom edge) */
const sheetS = (o) => `${dim}<div class="sheet ${o.inset ? '' : 'lg'}" style="${o.inset ? `left:8px;right:8px;bottom:8px;height:${o.h}px` : `left:0;right:0;bottom:0;top:${o.top || 62}px`}">${o.head || ''}${o.body}</div>`;
const fr = (k, v, kind, cls = '') => `<div class="fr ${cls}"><span>${k}</span>${kind == 'sw' ? '<i class="sw on"></i>' : kind == 'off' ? '<i class="sw"></i>' : `<span class="v">${v || ''}${kind == 'pop' ? ic('updown', 13) : kind == 'nav' ? ic('chev', 13) : kind == 'ck' ? ic('check', 17, 'var(--ac)') : kind == 'link' ? ic('link', 14) : ''}</span>`}</div>`;
const form = (...rows) => `<div class="form">${rows.join('')}</div>`;
const hint = (t, cls = '') => `<div class="hint ${cls}">${t}</div>`;
const fsec = (t) => `<div class="fsec">${t}</div>`;
const tile = (i, c) => `<span class="tile" style="background:${c}">${ic(i, 18)}</span>`;
const menu = (items, style) => `<div class="menu" style="${style}">${items.map(m => m == '-' ? '<div class="ms"></div>' : `<div class="mi ${m[2] || ''}">${m[0] ? ic(m[0], 19) : '<span style="width:19px;flex:none"></span>'}<span style="flex:1">${m[1]}</span>${(m[2] || '').includes('on') ? ic('check', 16) : ''}</div>`).join('')}</div>`;
const alert = (t, m, btns, o = {}) => `${dim}<div class="alert"><h5>${t}</h5>${m ? `<p>${m}</p>` : ''}${o.extra || ''}<div class="ab ${o.stack ? 'st' : ''}">${btns.map(b => `<span class="abtn ${b[1] || ''}">${b[0]}</span>`).join('')}</div></div>`;
const toast = (t, i = 'valid', style = '') => `<div class="toast g" style="${style}">${ic(i, 18)}${t}</div>`;
const prog = (t, s, bottom = 100) => `<div class="prog g" style="bottom:${bottom}px"><div class="pt"><div><b>${t}</b><i>${s}</i></div><span class="abtn">Cancel</span></div><div class="barp"><i></i></div></div>`;
const field = (v, cls = '') => `<div class="field ${cls}">${v}</div>`;

/* devices: iPhone 402 x 874; Duo outer 466 x 678 and inner 890 x 626 (assumed @3x) */
const dev = (w, h, inner, o = {}) => `<div class="dev"><div class="scr ${o.col ? 'col' : ''} ${o.dk ? 'dk' : ''}" style="width:${w}px;height:${h}px;${o.bg ? 'background:' + o.bg : ''}">${inner}</div>${o.fold ? `<i class="fold ${o.fold}"></i>` : ''}${o.tick ? '<i class="tick t"></i><i class="tick b"></i>' : ''}</div>`;
const phone = (inner, o = {}) => dev(402, 874, (o.live ? sbLive : sb) + inner, { col: 1, dk: o.dk });
const duoC = (content, top, bottom, o = {}) => dev(466, 678, `<div class="pane" style="flex:1">${content}</div>` + rail(top, bottom, { outer: 1, live: o.live }), o);
const duoO = (inner, o = {}) => dev(890, 626, inner, { tick: !o.fold, ...o });
/* Duo outer display: a sheet's buttons move to the side strip as symbols (Close, then the prominent confirm) */
const duoCsheet = (bg, o) => duoC(`${bg}${dim}<div class="sheet" style="left:8px;top:8px;bottom:8px;right:0">${shead('', o.title, '')}${o.body}</div>`, (o.back ? gb('back') : '') + gb('x') + (o.ok ? gb('check', 'prom') : ''), '', o);

/* common screens reused as backgrounds */
const photosS = (o = {}) => nav(gb('back'), grp([o.mode || 'list', 'more'])) + lt('Photos') + crumb(PATH) + list(FILES, 11, o);
const photosC = (o = {}) => lt('Photos', 'padding-top:20px') + crumb(PATH) + list(FILES, 10, o);
const downS = (o = {}) => nav(gb('back'), grp(['list', 'more'])) + lt('Downloads') + crumb(['On My iPhone', 'Downloads']) + list(DOWN, 11, o);
const downC = (o = {}) => lt('Downloads', 'padding-top:20px') + crumb(['On My iPhone', 'Downloads']) + list(DOWN, 10, o);
const browseRailC = (active) => [gb('back') + grp(['list', 'more'], 1), tabBarV(active)];
const leadPane = (o) => `<div class="pane lead" style="width:${o.w}px"><div class="phead">${gb('back')}<b>${o.title || 'Photos'}</b>${gb(o.mode || 'list')}</div>${crumb(o.path || PATH)}${list(o.files || FILES, 8, o)}</div>`;
const trailPane = `<div class="pane" style="flex:1;padding-top:14px">${hero(290)}${ttl}<div style="display:flex"><div style="flex:1.5">${info}</div><div style="flex:1;margin-left:-16px">${tags}</div></div></div>`;
const openRail = rail(gb('more'), itemBarV + '<div class="gap"></div>' + tabMin);

/* page assembly */
const REAL = '<span class="badge">In the Mac app</span>', ADP = '<span class="badge">Adapted for iOS</span>', NEW = '<span class="badge new">New for iPhone</span>';
const fig = (w, z, device, cap) => `<figure data-w="${w + 20}" data-z="${z}"><div class="zoom">${device}</div><figcaption>${cap}</figcaption></figure>`;
const figS = (d, cap) => fig(402, .8, d, cap), figC = (d, cap) => fig(466, .7, d, cap), figO = (d, cap) => fig(890, .77, d, cap);
function page(intro, sections) {
  document.getElementById('app').innerHTML = intro + sections.map(s => `<h2>${s[0]}</h2><p class="note">${s[1]}</p><div class="row">${s[2].join('')}</div>`).join('');
  const fit = () => document.querySelectorAll('figure[data-w]').forEach(f => {
    const z = Math.min(+f.dataset.z, f.parentElement.clientWidth / +f.dataset.w);
    f.querySelector('.zoom').style.zoom = z;
    f.style.width = Math.floor(+f.dataset.w * z) + 'px';
  });
  fit();
  let lastW = innerWidth;
  addEventListener('resize', () => { if (innerWidth !== lastW) { lastW = innerWidth; fit(); } });
}
