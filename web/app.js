'use strict';
/* ============================================================ bridge */
let BROWSER = false;
async function call(name, ...args) {
  if (window.pywebview && window.pywebview.api && window.pywebview.api[name]) return window.pywebview.api[name](...args);
  const r = await fetch('/api/' + name, { method: 'POST', body: JSON.stringify(args) });
  return r.json();
}
function waitBridge() {
  return new Promise(res => {
    if (window.pywebview && window.pywebview.api && Object.keys(window.pywebview.api).length) return res(true);
    let done = false;
    window.addEventListener('pywebviewready', () => { if (!done) { done = true; res(true); } });
    setTimeout(() => { if (!done) { done = true; res(!!(window.pywebview && window.pywebview.api)); } }, 1500);
  });
}

/* ============================================================ helpers */
const $ = (s, r = document) => r.querySelector(s);
const esc = s => String(s ?? '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const nf1 = new Intl.NumberFormat('en-US', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
const nf0 = new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 });
const pct = v => (v < 0.05 ? '0%' : nf1.format(v) + '%');
const mb = b => nf1.format(b / 1048576) + ' MB';
const gb = (b, d = 1) => (b / 1073741824).toFixed(d) + ' GB';
const mbps = bytesPerSec => { const v = bytesPerSec / 1048576; return (v < 0.05 ? '0' : nf1.format(v)) + ' MB/s'; };
const kbs = b => { const k = b / 1024; return k < 1024 ? nf0.format(k) + ' KB/s' : k < 1048576 ? nf1.format(k / 1024) + ' MB/s' : nf1.format(k / 1048576) + ' GB/s'; };
function bits(v) { // bits per second
  if (v < 1000) return nf0.format(v) + ' bps';
  if (v < 1e6) return nf1.format(v / 1e3) + ' Kbps';
  if (v < 1e9) return nf1.format(v / 1e6) + ' Mbps';
  return nf1.format(v / 1e9) + ' Gbps';
}
function dur(sec, withDays) {
  sec = Math.floor(sec);
  const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60), s = sec % 60;
  const p = n => String(n).padStart(2, '0');
  return withDays ? `${d}:${p(h)}:${p(m)}:${p(s)}` : `${Math.floor(sec / 3600)}:${p(m)}:${p(s)}`;
}
function sizeStr(b) { if (!b) return '—'; if (b >= 1048576) return (b / 1048576) + ' MB'; return (b / 1024) + ' KB'; }
const cssVar = n => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
const HEAT_CPU = [0.1, 5, 15, 35, 65], HEAT_MEM = [0.5, 2, 5, 12, 25];
function heat(v, br) { let l = 0; for (const b of br) if (v >= b) l++; return Math.min(5, l); }
const heatTd = (txt, lvl, cls = '') => `<div class="td num heat ${cls}" style="background:var(--heat${lvl})"><span class="txt">${txt}</span></div>`;

/* ============================================================ state */
const S = {
  page: 'processes', settings: {}, stat: {}, snap: null, ready: false,
  hist: { cpu: [], mem: [], disk: [], diskR: [], diskW: [], gpu: [], gpuR: [], gpuT: [], gpuF: [], gpuM: [], percpu: [], net: {} }, tick: 0,
  sel: {}, sort: {}, expanded: new Set(), icons: {}, iconPending: new Set(),
  search: '', perfSel: 'cpu', cpuView: 'overall', services: null, startup: null, users: [],
  t0: new Date(), maximized: false,
};
const HIST = 60;
const PAGES = ['processes', 'performance', 'history', 'startup', 'users', 'details', 'services'];
const PAGE_ICON = { processes: 'processes', performance: 'performance', history: 'history', startup: 'startup', users: 'users', details: 'details', services: 'services', settings: 'settings' };
const sel = () => (S.sel[S.page] ||= new Set());

/* ============================================================ theme / lang */
const mq = matchMedia('(prefers-color-scheme: dark)');
function applyTheme() {
  const th = S.settings.theme || 'system';
  const dark = th === 'dark' || (th === 'system' && mq.matches);
  document.documentElement.classList.toggle('dark', dark);
  COLORS = null;
}
mq.addEventListener('change', () => { applyTheme(); render(); });
function applyLang() {
  const l = S.settings.lang || 'auto';
  LANG = l === 'auto' ? ((navigator.language || 'en').toLowerCase().startsWith('zh') ? 'zh' : 'en') : l;
  document.documentElement.lang = LANG === 'zh' ? 'zh-CN' : 'en';
  document.querySelectorAll('[data-t]').forEach(el => el.textContent = t(el.dataset.t));
  $('#search').placeholder = t('searchPh');
  document.title = t('appTitle');
}
function saveSettings() { call('save_settings', S.settings); }

/* ============================================================ menus & dialogs */
let openMenuEl = null;
function closeMenu() { if (openMenuEl) { openMenuEl.remove(); openMenuEl = null; } }
function showMenu(x, y, items, anchorRight = false) {
  closeMenu();
  const m = document.createElement('div');
  m.className = 'menu';
  m.innerHTML = items.map((it, i) => {
    if (it.sep) return '<div class="msep"></div>';
    if (it.head) return `<div class="mhead">${esc(it.head)}</div>`;
    return `<button class="mi ${it.disabled ? 'dis' : ''} ${it.checked ? 'checked' : ''}" data-i="${i}">${it.icon !== undefined ? `<span class="mi-ic">${it.icon ? icon(it.icon) : ''}</span>` : ''}<span>${esc(it.label)}</span>${it.right ? `<span class="mi-r">${esc(it.right)}</span>` : ''}</button>`;
  }).join('');
  m.addEventListener('click', e => {
    const b = e.target.closest('.mi'); if (!b) return;
    const it = items[+b.dataset.i]; if (it.disabled) return;
    closeMenu(); it.action && it.action();
  });
  m.addEventListener('contextmenu', e => e.preventDefault());
  document.body.appendChild(m);
  const r = m.getBoundingClientRect();
  if (anchorRight) x -= r.width;
  x = Math.max(4, Math.min(x, innerWidth - r.width - 4));
  if (y + r.height > innerHeight - 4) y = Math.max(4, y - r.height);
  m.style.left = x + 'px'; m.style.top = y + 'px';
  openMenuEl = m;
}
document.addEventListener('mousedown', e => { if (openMenuEl && !openMenuEl.contains(e.target)) closeMenu(); }, true);
window.addEventListener('blur', closeMenu);

function showDialog({ title, body = '', buttons, init }) {
  return new Promise(res => {
    const sm = document.createElement('div');
    sm.className = 'smoke';
    sm.innerHTML = `<div class="dialog" role="dialog"><div class="dlg-body"><div class="dlg-title">${esc(title)}</div>${body}</div>
      <div class="dlg-foot">${buttons.map((b, i) => `<button class="btn ${b.accent ? 'accent' : ''}" data-b="${i}">${esc(b.label)}</button>`).join('')}</div></div>`;
    const finish = v => { sm.remove(); document.removeEventListener('keydown', key, true); res(v); };
    const key = e => {
      if (e.key === 'Escape') { e.stopPropagation(); finish(null); }
      if (e.key === 'Enter') { e.preventDefault(); e.stopPropagation(); const a = buttons.find(b => b.accent); finish(a ? a.value(sm) : null); }
    };
    sm.addEventListener('click', e => { const b = e.target.closest('[data-b]'); if (b) { const bt = buttons[+b.dataset.b]; finish(bt.value ? bt.value(sm) : null); } });
    document.addEventListener('keydown', key, true);
    document.body.appendChild(sm);
    hydrateIcons(sm);
    init && init(sm);
  });
}
async function reportErrors(r) {
  if (r && r.errors && r.errors.length) {
    const msg = r.errors.map(e => /denied|Operation not permitted|requires/i.test(e) ? t('accessDenied') + ' (' + e + ')' : e).join('<br>');
    await showDialog({ title: t('errTitle'), body: `<div class="dlg-text">${msg}</div>`, buttons: [{ label: t('ok'), accent: true, value: () => 1 }] });
  }
}
async function runNewTask() {
  const v = await showDialog({
    title: t('newTaskTitle'),
    body: `<div class="dlg-text">${esc(t('newTaskBody'))}</div><div class="field-lbl">${esc(t('open'))}</div><input class="textbox" id="dlgInput" spellcheck="false">
      <div style="margin-top:12px" class="check disabled"><span class="box">${icon('check')}</span><span>${esc(t('admin'))}</span></div>`,
    buttons: [{ label: t('ok'), accent: true, value: sm => sm.querySelector('#dlgInput').value }, { label: t('cancel') }],
    init: sm => setTimeout(() => sm.querySelector('#dlgInput').focus(), 30),
  });
  if (v) reportErrors(await call('run_task', v));
}

/* ============================================================ table component */
class Table {
  constructor(host, o) {
    this.o = o;
    host.innerHTML = '<div class="tbl"><div class="thead"></div><div class="tbody"></div></div>';
    this.head = host.querySelector('.thead');
    this.body = host.querySelector('.tbody');
    this.els = new Map();
    this.order = [];
    this.body.addEventListener('mousedown', e => {
      const tr = e.target.closest('.tr'); if (!tr || tr.classList.contains('grp')) return;
      if (e.target.closest('[data-tw]')) { o.onToggle && o.onToggle(tr.dataset.id); return; }
      if (e.button === 2 && sel().has(tr.dataset.id)) return;
      const s = sel();
      if (o.multi && (e.metaKey || e.ctrlKey)) { s.has(tr.dataset.id) ? s.delete(tr.dataset.id) : s.add(tr.dataset.id); }
      else { s.clear(); s.add(tr.dataset.id); }
      this.paintSel(); renderCommands();
    });
    this.body.addEventListener('dblclick', e => {
      const tr = e.target.closest('.tr'); if (!tr || e.target.closest('[data-tw]')) return;
      o.onOpen && o.onOpen(tr.dataset.id);
    });
    this.body.addEventListener('contextmenu', e => {
      e.preventDefault();
      const tr = e.target.closest('.tr'); if (!tr || tr.classList.contains('grp')) return;
      o.onMenu && o.onMenu(tr.dataset.id, e.clientX, e.clientY);
    });
    this.head.addEventListener('click', e => {
      const th = e.target.closest('.th'); if (!th || !th.dataset.k) return;
      const cur = S.sort[S.page] || o.defaultSort;
      const k = th.dataset.k;
      S.sort[S.page] = { key: k, dir: cur.key === k ? -cur.dir : (o.cols.find(c => c.k === k).num ? -1 : 1) };
      render();
    });
  }
  renderHead(headVals = {}) {
    const cols = this.o.cols, sort = S.sort[S.page] || this.o.defaultSort;
    const tpl = cols.map(c => c.w).join(' ');
    this.head.style.gridTemplateColumns = tpl;
    this.tpl = tpl;
    const two = cols.some(c => headVals[c.k] !== undefined);
    this.head.style.height = two ? '56px' : '40px';
    this.head.classList.toggle('single', !two);
    const html = cols.map((c, i) => {
      const so = sort && sort.key === c.k ? `<span class="sort">${icon(sort.dir > 0 ? 'sortUp' : 'sortDown')}</span>` : '';
      const tv = headVals[c.k] !== undefined ? `<span class="tv">${headVals[c.k]}</span>` : '';
      return `<div class="th ${c.num ? 'num' : ''} ${i === 0 ? 'first' : ''}" data-k="${c.k}" title="${esc(c.title || c.label)}">${so}${tv}<span class="tl">${esc(c.label)}</span></div>`;
    }).join('');
    if (html !== this._hh) { this.head.innerHTML = html; this._hh = html; }
  }
  renderRows(rows) {
    const seen = new Set();
    const order = [];
    for (const r of rows) {
      let el = this.els.get(r.id);
      if (!el) { el = document.createElement('div'); el.dataset.id = r.id; this.els.set(r.id, el); }
      const cls = 'tr ' + (r.cls || '');
      if (el._c !== cls) { el.className = cls; el._c = cls; }
      if (el._t !== this.tpl) { el.style.gridTemplateColumns = this.tpl; el._t = this.tpl; }
      if (el._h !== r.html) { el.innerHTML = r.html; el._h = r.html; }
      seen.add(r.id); order.push(el);
    }
    for (const [id, el] of this.els) if (!seen.has(id)) { el.remove(); this.els.delete(id); }
    const same = order.length === this.body.children.length && order.every((el, i) => this.body.children[i] === el);
    if (!same) { const f = document.createDocumentFragment(); order.forEach(el => f.appendChild(el)); this.body.appendChild(f); }
    if (!rows.length) {
      if (!this._empty) { this._empty = document.createElement('div'); this._empty.className = 'empty'; }
      this._empty.textContent = t('noResults'); this.body.appendChild(this._empty);
    } else if (this._empty) { this._empty.remove(); }
    this.paintSel();
  }
  paintSel() { const s = sel(); for (const [id, el] of this.els) el.classList.toggle('sel', s.has(id)); }
}

/* ============================================================ icons for processes */
const SELF_ICON = () => APP_ICON;
function procIcon(bundle, me) {
  if (me) return SELF_ICON();
  if (bundle) {
    const d = S.icons[bundle];
    if (d) return `<img src="${d}" alt="">`;
    if (d === undefined && !S.iconPending.has(bundle)) S.iconPending.add(bundle);
  }
  return icon('exe');
}
let iconTimer = null;
function flushIcons() {
  if (iconTimer || !S.iconPending.size) return;
  iconTimer = setTimeout(async () => {
    const batch = [...S.iconPending].slice(0, 40);
    try {
      const res = await call('icons', batch);
      for (const p of batch) { S.icons[p] = res[p] || null; S.iconPending.delete(p); }
    } catch (e) { batch.forEach(p => { S.icons[p] = null; S.iconPending.delete(p); }); }
    iconTimer = null; render(); flushIcons();
  }, 30);
}

/* ============================================================ derived data */
function matchQ(...vals) {
  const q = S.search.trim().toLowerCase(); if (!q) return true;
  return vals.some(v => String(v ?? '').toLowerCase().includes(q));
}
function procStatus(p) {
  if (p.status === 'stopped') return t('suspended');
  return '';
}
function model() {
  const snap = S.snap; if (!snap) return null;
  const byPid = new Map(snap.procs.map(p => [p.pid, p]));
  const apps = snap.apps.map(a => {
    const kids = snap.procs.filter(p => p.app === a.pid);
    const main = byPid.get(a.pid);
    const me = a.pid === snap.self;
    return {
      id: 'a:' + a.pid, pid: a.pid, name: me ? t('appTitle') : a.name, bundle: a.bundle, kids, me,
      cpu: kids.reduce((s, p) => s + p.cpu, 0), mem: kids.reduce((s, p) => s + p.mem, 0),
      cputime: kids.reduce((s, p) => s + p.cputime, 0),
      eff: main ? main.nice >= 10 : false, status: main ? procStatus(main) : '', exe: main ? main.exe : a.bundle,
    };
  }).filter(a => a.kids.length);
  for (const p of snap.procs) if (p.pid === snap.self) { p.name = t('appTitle'); p.me = true; }
  const bg = snap.procs.filter(p => !p.app && !p.system);
  const sys = snap.procs.filter(p => !p.app && p.system);
  return { byPid, apps, bg, sys };
}
function sorter(key, dir) {
  return (a, b) => {
    let x = a[key], y = b[key];
    if (typeof x === 'string' || typeof y === 'string') return dir * String(x ?? '').localeCompare(String(y ?? ''), undefined, { sensitivity: 'base', numeric: true });
    return dir * ((x ?? 0) - (y ?? 0)) || a.name.localeCompare(b.name);
  };
}
function kvRow(k, v, id) { return `<div class="k">${k}</div><div class="v"${id ? ` id="${id}"` : ''}>${esc(v)}</div>`; }
function tb(b) { if (b >= 1099511627776) return (b / 1099511627776).toFixed(2) + ' TB'; if (b >= 1073741824) return (b / 1073741824).toFixed(1) + ' GB'; return (b / 1048576).toFixed(0) + ' MB'; }
function clusterName(n) { const zh = { Super: '超级核心', Performance: '性能核心', Efficiency: '能效核心' }; return LANG === 'zh' ? (zh[n] || n) : (n + ' cores'); }
function memUsed(m) { return m.app != null ? m.app + m.wiredP + m.compressed : m.used; }
function netTotals() {
  const nets = S.snap ? S.snap.sys.nets : [];
  let bps = 0, cap = 0;
  for (const n of nets) { bps += n.sent + n.recv; cap += (n.speed || 0) * 1e6; }
  return cap ? bps / cap * 100 : 0;
}

/* ============================================================ pages */
const PAGE = {};

/* ---------- Processes */
PAGE.processes = {
  cols: () => [
    { k: 'name', label: t('name'), w: 'minmax(220px,1fr)' },
    { k: 'status', label: t('status'), w: '128px' },
    { k: 'cpu', label: t('cpu'), w: '84px', num: 1 },
    { k: 'mem', label: t('memory'), w: '108px', num: 1 },
    { k: 'disk', label: t('disk'), w: '84px', num: 1 },
    { k: 'net', label: t('network'), w: '84px', num: 1 },
  ],
  defaultSort: { key: 'name', dir: 1 },
  commands() {
    const s = selectedPids();
    return [
      { label: t('runTask'), icon: 'runTask', action: runNewTask },
      { sep: 1 },
      { label: t('endTask'), icon: 'endTask', disabled: !s.length, action: endSelected },
      { label: t('efficiency'), icon: 'leaf', disabled: !s.length, action: efficiencySelected },
      { label: t('view'), icon: 'view', chev: 1, action: (b) => viewMenu(b) },
    ];
  },
  render(tbl) {
    const M = model(); if (!M) return;
    const sys = S.snap.sys;
    const sort = S.sort.processes || this.defaultSort;
    const so = sorter(sort.key, sort.dir);
    tbl.renderHead({ cpu: Math.round(sys.cpu) + '%', mem: Math.round(sys.mem.percent) + '%', disk: Math.round(sys.disk.active) + '%', net: Math.round(netTotals()) + '%' });
    const rows = [];
    const totalMem = sys.mem.total;
    const procRow = (p, level) => ({
      id: 'p:' + p.pid,
      html: nameCell(level, false, false, procIcon(p.bundle, p.me), p.name) +
        `<div class="td status-cell">${esc(procStatus(p))}${p.nice >= 10 ? `<span title="${esc(t('efficiencyOn'))}">${icon('leaf', 'leaf')}</span>` : ''}</div>` +
        heatTd(pct(p.cpu), heat(p.cpu, HEAT_CPU)) + heatTd(mb(p.mem), heat(p.mem / totalMem * 100, HEAT_MEM)) +
        heatTd('0 MB/s', 0) + heatTd('0 Mbps', 0),
    });
    const groupHdr = (id, label, n) => rows.push({ id, cls: 'grp', html: `<div class="td" style="padding-left:16px">${esc(label)} (${n})</div><div></div><div class="td heat" style="background:var(--heat0)"></div><div class="td heat" style="background:var(--heat0)"></div><div class="td heat" style="background:var(--heat0)"></div><div class="td heat" style="background:var(--heat0)"></div>` });
    const decorate = p => Object.assign({}, p, { status: procStatus(p), disk: 0, net: 0 });

    const apps = M.apps.filter(a => matchQ(a.name, a.pid, ...a.kids.map(k => k.name), ...a.kids.map(k => k.pid))).map(a => Object.assign(a, { disk: 0, net: 0 })).sort(so);
    const bg = M.bg.filter(p => matchQ(p.name, p.pid)).map(decorate).sort(so);
    const sy = M.sys.filter(p => matchQ(p.name, p.pid)).map(decorate).sort(so);
    const appRow = a => {
      const exp = S.expanded.has(a.id) || (S.search && a.kids.length > 1 && !matchQ(a.name));
      const multi = a.kids.length > 1;
      rows.push({
        id: a.id,
        html: nameCell(0, multi, exp, procIcon(a.bundle, a.me), a.name + (multi ? ` (${a.kids.length})` : '')) +
          `<div class="td status-cell">${esc(a.status)}${a.eff ? `<span title="${esc(t('efficiencyOn'))}">${icon('leaf', 'leaf')}</span>` : ''}</div>` +
          heatTd(pct(a.cpu), heat(a.cpu, HEAT_CPU)) + heatTd(mb(a.mem), heat(a.mem / totalMem * 100, HEAT_MEM)) + heatTd('0 MB/s', 0) + heatTd('0 Mbps', 0),
      });
      if (multi && exp) a.kids.slice().sort(so).forEach(k => rows.push(procRow(k, 1)));
    };
    const appRows = () => apps.forEach(appRow);
    if (S.settings.groupByType !== false) {
      if (apps.length) { groupHdr('g:apps', t('groupApps'), apps.length); appRows(); }
      if (bg.length) { groupHdr('g:bg', t('groupBg'), bg.length); bg.forEach(p => rows.push(procRow(p, 0))); }
      if (sy.length) { groupHdr('g:sys', t('groupSys'), sy.length); sy.forEach(p => rows.push(procRow(p, 0))); }
    } else {
      const all = [...apps.map(a => Object.assign(a, { _app: 1 })), ...bg, ...sy].sort(so);
      for (const x of all) x._app ? appRow(x) : rows.push(procRow(x, 0));
    }
    tbl.renderRows(rows);
  },
  toggle(id) { if (id.startsWith('a:')) { S.expanded.has(id) ? S.expanded.delete(id) : S.expanded.add(id); render(); } },
  open(id) { this.toggle(id); },
  menu(id, x, y) {
    const M = model(); const isApp = id.startsWith('a:'); const pid = +id.slice(2);
    const a = isApp ? M.apps.find(a => a.pid === pid) : null;
    const p = M.byPid.get(pid);
    const name = a ? a.name : p ? p.name : '';
    const path = a ? a.bundle : p ? (p.bundle || p.exe) : '';
    const items = [];
    if (a && a.kids.length > 1) items.push({ label: S.expanded.has(id) ? t('collapse') : t('expand'), icon: '', action: () => this.toggle(id) });
    if (a) items.push({ label: t('switchTo'), icon: 'switchTo', action: () => call('switch_to', pid) });
    items.push({ label: t('endTask'), icon: 'endTask', action: endSelected });
    if (!a) items.push({ label: t('endTree'), icon: '', action: () => endPids([pid], true) });
    items.push({ sep: 1 });
    items.push({ label: t('efficiency'), icon: 'leaf', action: efficiencySelected });
    items.push({ sep: 1 });
    items.push({ label: t('goDetails'), icon: 'details', action: () => { S.sel.details = new Set(['p:' + pid]); go('details', true); } });
    items.push({ label: t('openLocation'), icon: 'folder', disabled: !path, action: () => call('open_location', path) });
    items.push({ label: t('searchOnline'), icon: 'globe', action: () => call('search_online', name) });
    showMenu(x, y, items);
  },
};
function nameCell(level, expandable, expanded, iconHtml, text) {
  const tw = expandable ? `<span class="tw" data-tw>${icon(expanded ? 'chevronDown' : 'chevronRight')}</span>` : '<span style="width:24px;flex:none"></span>';
  return `<div class="td first" style="padding-left:${12 + level * 28}px">${tw}<span class="pic" style="margin-left:4px">${iconHtml}</span><span class="txt">${esc(text)}</span></div>`;
}
function viewMenu(btn) {
  const r = btn.getBoundingClientRect();
  const M = model();
  showMenu(r.left, r.bottom + 4, [
    { label: t('groupByType'), icon: S.settings.groupByType !== false ? 'check' : '', action: () => { S.settings.groupByType = S.settings.groupByType === false; saveSettings(); render(); } },
    { sep: 1 },
    { label: t('expand'), icon: '', action: () => { M.apps.forEach(a => S.expanded.add(a.id)); render(); } },
    { label: t('collapse'), icon: '', action: () => { S.expanded.clear(); render(); } },
  ]);
}
function selectedPids() {
  const M = model(); if (!M) return [];
  const out = [];
  for (const id of sel()) {
    if (id.startsWith('a:')) { const a = M.apps.find(a => a.id === id); if (a) out.push(...a.kids.map(k => k.pid)); }
    else if (id.startsWith('p:')) out.push(+id.slice(2));
  }
  return [...new Set(out)];
}
async function endPids(pids, tree = false) {
  const M = model();
  const sysP = pids.map(p => M.byPid.get(p)).find(p => p && p.system);
  if (sysP) {
    const ok = await showDialog({ title: t('endSysTitle', { n: sysP.name }), body: `<div class="dlg-text">${esc(t('endSysBody'))}</div>`, buttons: [{ label: t('endProc'), accent: true, value: () => 1 }, { label: t('cancel') }] });
    if (!ok) return;
  }
  const r = await call('end_task', pids, tree);
  sel().clear(); renderCommands();
  await reportErrors(r);
  setTimeout(poll, 300);
}
function endSelected() { const p = selectedPids(); if (p.length) endPids(p); }
async function efficiencySelected() {
  const p = selectedPids(); if (!p.length) return;
  const ok = await showDialog({ title: t('effTitle'), body: `<div class="dlg-text">${esc(t('effBody'))}</div>`, buttons: [{ label: t('effBtn'), accent: true, value: () => 1 }, { label: t('cancel') }] });
  if (!ok) return;
  reportErrors(await call('efficiency', p, true));
  setTimeout(poll, 300);
}

/* ---------- Details */
PAGE.details = {
  multi: true,
  cols: () => [
    { k: 'name', label: t('name'), w: 'minmax(200px,1.2fr)' },
    { k: 'pid', label: t('pid'), w: '72px', num: 1 },
    { k: 'status', label: t('status'), w: '104px' },
    { k: 'user', label: t('userName'), w: '120px' },
    { k: 'cpu', label: t('cpu'), w: '64px', num: 1 },
    { k: 'mem', label: t('memPrivate'), w: '150px', num: 1, title: t('memPrivate') },
    { k: 'threads', label: t('threads'), w: '72px', num: 1 },
    { k: 'desc', label: t('description'), w: 'minmax(140px,1fr)' },
  ],
  defaultSort: { key: 'name', dir: 1 },
  commands() {
    const s = selectedPids();
    return [
      { label: t('runTask'), icon: 'runTask', action: runNewTask }, { sep: 1 },
      { label: t('endTask'), icon: 'endTask', disabled: !s.length, action: endSelected },
      { label: t('efficiency'), icon: 'leaf', disabled: !s.length, action: efficiencySelected },
    ];
  },
  render(tbl) {
    const M = model(); if (!M) return;
    tbl.renderHead();
    const sort = S.sort.details || this.defaultSort;
    const appName = new Map(M.apps.map(a => [a.pid, a.name]));
    const list = S.snap.procs.filter(p => matchQ(p.name, p.pid, p.user)).map(p => Object.assign({}, p, {
      status: p.status === 'stopped' ? t('suspended') : p.nice >= 10 ? t('efficiencyOn') : t('running'),
      desc: p.app ? appName.get(p.app) || '' : (p.exe ? p.exe.split('/').pop() : ''),
    })).sort(sorter(sort.key, sort.dir));
    tbl.renderRows(list.map(p => ({
      id: 'p:' + p.pid,
      html: `<div class="td first" style="padding-left:16px"><span class="pic">${procIcon(p.bundle)}</span><span class="txt">${esc(p.name)}</span></div>` +
        `<div class="td num">${p.pid}</div><div class="td"><span class="txt">${esc(p.status)}</span></div><div class="td"><span class="txt">${esc(p.user)}</span></div>` +
        `<div class="td num">${String(Math.round(p.cpu)).padStart(2, '0')}</div><div class="td num">${nf0.format(p.mem / 1024)} K</div>` +
        `<div class="td num">${p.threads}</div><div class="td dim"><span class="txt">${esc(p.desc)}</span></div>`,
    })));
  },
  menu(id, x, y) {
    const p = model().byPid.get(+id.slice(2)); if (!p) return;
    showMenu(x, y, [
      { label: t('endTask'), icon: 'endTask', action: endSelected },
      { label: t('endTree'), icon: '', action: () => endPids([p.pid], true) },
      { sep: 1 },
      { label: t('efficiency'), icon: 'leaf', action: efficiencySelected },
      { sep: 1 },
      { label: t('openLocation'), icon: 'folder', disabled: !p.exe, action: () => call('open_location', p.bundle || p.exe) },
      { label: t('searchOnline'), icon: 'globe', action: () => call('search_online', p.name) },
      ...(p.app ? [{ label: t('goProcesses'), icon: 'processes', action: () => { S.sel.processes = new Set(['a:' + p.app]); go('processes', true); } }] : []),
    ]);
  },
};

/* ---------- Users */
PAGE.users = {
  cols: () => [
    { k: 'name', label: t('user'), w: 'minmax(220px,1fr)' },
    { k: 'status', label: t('status'), w: '128px' },
    { k: 'cpu', label: t('cpu'), w: '84px', num: 1 },
    { k: 'mem', label: t('memory'), w: '108px', num: 1 },
    { k: 'disk', label: t('disk'), w: '84px', num: 1 },
    { k: 'net', label: t('network'), w: '84px', num: 1 },
  ],
  defaultSort: { key: 'name', dir: 1 },
  commands: () => [{ label: t('runTask'), icon: 'runTask', action: runNewTask }],
  render(tbl) {
    const snap = S.snap; if (!snap) return;
    const sys = snap.sys;
    tbl.renderHead({ cpu: Math.round(sys.cpu) + '%', mem: Math.round(sys.mem.percent) + '%', disk: Math.round(sys.disk.active) + '%', net: Math.round(netTotals()) + '%' });
    const sort = S.sort.users || this.defaultSort, so = sorter(sort.key, sort.dir);
    const logged = new Set(S.users.map(u => u.name));
    const by = new Map();
    for (const p of snap.procs) { if (!p.user || !logged.has(p.user)) continue; (by.get(p.user) || by.set(p.user, []).get(p.user)).push(p); }
    const users = [...by].map(([name, ps]) => ({ id: 'u:' + name, name, ps, status: '', cpu: ps.reduce((s, p) => s + p.cpu, 0), mem: ps.reduce((s, p) => s + p.mem, 0), disk: 0, net: 0 }))
      .filter(u => matchQ(u.name, ...u.ps.map(p => p.name))).sort(so);
    const rows = [];
    for (const u of users) {
      const exp = S.expanded.has(u.id);
      rows.push({ id: u.id, html: nameCell(0, true, exp, icon('user1'), `${u.name} (${u.ps.length})`) + `<div class="td dim">${esc(t('active'))}</div>` + heatTd(pct(u.cpu), heat(u.cpu, HEAT_CPU)) + heatTd(mb(u.mem), heat(u.mem / sys.mem.total * 100, HEAT_MEM)) + heatTd('0 MB/s', 0) + heatTd('0 Mbps', 0) });
      if (exp) u.ps.map(p => Object.assign({}, p, { status: procStatus(p), disk: 0, net: 0 })).sort(so).forEach(p => rows.push({
        id: 'p:' + p.pid,
        html: nameCell(1, false, false, procIcon(p.bundle), p.name) + `<div class="td dim">${esc(p.status)}</div>` + heatTd(pct(p.cpu), heat(p.cpu, HEAT_CPU)) + heatTd(mb(p.mem), heat(p.mem / sys.mem.total * 100, HEAT_MEM)) + heatTd('0 MB/s', 0) + heatTd('0 Mbps', 0),
      }));
    }
    tbl.renderRows(rows);
  },
  toggle(id) { if (id.startsWith('u:')) { S.expanded.has(id) ? S.expanded.delete(id) : S.expanded.add(id); render(); } },
  open(id) { this.toggle(id); },
  menu(id, x, y) {
    if (id.startsWith('u:')) return showMenu(x, y, [{ label: S.expanded.has(id) ? t('collapse') : t('expand'), icon: '', action: () => this.toggle(id) }]);
    const pid = +id.slice(2);
    showMenu(x, y, [{ label: t('endTask'), icon: 'endTask', action: () => endPids([pid]) }, { label: t('goDetails'), icon: 'details', action: () => { S.sel.details = new Set(['p:' + pid]); go('details', true); } }]);
  },
};

/* ---------- App history */
PAGE.history = {
  cols: () => [{ k: 'name', label: t('name'), w: 'minmax(260px,1fr)' }, { k: 'cputime', label: t('cpuTime'), w: '140px', num: 1 }, { k: 'mem', label: t('memory'), w: '140px', num: 1 }],
  defaultSort: { key: 'cputime', dir: -1 },
  note: () => t('historyNote', { d: S.t0.toLocaleDateString(LANG === 'zh' ? 'zh-CN' : 'en-US') }),
  commands: () => [{ label: t('runTask'), icon: 'runTask', action: runNewTask }],
  render(tbl) {
    const M = model(); if (!M) return;
    tbl.renderHead();
    const sort = S.sort.history || this.defaultSort;
    const list = M.apps.filter(a => matchQ(a.name)).sort(sorter(sort.key, sort.dir));
    tbl.renderRows(list.map(a => ({ id: a.id, html: `<div class="td first" style="padding-left:16px"><span class="pic">${procIcon(a.bundle)}</span><span class="txt">${esc(a.name)}</span></div><div class="td num">${dur(a.cputime)}</div><div class="td num">${mb(a.mem)}</div>` })));
  },
  menu(id, x, y) { const pid = +id.slice(2); showMenu(x, y, [{ label: t('switchTo'), icon: 'switchTo', action: () => call('switch_to', pid) }, { label: t('goDetails'), icon: 'details', action: () => { S.sel.details = new Set(['p:' + pid]); go('details', true); } }]); },
};

/* ---------- Startup apps */
PAGE.startup = {
  cols: () => [
    { k: 'name', label: t('name'), w: 'minmax(240px,1fr)' }, { k: 'publisher', label: t('publisher'), w: '200px' },
    { k: 'status', label: t('status'), w: '120px' }, { k: 'impact', label: t('impact'), w: '140px' },
  ],
  defaultSort: { key: 'name', dir: 1 },
  note: () => t('startupNote'),
  async load() { S.startup = await call('startup'); render(); },
  current() { const id = [...sel()][0]; return S.startup && S.startup.find(r => 'st:' + r.label === id); },
  commands() {
    const c = this.current();
    return [
      { label: t('runTask'), icon: 'runTask', action: runNewTask }, { sep: 1 },
      { label: t('enable'), icon: 'enable', disabled: !c || c.enabled, action: () => this.toggleItem(true) },
      { label: t('disable'), icon: 'endTask', disabled: !c || !c.enabled, action: () => this.toggleItem(false) },
    ];
  },
  async toggleItem(on) { const c = this.current(); if (!c) return; await reportErrors(await call('startup_toggle', c.label, c.kind, on)); this.load(); },
  render(tbl) {
    tbl.renderHead();
    if (!S.startup) { this.load(); S.startup = []; }
    const sort = S.sort.startup || this.defaultSort;
    const list = S.startup.map(r => Object.assign({}, r, { status: r.enabled ? t('enabled') : t('disabled'), impact: t('notMeasured') }))
      .filter(r => matchQ(r.name, r.publisher, r.label)).sort(sorter(sort.key, sort.dir));
    tbl.renderRows(list.map(r => ({
      id: 'st:' + r.label,
      html: `<div class="td first" style="padding-left:16px" title="${esc(r.file)}"><span class="pic">${procIcon(r.icon)}</span><span class="txt">${esc(r.name)}</span></div><div class="td"><span class="txt">${esc(r.publisher)}</span></div><div class="td">${esc(r.status)}</div><div class="td">${esc(r.impact)}</div>`,
    })));
  },
  open() { const c = this.current(); if (c) this.toggleItem(!c.enabled); },
  menu(id, x, y) {
    const c = this.current(); if (!c) return;
    showMenu(x, y, [
      { label: c.enabled ? t('disable') : t('enable'), icon: c.enabled ? 'endTask' : 'enable', action: () => this.toggleItem(!c.enabled) },
      { label: t('openLocation'), icon: 'folder', action: () => call('open_location', c.file) },
      { label: t('searchOnline'), icon: 'globe', action: () => call('search_online', c.name) },
      { label: t('properties'), icon: 'info', action: () => call('open_location', c.program || c.file) },
    ]);
  },
};

/* ---------- Services */
PAGE.services = {
  cols: () => [
    { k: 'name', label: t('name'), w: 'minmax(260px,1.3fr)' }, { k: 'pid', label: t('pid'), w: '72px', num: 1 },
    { k: 'desc', label: t('description'), w: 'minmax(160px,1fr)' }, { k: 'status', label: t('status'), w: '110px' }, { k: 'group', label: t('group'), w: '150px' },
  ],
  defaultSort: { key: 'name', dir: 1 },
  async load() { S.services = await call('services'); render(); },
  current() { const id = [...sel()][0]; return S.services && S.services.find(r => 's:' + r.name === id); },
  commands() {
    const c = this.current();
    return [
      { label: t('runTask'), icon: 'runTask', action: runNewTask }, { sep: 1 },
      { label: t('start'), icon: 'play', disabled: !c || c.running, action: () => this.act('start') },
      { label: t('stop'), icon: 'stop', disabled: !c || !c.running, action: () => this.act('stop') },
      { label: t('restart'), icon: 'restart', disabled: !c || !c.running, action: () => this.act('restart') },
    ];
  },
  async act(a) { const c = this.current(); if (!c) return; await reportErrors(await call('service_action', c.name, a)); setTimeout(() => this.load(), 500); },
  render(tbl) {
    tbl.renderHead();
    if (!S.services) { this.load(); S.services = []; }
    const sort = S.sort.services || this.defaultSort;
    const list = S.services.map(r => Object.assign({}, r, { status: r.running ? t('running') : t('stopped') }))
      .filter(r => matchQ(r.name, r.pid, r.desc)).sort(sorter(sort.key, sort.dir));
    tbl.renderRows(list.map(r => ({
      id: 's:' + r.name,
      html: `<div class="td first" style="padding-left:16px"><span class="pic">${icon('gear2')}</span><span class="txt">${esc(r.name)}</span></div><div class="td num">${r.pid ?? ''}</div><div class="td"><span class="txt">${esc(r.desc)}</span></div><div class="td">${esc(r.status)}</div><div class="td dim"><span class="txt">${esc(r.group)}</span></div>`,
    })));
  },
  menu(id, x, y) {
    const c = this.current(); if (!c) return;
    showMenu(x, y, [
      { label: t('start'), icon: 'play', disabled: c.running, action: () => this.act('start') },
      { label: t('stop'), icon: 'stop', disabled: !c.running, action: () => this.act('stop') },
      { label: t('restart'), icon: 'restart', disabled: !c.running, action: () => this.act('restart') },
      { sep: 1 },
      { label: t('searchOnline'), icon: 'globe', action: () => call('search_online', c.name) },
      { label: t('goDetails'), icon: 'details', disabled: !c.pid, action: () => { S.sel.details = new Set(['p:' + c.pid]); go('details', true); } },
    ]);
  },
};

/* ---------- Performance */
let COLORS = null;
function colors() {
  if (COLORS) return COLORS;
  COLORS = {};
  for (const k of ['cpu', 'mem', 'dsk', 'net', 'gpu']) COLORS[k] = { line: cssVar('--' + k), fill: cssVar('--' + k + '-fill'), grid: cssVar('--' + k + '-grid') };
  COLORS.bg = cssVar('--layer');
  return COLORS;
}
function drawChart(cv, series, o) {
  const dpr = devicePixelRatio || 1;
  const w = cv.clientWidth, h = cv.clientHeight; if (!w || !h) return;
  if (cv.width !== Math.round(w * dpr) || cv.height !== Math.round(h * dpr)) { cv.width = Math.round(w * dpr); cv.height = Math.round(h * dpr); }
  const g = cv.getContext('2d');
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  g.clearRect(0, 0, w, h);
  const c = o.c, max = o.max || 100, n = o.n || HIST;
  const W = w - 1, H = h - 1;
  if (o.grid !== false) {
    g.strokeStyle = c.grid; g.lineWidth = 1; g.beginPath();
    const rows = o.rows || 10, cols = o.cols || 10;
    for (let i = 1; i < rows; i++) { const y = Math.round(H * i / rows) + .5; g.moveTo(0, y); g.lineTo(w, y); }
    const step = W / cols, off = ((S.tick % (n / cols)) / (n / cols)) * step;
    for (let x = W - off; x > 0; x -= step) { const xx = Math.round(x) + .5; g.moveTo(xx, 0); g.lineTo(xx, h); }
    g.stroke();
  }
  series.forEach((sv, si) => {
    if (!sv.length) return;
    const pts = sv.slice(-n);
    const start = n - pts.length;
    const X = i => (start + i) / (n - 1) * W, Y = v => H - Math.min(1, Math.max(0, v / max)) * (H - 1) + .5;
    g.beginPath();
    pts.forEach((v, i) => i ? g.lineTo(X(i), Y(v)) : g.moveTo(X(i), Y(v)));
    if (si === 0 && o.fill !== false) {
      g.save(); g.lineTo(X(pts.length - 1), h); g.lineTo(X(0), h); g.closePath(); g.fillStyle = c.fill; g.fill(); g.restore();
      g.beginPath(); pts.forEach((v, i) => i ? g.lineTo(X(i), Y(v)) : g.moveTo(X(i), Y(v)));
    }
    g.setLineDash(si === 1 ? [4, 3] : []);
    g.strokeStyle = c.line; g.lineWidth = o.lw || 1; g.stroke();
    g.setLineDash([]);
  });
  g.strokeStyle = c.line; g.lineWidth = 1; g.strokeRect(.5, .5, w - 1, h - 1);
}
function niceMax(v) {
  const steps = [1e5, 5e5, 1e6, 5e6, 1e7, 5e7, 1e8, 5e8, 1e9, 5e9, 1e10];
  return steps.find(s => s >= v * 1.05) || steps[steps.length - 1];
}
function niceMaxBytes(v) {
  const steps = [100 * 1024, 512 * 1024, 1048576, 5 * 1048576, 10 * 1048576, 50 * 1048576, 100 * 1048576, 500 * 1048576, 1073741824, 5 * 1073741824];
  return steps.find(s => s >= v * 1.05) || steps[steps.length - 1];
}
function perfDevices() {
  const sys = S.snap.sys, st = S.stat, H = S.hist;
  const d = [];
  d.push({ id: 'cpu', c: 'cpu', title: t('cpu'), sub: [`${Math.round(sys.cpu)}%${sys.freq ? '  ' + sys.freq.toFixed(2) + ' GHz' : ''}`], series: [H.cpu], max: 100 });
  const m = sys.mem;
  const mu = memUsed(m);
  d.push({ id: 'mem', c: 'mem', title: t('memory'), sub: [`${(mu / 1073741824).toFixed(1)}/${(m.total / 1073741824).toFixed(1)} GB (${Math.round(mu / m.total * 100)}%)`], series: [H.mem], max: 100 });
  d.push({ id: 'disk', c: 'dsk', title: `${t('disk')} 0 (/)`, sub: [st.diskSSD ? t('ssd') : t('hdd'), `${Math.round(sys.disk.active)}%`], series: [H.disk], max: 100 });
  for (const n of sys.nets) {
    const hn = H.net[n.nic] || { s: [], r: [] };
    const mx = niceMax(Math.max(...hn.s, ...hn.r, 1));
    d.push({ id: 'net:' + n.nic, c: 'net', title: n.kind === 'wifi' ? t('wifi') : t('ethernet'), sub: [n.nic, `${t('S')}: ${bits(n.sent).replace(' ', ' ')}  ${t('R')}: ${bits(n.recv)}`], series: [hn.r, hn.s], max: mx, net: n });
  }
  d.push({ id: 'gpu', c: 'gpu', title: 'GPU 0', sub: [st.gpuName, `${sys.gpu.util}%${sys.gpu.freq ? ` (${Math.round(sys.gpu.freq)} MHz)` : ''}`], series: [H.gpu], max: 100 });
  return d;
}
PAGE.performance = {
  noTable: true,
  commands: () => [
    { label: t('runTask'), icon: 'runTask', action: runNewTask },
    { label: '', icon: 'more', iconOnly: 1, action: (b) => { const r = b.getBoundingClientRect(); showMenu(r.right, r.bottom + 4, [{ label: 'Copy', icon: '', action: copyPerf }], true); } },
  ],
  mount(host) {
    host.innerHTML = '<div class="perf"><div class="perf-list" id="perfList"></div><div class="perf-detail" id="perfDetail"></div></div>';
    $('#perfList').addEventListener('click', e => { const b = e.target.closest('.pcard'); if (b) { S.perfSel = b.dataset.id; this._dk = null; this.render(); } });
    $('#perfDetail').addEventListener('contextmenu', e => {
      e.preventDefault();
      if (S.perfSel !== 'cpu') return;
      showMenu(e.clientX, e.clientY, [{ head: t('changeGraph') }, { label: t('overall'), checked: S.cpuView === 'overall', icon: '', action: () => { S.cpuView = 'overall'; this._dk = null; this.render(); } }, { label: t('logicalView'), checked: S.cpuView === 'logical', icon: '', action: () => { S.cpuView = 'logical'; this._dk = null; this.render(); } }]);
    });
    this._lk = null; this._dk = null;
  },
  render() {
    if (!S.snap) return;
    const devs = perfDevices();
    if (!devs.find(d => d.id === S.perfSel)) S.perfSel = 'cpu';
    const list = $('#perfList'); if (!list) return;
    const lk = devs.map(d => d.id).join('|') + LANG;
    if (lk !== this._lk) {
      list.innerHTML = devs.map(d => `<button class="pcard" data-id="${d.id}"><canvas></canvas><div class="pc-body"><div class="pc-t"></div><div class="pc-s"></div><div class="pc-s"></div></div></button>`).join('');
      this._lk = lk;
    }
    const C = colors();
    devs.forEach((d, i) => {
      const el = list.children[i];
      el.classList.toggle('selected', d.id === S.perfSel);
      el.querySelector('.pc-t').textContent = d.title;
      const ss = el.querySelectorAll('.pc-s');
      ss[0].textContent = d.sub[0] || ''; ss[1].textContent = d.sub[1] || '';
      drawChart(el.querySelector('canvas'), d.series, { c: C[d.c], max: d.max, rows: 4, cols: 4, grid: false, n: HIST });
    });
    this.detail(devs.find(d => d.id === S.perfSel), C);
  },
  detail(d, C) {
    const box = $('#perfDetail'); const sys = S.snap.sys, st = S.stat, H = S.hist;
    const key = d.id + '|' + S.cpuView + '|' + LANG;
    const head = (title, sub) => `<div class="pd-head"><div class="pd-title">${esc(title)}</div><div class="pd-sub">${esc(sub)}</div></div>`;
    const labels = (l, r, cls = '') => `<div class="chart-labels ${cls}"><span>${l}</span><span>${r}</span></div>`;
    const stat = (k, id) => `<div class="stat"><div class="k">${k}</div><div class="v" id="${id}"></div></div>`;
    if (this._dk !== key) {
      this._dk = key;
      let html = '';
      if (d.id === 'cpu') {
        const n = st.logical;
        html = head(t('cpu'), st.cpuName) + labels(t('pctUtilOver', { n: 60 }), '100%') +
          `<div class="chart-wrap">${S.cpuView === 'logical' ? `<div class="cores-grid" id="coresGrid"></div>` : '<canvas id="mainChart"></canvas>'}</div>` + labels(t('seconds60'), '0', 'bottom') +
          `<div class="pd-stats"><div class="col">${stat(t('utilization'), 'sU')}${stat(t('speed'), 'sS')}${stat(t('processesCount'), 'sP')}${stat(t('threadsCount'), 'sT')}${stat(t('uptime'), 'sUp')}</div>
          <div class="kv">${st.pcores ? kvRow(`${esc(clusterName(st.pname))} × ${st.pcores}`, '—', 'clP') + kvRow(`${esc(clusterName(st.ename))} × ${st.ecores}`, '—', 'clE') : kvRow(t('cores'), st.cores)}${kvRow(t('logical'), n)}${kvRow(t('cacheL'), `L1 ${sizeStr(st.l1)} · L2 ${sizeStr(st.l2)}${st.l3 ? ' · L3 ' + sizeStr(st.l3) : ''}`)}${kvRow(t('virtualization'), st.virtualization ? t('enabledL') : t('disabledL'))}${st.baseGHz ? kvRow(t('baseSpeed'), st.baseGHz + ' GHz') : ''}</div></div>`;

      } else if (d.id === 'mem') {
        html = head(t('memory'), gb(st.memTotal)) + labels(t('memUsage'), gb(st.memTotal)) + '<div class="chart-wrap"><canvas id="mainChart"></canvas></div>' + labels(t('seconds60'), '0', 'bottom') +
          `<div class="chart-labels" style="margin-top:12px"><span>${t('memComposition')}</span><span></span></div><div class="comp" id="memComp"></div>` +
          `<div class="pd-stats"><div class="col grid3">${stat(t('inUseComp'), 'mU')}${stat(t('available'), 'mA')}${stat(t('pressure'), 'mPr')}${stat(t('appMem'), 'mApp')}${stat(t('wired'), 'mW')}${stat(t('swapUsed'), 'mS')}</div>
          <div class="kv">${[[t('memSpeed'), st.memSpeed || '—'], [t('formFactor'), t('unifiedShort')], [t('memTypeL'), st.memType || '—'], [t('maker'), st.memMaker || '—']].map(([k, v]) => `<div class="k">${k}</div><div class="v">${esc(v)}</div>`).join('')}
          <div class="k">${t('pageIO')}</div><div class="v" id="mPIO"></div><div class="k">${t('swapIO')}</div><div class="v" id="mSIO"></div></div></div>`;
      } else if (d.id === 'disk') {
        html = head(`${t('disk')} 0 (/)`, st.diskName) + labels(t('activeTime'), '100%') + '<div class="chart-wrap"><canvas id="mainChart"></canvas></div>' + labels(t('seconds60'), '0', 'bottom') +
          `<div style="margin-top:12px">${labels(t('transferRate'), '<span id="dMax"></span>')}</div><div class="chart-wrap small"><canvas id="subChart"></canvas></div>` +
          `<div class="pd-stats"><div class="col grid3">${stat(t('activeTime'), 'dA')}${stat(t('avgResp'), 'dRT')}${stat('IOPS', 'dIO')}${stat(`<span class="legend-line" style="border-color:${C.dsk.line}"></span>${t('readSpeed')}`, 'dR')}${stat(`<span class="legend-line dash" style="border-color:${C.dsk.line}"></span>${t('writeSpeed')}`, 'dW')}${stat(t('freeSpace'), 'dFree')}</div>
          <div class="kv">${kvRow(t('capacity'), tb(st.diskTotal))}${kvRow(t('usedSpace'), '—', 'dUsed')}${kvRow(t('volume'), `${st.volName || '/'} (${st.diskFS})`)}${kvRow(t('systemDisk'), t('yes'))}${kvRow(t('pageFile'), t('yes'))}${kvRow(t('type'), `${st.diskSSD ? t('ssd') : t('hdd')}${st.diskProtocol ? ' (' + st.diskProtocol + ')' : ''}`)}${kvRow(t('location'), st.diskLocation === 'Internal' ? t('builtIn') : (st.diskLocation || '—'))}${kvRow(t('smart'), st.diskSmart === 'Verified' ? t('smartOk') : (st.diskSmart || '—'))}${kvRow('FileVault', st.fileVault === 'Yes' ? t('enabledL') : t('disabledL'))}</div></div>`;
      } else if (d.id.startsWith('net:')) {
        const n = d.net;
        html = head(d.title, n.port || n.nic) + labels(t('throughput'), '<span id="nMax"></span>') + '<div class="chart-wrap"><canvas id="mainChart"></canvas></div>' + labels(t('seconds60'), '0', 'bottom') +
          `<div class="pd-stats"><div class="col grid3">${stat(`<span class="legend-line dash" style="border-color:${C.net.line}"></span>${t('send')}`, 'nS')}${stat(`<span class="legend-line" style="border-color:${C.net.line}"></span>${t('receive')}`, 'nR')}${stat(t('packets'), 'nPk')}${stat(t('totSent'), 'nTS')}${stat(t('totRecv'), 'nTR')}${stat(t('errors'), 'nErr')}</div>
          <div class="kv">${kvRow(t('adapter'), n.nic)}${kvRow(t('dnsName'), st.hostname || '—')}${kvRow(t('connType'), n.kind === 'wifi' ? '802.11 (Wi-Fi)' : t('ethernet'))}${kvRow(t('linkSpeed'), n.speed ? `${n.speed >= 1000 ? n.speed / 1000 + ' Gbps' : n.speed + ' Mbps'}${n.duplex === 2 ? ' · ' + t('fullDuplex') : n.duplex === 1 ? ' · ' + t('halfDuplex') : ''}` : '—')}${kvRow('MTU', n.mtu || '—')}${kvRow(t('macAddr'), n.mac || '—')}${kvRow(t('ipv4'), n.v4.join(', ') || '—')}${kvRow(t('ipv6'), n.v6.join(', ') || '—')}${kvRow(t('gateway'), n.gateway || '—')}${kvRow(t('dnsServers'), (st.dns || []).join(', ') || '—')}</div></div>`;
      } else if (d.id === 'gpu') {
        const fmax = (st.gpuFreqs || []).slice(-1)[0];
        const eng = (id, label, rid) => `<div class="eng">${labels(label, `<span id="${rid}"></span>`)}<div class="chart-wrap"><canvas id="${id}"></canvas></div></div>`;
        html = head('GPU', st.gpuName) +
          `<div class="eng-grid">${eng('gE0', t('engDevice'), 'gL0')}${eng('gE1', t('engRenderer'), 'gL1')}${eng('gE2', t('engTiler'), 'gL2')}${eng('gE3', t('engFreq'), 'gL3')}</div>` +
          `<div style="margin-top:12px">${labels(t('sharedMemUsage'), `<span id="gMaxMem"></span>`)}</div><div class="chart-wrap small"><canvas id="gMemChart"></canvas></div>` +
          `<div class="pd-stats"><div class="col">${stat(t('utilization'), 'gU')}${stat(t('gpuFreq'), 'gF')}${stat(t('gpuPower'), 'gP')}${stat(t('gpuActive'), 'gA')}${stat(t('sharedGpuMem'), 'gM')}</div>
          <div class="kv">${[[t('gpuCores'), st.gpuCores ?? '—'], [t('maxFreq'), fmax ? Math.round(fmax) + ' MHz' : '—'], [t('metal'), st.metal || '—'], [t('driver'), st.gpuDriver || '—'], [t('displays'), (st.displays || []).length ? st.displays.join(', ') : '—'], [t('location'), t('builtIn')]].map(([k, v]) => `<div class="k">${k}</div><div class="v">${esc(v)}</div>`).join('')}</div></div>`;
      }
      box.innerHTML = html;
      if (d.id === 'cpu' && S.cpuView === 'logical') {
        const n = st.logical, g = $('#coresGrid'), cols = Math.ceil(Math.sqrt(n * 1.6)), rows = Math.ceil(n / cols);
        g.style.gridTemplateColumns = `repeat(${cols},1fr)`; g.style.gridTemplateRows = `repeat(${rows},1fr)`;
        g.innerHTML = Array.from({ length: n }, () => '<canvas></canvas>').join('');
      }
    }
    const set = (id, v) => { const e = document.getElementById(id); if (e && e.textContent !== String(v)) e.textContent = v; };
    const setH = (id, v) => { const e = document.getElementById(id); if (e) e.innerHTML = v; };
    if (d.id === 'cpu') {
      if (S.cpuView === 'logical') [...$('#coresGrid').children].forEach((cv, i) => drawChart(cv, [H.percpu.map(a => a[i] || 0)], { c: C.cpu, rows: 4, cols: 4 }));
      else drawChart($('#mainChart'), [H.cpu], { c: C.cpu });
      set('sU', Math.round(sys.cpu) + '%'); set('sS', sys.freq ? sys.freq.toFixed(2) + ' GHz' : '—');
      const cl = sys.clusters || {};
      for (const k of ['P', 'E']) { const c = cl[k]; set('cl' + k, c ? `${(c.freq / 1000).toFixed(2)} GHz / ${(c.max / 1000).toFixed(2)} GHz` : '—'); }
      set('sP', nf0.format(sys.nproc)); set('sT', nf0.format(sys.threads)); set('sUp', dur(sys.uptime, true));
    } else if (d.id === 'mem') {
      const m = sys.mem;
      drawChart($('#mainChart'), [H.mem], { c: C.mem });
      const mu = memUsed(m), G = b => (b / 1073741824).toFixed(1);
      if (m.app != null) {
        set('mU', `${G(mu)} GB (${G(m.compressed)} GB)`); set('mA', gb(m.cachedFiles + m.freeP));
        set('mCm', `${G(mu + m.swapUsed)}/${G(m.total + m.swapTotal)} GB`); set('mC', gb(m.cachedFiles));
        set('mApp', gb(m.app)); set('mW', gb(m.wiredP)); set('mPr', m.pressure != null ? m.pressure + '%' : '—');
        set('mS', `${G(m.swapUsed)}/${G(m.swapTotal)} GB`);
        set('mPIO', `${kbs(m.pageins)} / ${kbs(m.pageouts)}`); set('mSIO', `${kbs(m.swapins)} / ${kbs(m.swapouts)}`);
      } else { set('mU', gb(m.used)); set('mA', gb(m.avail)); set('mW', gb(m.wired)); set('mC', gb(m.inactive)); set('mS', gb(m.swapUsed)); }
      const P = b => (b / m.total * 100).toFixed(2) + '%';
      const a1 = m.app != null ? m.app + m.wiredP : m.used, a2 = m.compressed || 0, a3 = m.cachedFiles != null ? m.cachedFiles : m.inactive;
      setH('memComp', `<div style="width:${P(a1)};background:${C.mem.fill.replace(/[\d.]+\)$/, '.38)')}" title="${t('inUse')} ${G(a1)} GB"></div><div style="width:${P(a2)};background:${C.mem.fill.replace(/[\d.]+\)$/, '.22)')}" title="${t('compressed')} ${G(a2)} GB"></div><div style="width:${P(a3)};background:${C.mem.fill}" title="${t('cached')} ${G(a3)} GB"></div><div style="flex:1" title="${t('free')}"></div>`);
    } else if (d.id === 'disk') {
      drawChart($('#mainChart'), [H.disk], { c: C.dsk });
      const mx = niceMaxBytes(Math.max(...H.diskR, ...H.diskW, 1));
      drawChart($('#subChart'), [H.diskR, H.diskW], { c: C.dsk, max: mx, rows: 4, fill: false });
      set('dMax', kbs(mx)); set('dA', Math.round(sys.disk.active) + '%'); set('dR', kbs(sys.disk.read)); set('dW', kbs(sys.disk.write));
      set('dRT', (sys.disk.resp || 0).toFixed(1) + ' ms'); set('dIO', `${nf0.format(sys.disk.riops || 0)} / ${nf0.format(sys.disk.wiops || 0)}`);
      set('dFree', tb(sys.disk.free || 0)); set('dUsed', tb(sys.disk.used || 0));
    } else if (d.id.startsWith('net:')) {
      const n = d.net, hn = H.net[n.nic] || { s: [], r: [] };
      drawChart($('#mainChart'), [hn.r, hn.s], { c: C.net, max: d.max });
      set('nMax', bits(d.max)); set('nS', bits(n.sent)); set('nR', bits(n.recv));
      set('nPk', `${nf0.format(n.pin || 0)} / ${nf0.format(n.pout || 0)}`); set('nTS', tb(n.totSent || 0)); set('nTR', tb(n.totRecv || 0)); set('nErr', nf0.format(n.errs || 0));
    } else if (d.id === 'gpu') {
      const g = sys.gpu, eo = { c: C.gpu, rows: 4, cols: 6 };
      drawChart($('#gE0'), [H.gpu], eo); drawChart($('#gE1'), [H.gpuR], eo); drawChart($('#gE2'), [H.gpuT], eo); drawChart($('#gE3'), [H.gpuF], eo);
      drawChart($('#gMemChart'), [H.gpuM], { c: C.gpu, rows: 4 });
      set('gL0', g.util + '%'); set('gL1', g.renderer + '%'); set('gL2', g.tiler + '%'); set('gL3', g.freq != null ? Math.round(g.freq) + ' MHz' : '—');
      set('gMaxMem', gb(g.alloc));
      set('gU', g.util + '%'); set('gF', g.freq != null ? Math.round(g.freq) + ' MHz' : '—');
      set('gP', g.power != null ? g.power.toFixed(2) + ' W' : '—'); set('gA', g.active != null ? Math.round(g.active) + '%' : '—');
      set('gM', `${(g.mem / 1073741824).toFixed(1)}/${(g.alloc / 1073741824).toFixed(1)} GB`);
    }
  },
};
function copyPerf() {
  const s = S.snap.sys, st = S.stat;
  const txt = `CPU\n\t${st.cpuName}\n\t${t('utilization')}\t${Math.round(s.cpu)}%\n\t${t('processesCount')}\t${s.nproc}\n\t${t('threadsCount')}\t${s.threads}\n\t${t('uptime')}\t${dur(s.uptime, true)}\n${t('memory')}\n\t${gb(s.mem.used)} / ${gb(s.mem.total)}\nGPU\n\t${st.gpuName}\t${s.gpu.util}%`;
  navigator.clipboard && navigator.clipboard.writeText(txt);
}

/* ---------- Settings */
PAGE.settings = {
  noTable: true,
  commands: () => [],
  mount(host) { this.host = host; this.draw(); },
  draw() {
    const st = S.settings;
    const combo = (id, val, opts) => `<button class="combo" data-combo="${id}"><span>${esc((opts.find(o => o[0] === val) || opts[0])[1])}</span>${icon('chevronDown')}</button>`;
    const check = (id, on, label) => `<button class="check ${on ? 'on' : ''}" data-check="${id}"><span class="box">${icon('check')}</span><span>${esc(label)}</span></button>`;
    const radio = (grp, v, cur, label) => `<button class="radio ${v === cur ? 'on' : ''}" data-radio="${grp}" data-v="${v}"><span class="dot"></span><span>${esc(label)}</span></button>`;
    this.opts = {
      startPage: PAGES.map(p => [p, t(p)]),
      speed: [['high', t('sHigh')], ['normal', t('sNormal')], ['low', t('sLow')], ['paused', t('sPaused')]],
      lang: [['auto', t('langAuto')], ['zh', '中文(简体)'], ['en', 'English']],
    };
    this.host.innerHTML = `<div class="settings">
      <h2>${t('defaultStart')}</h2><div class="set-row">${combo('startPage', st.startPage, this.opts.startPage)}</div>
      <h2>${t('updateSpeed')}</h2><div class="set-row">${combo('speed', st.speed, this.opts.speed)}</div>
      <h2>${t('windowMgmt')}</h2><div class="set-row">${check('onTop', st.onTop, t('alwaysOnTop'))}</div>
      <h2>${t('otherOptions')}</h2><div class="set-row">${check('groupByType', st.groupByType !== false, t('groupByType'))}</div>
      <h2>${t('appTheme')}</h2><div class="set-row" style="gap:0">${radio('theme', 'light', st.theme, t('light'))}${radio('theme', 'dark', st.theme, t('dark'))}${radio('theme', 'system', st.theme, t('useSystem'))}</div>
      <h2>${t('language')}</h2><div class="set-row">${combo('lang', st.lang || 'auto', this.opts.lang)}</div>
      <h2>${t('about')}</h2><div class="about">${esc(t('aboutText'))}<br>${esc(S.stat.model || '')} · macOS ${esc(S.stat.osVersion || '')}</div>
    </div>`;
    this.host.onclick = e => {
      const c = e.target.closest('[data-combo]'), ch = e.target.closest('[data-check]'), r = e.target.closest('[data-radio]');
      if (c) {
        const id = c.dataset.combo, rc = c.getBoundingClientRect();
        showMenu(rc.left - 4, rc.bottom + 4, this.opts[id].map(([v, l]) => ({ label: l, checked: (st[id] || 'auto') === v, action: () => this.set(id, v) })));
      } else if (ch) this.set(ch.dataset.check, !(ch.dataset.check === 'groupByType' ? st.groupByType !== false : st[ch.dataset.check]));
      else if (r) this.set(r.dataset.radio, r.dataset.v);
    };
  },
  set(k, v) {
    S.settings[k] = v; saveSettings();
    if (k === 'theme') applyTheme();
    if (k === 'lang') { applyLang(); buildNav(); renderCommands(); $('#pageTitle').textContent = t(S.page); }
    if (k === 'speed') schedule();
    this.draw();
  },
  render() { },
};

/* ============================================================ shell */
let TABLE = null;
function buildNav() {
  const item = p => `<button class="nav-item ${S.page === p ? 'selected' : ''}" data-page="${p}" title="${esc(t(p))}">${icon(PAGE_ICON[p])}<span class="label">${esc(t(p))}</span></button>`;
  $('#navList').innerHTML = PAGES.map(item).join('');
  $('#navFooter').innerHTML = item('settings');
  $('#navToggle').title = S.settings.navExpanded ? t('closeNav') : t('openNav');
}
function go(page, keepSel) {
  closeMenu();
  S.page = page;
  if (!keepSel) S.sel[page] = new Set();
  if (page === 'services') S.services = null;
  if (page === 'startup') S.startup = null;
  if (page === 'users') call('users').then(u => { S.users = u; render(); });
  document.querySelectorAll('.nav-item[data-page]').forEach(b => b.classList.toggle('selected', b.dataset.page === page));
  $('#pageTitle').textContent = t(page);
  const host = $('#page');
  const P = PAGE[page];
  TABLE = null;
  if (P.noTable) P.mount(host);
  else {
    host.innerHTML = (P.note ? `<div class="note">${esc(P.note())}</div>` : '') + '<div class="tblhost" style="flex:1;min-height:0;display:flex;flex-direction:column"></div>';
    TABLE = new Table(host.querySelector('.tblhost'), { cols: P.cols(), defaultSort: P.defaultSort, multi: P.multi, onToggle: id => P.toggle && P.toggle(id), onOpen: id => P.open && P.open(id), onMenu: (id, x, y) => P.menu && P.menu(id, x, y) });
  }
  renderCommands();
  render();
  if (keepSel && TABLE) requestAnimationFrame(() => { const id = [...sel()][0]; const el = id && TABLE.els.get(id); el && el.scrollIntoView({ block: 'center' }); });
}
let CMDS = [];
function renderCommands() {
  const P = PAGE[S.page];
  CMDS = P.commands ? P.commands() : [];
  const bar = $('#commandbar');
  const html = CMDS.map((c, i) => c.sep ? '<div class="cmd-sep"></div>' :
    `<button class="cmd ${c.iconOnly ? 'icon-only' : ''}" data-c="${i}" ${c.disabled ? 'disabled' : ''}>${icon(c.icon)}${c.label ? `<span>${esc(c.label)}</span>` : ''}${c.chev ? icon('chevronDown', 'chev') : ''}</button>`).join('');
  if (bar._h !== html) { bar.innerHTML = html; bar._h = html; }
}
$('#commandbar').addEventListener('click', e => { const b = e.target.closest('.cmd'); if (b && !b.disabled) { const c = CMDS[+b.dataset.c]; c.action && c.action(b); } });

let rafPending = false;
function render() {
  if (rafPending) return; rafPending = true;
  requestAnimationFrame(() => {
    rafPending = false;
    const P = PAGE[S.page];
    if (TABLE) { TABLE.o.cols = P.cols(); P.render(TABLE); } else P.render();
    renderCommands();
    flushIcons();
  });
}

/* ============================================================ polling */
function pushHist(arr, v) { arr.push(v); if (arr.length > HIST) arr.shift(); }
async function poll() {
  try {
    const snap = await call('snapshot');
    S.snap = snap; S.tick++;
    const s = snap.sys, H = S.hist;
    pushHist(H.cpu, s.cpu); pushHist(H.mem, memUsed(s.mem) / s.mem.total * 100); pushHist(H.disk, s.disk.active);
    pushHist(H.diskR, s.disk.read); pushHist(H.diskW, s.disk.write); pushHist(H.gpu, s.gpu.util); pushHist(H.gpuR, s.gpu.renderer); pushHist(H.gpuT, s.gpu.tiler);
    const fmax = (S.stat.gpuFreqs || []).slice(-1)[0]; pushHist(H.gpuF, s.gpu.freq && fmax ? s.gpu.freq / fmax * 100 : 0);
    pushHist(H.gpuM, s.gpu.alloc ? s.gpu.mem / s.gpu.alloc * 100 : 0); pushHist(H.percpu, s.percpu);
    for (const n of s.nets) { const h = H.net[n.nic] ||= { s: [], r: [] }; pushHist(h.s, n.sent); pushHist(h.r, n.recv); }
    render();
  } catch (e) { console.error(e); }
}
let timer = null;
const SPEED = { high: 500, normal: 1000, low: 4000 };
function schedule() {
  clearTimeout(timer);
  const ms = SPEED[S.settings.speed || 'normal'];
  if (!ms) return;
  timer = setTimeout(async () => { await poll(); schedule(); }, ms);
}

/* ============================================================ window chrome */
function setMaxIcon() { $('#capMax').innerHTML = icon(S.maximized ? 'capRestore' : 'capMax'); document.body.classList.toggle('maximized', S.maximized); }
function toggleMax() { S.maximized = !S.maximized; call('win', S.maximized ? 'maximize' : 'restore'); setMaxIcon(); }
$('#capMin').onclick = () => call('win', 'minimize');
$('#capMax').onclick = toggleMax;
$('#capClose').onclick = () => call('win', 'close');
$('#titlebar').addEventListener('dblclick', e => { if (!BROWSER && e.target.classList.contains('pywebview-drag-region')) toggleMax(); });
$('#navToggle').onclick = () => { S.settings.navExpanded = !S.settings.navExpanded; $('#nav').classList.toggle('expanded', S.settings.navExpanded); buildNav(); saveSettings(); };
$('#nav').addEventListener('click', e => { const b = e.target.closest('.nav-item[data-page]'); if (b && b.dataset.page !== S.page) go(b.dataset.page); });
$('#search').addEventListener('input', e => { S.search = e.target.value; render(); });
document.addEventListener('contextmenu', e => { if (!e.target.closest('input')) e.preventDefault(); });
document.addEventListener('keydown', e => {
  if (e.key === 'Escape') { if (openMenuEl) closeMenu(); else if (document.activeElement === $('#search')) { $('#search').value = ''; S.search = ''; render(); $('#search').blur(); } }
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'f') { e.preventDefault(); $('#search').focus(); }
  if ((e.key === 'Delete' || (e.key === 'Backspace' && e.metaKey)) && document.activeElement.tagName !== 'INPUT' && (S.page === 'processes' || S.page === 'details')) endSelected();
  if (e.key === 'F5') { e.preventDefault(); poll(); }
});
window.addEventListener('resize', () => { PAGE.performance._dk = null; render(); });

/* ============================================================ boot */
(async function boot() {
  $('#tbIcon').innerHTML = APP_ICON;
  hydrateIcons();
  const bridged = await waitBridge();
  BROWSER = !bridged;
  document.body.classList.toggle('browser', BROWSER);
  const [settings, stat] = await Promise.all([call('get_settings'), call('static')]);
  S.settings = settings; S.stat = stat;
  applyTheme(); applyLang();
  $('#nav').classList.toggle('expanded', !!settings.navExpanded && innerWidth > 760);
  buildNav();
  await poll();
  go(PAGES.includes(settings.startPage) ? settings.startPage : 'processes');
  schedule();
})();
