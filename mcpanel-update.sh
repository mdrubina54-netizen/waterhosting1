#!/bin/bash
# McPanel update: transparent theme + Plugins / Mods / Players / Version tabs
# Run as root:  bash mcpanel-update.sh
set -e
PANEL=/var/www/pterodactyl
PUB=$PANEL/public/extensions/mcpanel
WRAP=$PANEL/resources/views/blueprint/dashboard/wrappers/mcpanel.blade.php

if [ ! -d "$PUB" ] || [ ! -f "$WRAP" ]; then
  echo "McPanel is not installed (missing $PUB or $WRAP). Install it first with: blueprint -install mcpanel"
  exit 1
fi

cat > "$PUB/mctools.js" << 'MCP_JS_END'
(function () {
  'use strict';
  if (window.__mcpTools) return;
  window.__mcpTools = true;

  var TOOLS = [
    { id: 'plugins', label: 'Plugins' },
    { id: 'mods', label: 'Mods' },
    { id: 'players', label: 'Players' },
    { id: 'versions', label: 'Version' }
  ];
  var state = { open: null, path: null };

  function sid() { var m = location.pathname.match(/\/server\/([^\/]+)/); return m ? m[1] : null; }
  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }
  function $(id) { return document.getElementById(id); }
  function xsrf() { var m = document.cookie.match(/(?:^|; )XSRF-TOKEN=([^;]+)/); return m ? decodeURIComponent(m[1]) : ''; }

  async function api(method, path, body, raw) {
    var opts = {
      method: method,
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest', 'X-XSRF-TOKEN': xsrf() }
    };
    if (body !== undefined) { opts.headers['Content-Type'] = 'application/json'; opts.body = JSON.stringify(body); }
    var res = await fetch('/api/client/servers/' + sid() + path, opts);
    var txt = await res.text();
    if (!res.ok) throw new Error(res.status + ' ' + txt.slice(0, 160));
    if (raw) return txt;
    return txt ? JSON.parse(txt) : null;
  }

  async function serverState() {
    try { var r = await api('GET', '/resources'); return r.attributes.current_state; } catch (e) { return 'unknown'; }
  }

  async function pullFile(url, dir, filename) {
    await api('POST', '/files/pull', { url: url, directory: dir, filename: filename, use_header: false, foreground: true });
  }

  /* ---------- sidebar links ---------- */
  function injectLinks() {
    if (!sid()) return;
    var files = document.querySelector('a[href$="/files"]');
    if (!files || !files.parentElement) return;
    var box = files.parentElement;
    if (box.querySelector('.mcp-tool-link')) return;
    var before = box.querySelector('a[href$="/settings"]');
    TOOLS.forEach(function (t) {
      var a = document.createElement('a');
      a.href = '#mc-' + t.id;
      a.className = (files.className || '').replace(/\bactive\b/g, '').trim() + ' mcp-tool-link';
      a.setAttribute('data-tool', t.id);
      a.textContent = t.label;
      a.addEventListener('click', function (e) { e.preventDefault(); e.stopPropagation(); openTool(t.id); });
      if (before) box.insertBefore(a, before); else box.appendChild(a);
    });
    if (!box.getAttribute('data-mcp')) {
      box.setAttribute('data-mcp', '1');
      box.addEventListener('click', function (e) {
        if (!e.target.closest || !e.target.closest('.mcp-tool-link')) closeTool();
      }, true);
    }
  }

  /* ---------- panel ---------- */
  function panel() {
    var p = $('mcp-tools');
    if (!p) { p = document.createElement('div'); p.id = 'mcp-tools'; document.body.appendChild(p); }
    return p;
  }
  function closeTool() {
    state.open = null;
    document.body.classList.remove('mcp-tool-open');
    var p = $('mcp-tools'); if (p) p.style.display = 'none';
    document.querySelectorAll('.mcp-tool-link').forEach(function (l) { l.classList.remove('mcp-active'); });
  }
  function openTool(id) {
    state.open = id; state.path = location.pathname;
    document.body.classList.add('mcp-tool-open');
    document.querySelectorAll('.mcp-tool-link').forEach(function (l) {
      l.classList.toggle('mcp-active', l.getAttribute('data-tool') === id);
    });
    var p = panel(); p.style.display = 'block'; p.scrollTop = 0;
    if (id === 'plugins') renderBrowser(p, { title: 'Plugins', type: 'plugin', dir: '/plugins', loaders: ['paper', 'spigot', 'bukkit', 'purpur', 'folia'] });
    else if (id === 'mods') renderBrowser(p, { title: 'Mods', type: 'mod', dir: '/mods', loaders: ['fabric', 'forge', 'neoforge', 'quilt'] });
    else if (id === 'players') renderPlayers(p);
    else renderVersions(p);
  }

  /* ---------- plugins / mods ---------- */
  var gvCache = null;
  async function gameVersions() {
    if (!gvCache) {
      var r = await fetch('https://api.modrinth.com/v2/tag/game_version');
      var d = await r.json();
      gvCache = d.filter(function (x) { return x.version_type === 'release'; }).map(function (x) { return x.version; });
    }
    return gvCache;
  }

  function renderBrowser(p, cfg) {
    p.innerHTML =
      '<h2 class="mcp-h">' + cfg.title + '</h2>' +
      '<div class="mcp-card"><div class="mcp-row">' +
      '<input class="mcp-in" id="mcp-q" placeholder="Search ' + cfg.title.toLowerCase() + '...">' +
      '<select class="mcp-in" id="mcp-loader">' + cfg.loaders.map(function (l) { return '<option>' + l + '</option>'; }).join('') + '</select>' +
      '<select class="mcp-in" id="mcp-gv"><option value="">Any version</option></select>' +
      '<button class="mcp-btn" id="mcp-go">Search</button></div></div>' +
      '<div id="mcp-res"></div>' +
      '<h3 class="mcp-h3">Installed in ' + cfg.dir + '</h3><div id="mcp-inst" class="mcp-card">Loading...</div>';

    gameVersions().then(function (vs) {
      var sel = $('mcp-gv'); if (!sel) return;
      sel.innerHTML = '<option value="">Any version</option>' + vs.slice(0, 60).map(function (v) { return '<option>' + esc(v) + '</option>'; }).join('');
    }).catch(function () {});

    async function search() {
      var res = $('mcp-res'); res.innerHTML = '<div class="mcp-card mcp-muted">Searching...</div>';
      try {
        var facets = [['project_type:' + cfg.type], ['categories:' + $('mcp-loader').value]];
        var gv = $('mcp-gv').value; if (gv) facets.push(['versions:' + gv]);
        var url = 'https://api.modrinth.com/v2/search?limit=20&query=' + encodeURIComponent($('mcp-q').value) + '&facets=' + encodeURIComponent(JSON.stringify(facets));
        var d = await (await fetch(url)).json();
        if (!d.hits || !d.hits.length) { res.innerHTML = '<div class="mcp-card mcp-muted">Nothing found.</div>'; return; }
        res.innerHTML = d.hits.map(function (h) {
          return '<div class="mcp-card mcp-hit">' +
            (h.icon_url ? '<img src="' + esc(h.icon_url) + '" width="48" height="48" style="border-radius:10px">' : '') +
            '<div style="flex:1"><div class="mcp-t">' + esc(h.title) + '</div><div class="mcp-muted">' + esc(h.description) + '</div></div>' +
            '<span class="mcp-muted" data-st="' + esc(h.project_id) + '"></span>' +
            '<button class="mcp-btn" data-install="' + esc(h.project_id) + '">Install</button></div>';
        }).join('');
        res.querySelectorAll('[data-install]').forEach(function (b) {
          b.addEventListener('click', function () { install(b.getAttribute('data-install'), b); });
        });
      } catch (e) { res.innerHTML = '<div class="mcp-card mcp-err">Search failed: ' + esc(e.message) + '</div>'; }
    }

    async function install(pid, btn) {
      var st = document.querySelector('[data-st="' + pid + '"]'); btn.disabled = true; st.textContent = 'Installing...';
      try {
        var u = 'https://api.modrinth.com/v2/project/' + pid + '/version?loaders=' + encodeURIComponent(JSON.stringify([$('mcp-loader').value]));
        var gv = $('mcp-gv').value; if (gv) u += '&game_versions=' + encodeURIComponent(JSON.stringify([gv]));
        var vs = await (await fetch(u)).json();
        var f = vs[0] && vs[0].files && (vs[0].files.find(function (x) { return x.primary; }) || vs[0].files[0]);
        if (!f) { st.textContent = 'No compatible version'; btn.disabled = false; return; }
        await pullFile(f.url, cfg.dir, f.filename);
        st.textContent = 'Installed. Restart the server.';
        loadInstalled();
      } catch (e) { st.textContent = 'Failed: ' + e.message; btn.disabled = false; }
    }

    async function loadInstalled() {
      var box = $('mcp-inst'); if (!box) return;
      try {
        var d = await api('GET', '/files/list?directory=' + encodeURIComponent(cfg.dir));
        var items = (d.data || []).map(function (x) { return x.attributes; }).filter(function (x) { return x.is_file && /\.jar$/i.test(x.name); });
        if (!items.length) { box.innerHTML = '<span class="mcp-muted">Nothing installed yet.</span>'; return; }
        box.innerHTML = items.map(function (x) {
          return '<div class="mcp-hit" style="padding:6px 0"><div style="flex:1">' + esc(x.name) + '</div><span class="mcp-muted">' +
            (x.size / 1048576).toFixed(1) + ' MB</span><button class="mcp-btn mcp-danger" data-del="' + esc(x.name) + '">Remove</button></div>';
        }).join('');
        box.querySelectorAll('[data-del]').forEach(function (b) {
          b.addEventListener('click', async function () {
            if (!confirm('Remove ' + b.getAttribute('data-del') + '?')) return;
            try { await api('POST', '/files/delete', { root: cfg.dir, files: [b.getAttribute('data-del')] }); } catch (e) { alert(e.message); }
            loadInstalled();
          });
        });
      } catch (e) { box.innerHTML = '<span class="mcp-muted">Folder ' + cfg.dir + ' does not exist yet. It is created on the first install.</span>'; }
    }

    $('mcp-go').addEventListener('click', search);
    $('mcp-q').addEventListener('keydown', function (e) { if (e.key === 'Enter') search(); });
    loadInstalled();
  }

  /* ---------- players ---------- */
  function renderPlayers(p) {
    p.innerHTML =
      '<h2 class="mcp-h">Players</h2><div class="mcp-split">' +
      '<div class="mcp-card"><input class="mcp-in" id="mcp-pf" placeholder="Search players" style="width:100%"><div id="mcp-pl"></div></div>' +
      '<div class="mcp-card" id="mcp-pd"><span class="mcp-muted">Pick somebody from the list.</span></div></div>' +
      '<div class="mcp-muted" style="margin-top:8px">Read from usercache.json, so only players who joined before are listed. Actions are console commands, so the server must be running.</div>';
    var players = [], selected = null;

    function draw() {
      var f = ($('mcp-pf').value || '').toLowerCase();
      var list = players.filter(function (x) { return x.name.toLowerCase().indexOf(f) !== -1; });
      $('mcp-pl').innerHTML = list.length ? list.map(function (x) {
        return '<div class="mcp-hit mcp-pl' + (selected && selected.uuid === x.uuid ? ' mcp-sel' : '') + '" data-u="' + esc(x.uuid) + '">' +
          '<img src="https://mc-heads.net/avatar/' + esc(x.uuid) + '/32" width="32" height="32"><div><div class="mcp-t">' + esc(x.name) + '</div><div class="mcp-muted">' + esc(x.uuid.slice(0, 8)) + '</div></div></div>';
      }).join('') : '<div class="mcp-muted" style="margin-top:8px">No players found.</div>';
      $('mcp-pl').querySelectorAll('[data-u]').forEach(function (el) {
        el.addEventListener('click', function () {
          selected = players.find(function (x) { return x.uuid === el.getAttribute('data-u'); }); detail(); draw();
        });
      });
    }
    function detail() {
      var d = $('mcp-pd'); if (!selected) return;
      d.innerHTML = '<h3 class="mcp-t" style="font-size:1.2rem">' + esc(selected.name) + '</h3><div class="mcp-row">' +
        ['op', 'deop', 'whitelist add', 'whitelist remove', 'kick', 'ban', 'pardon'].map(function (c) {
          return '<button class="mcp-btn' + (c === 'ban' ? ' mcp-danger' : '') + '" data-c="' + c + '">' + c.replace('whitelist add', 'Whitelist').replace('whitelist remove', 'Unwhitelist').replace(/^./, function (m) { return m.toUpperCase(); }) + '</button>';
        }).join('') + '</div><div class="mcp-muted" id="mcp-pm" style="margin-top:12px"></div>';
      d.querySelectorAll('[data-c]').forEach(function (b) {
        b.addEventListener('click', async function () {
          if (!/^[A-Za-z0-9_]{1,16}$/.test(selected.name)) { $('mcp-pm').textContent = 'Unsupported player name.'; return; }
          var cmd = b.getAttribute('data-c') + ' ' + selected.name;
          try { await api('POST', '/command', { command: cmd }); $('mcp-pm').textContent = 'Sent: ' + cmd; }
          catch (e) { $('mcp-pm').textContent = 'Failed. The server must be running. (' + e.message + ')'; }
        });
      });
    }
    $('mcp-pf').addEventListener('input', draw);
    api('GET', '/files/contents?file=' + encodeURIComponent('/usercache.json'), undefined, true)
      .then(function (t) { players = JSON.parse(t); draw(); })
      .catch(function () { $('mcp-pl').innerHTML = '<div class="mcp-muted" style="margin-top:8px">No usercache.json yet. Start the server and let someone join.</div>'; });
  }

  /* ---------- version changer ---------- */
  var SOFT = {
    vanilla: {
      name: 'Vanilla',
      versions: async function () {
        var d = await (await fetch('https://piston-meta.mojang.com/mc/game/version_manifest_v2.json')).json();
        return d.versions.filter(function (v) { return v.type === 'release'; }).map(function (v) { return { id: v.id, url: v.url }; });
      },
      jar: async function (v) { var d = await (await fetch(v.url)).json(); return d.downloads.server.url; }
    },
    paper: {
      name: 'Paper',
      versions: async function () {
        var d = await (await fetch('https://api.papermc.io/v2/projects/paper')).json();
        return d.versions.slice().reverse().filter(function (v) { return /^\d+\.\d+(\.\d+)?$/.test(v); }).map(function (v) { return { id: v }; });
      },
      jar: async function (v) {
        var d = await (await fetch('https://api.papermc.io/v2/projects/paper/versions/' + v.id)).json();
        var b = d.builds[d.builds.length - 1];
        var info = await (await fetch('https://api.papermc.io/v2/projects/paper/versions/' + v.id + '/builds/' + b)).json();
        return 'https://api.papermc.io/v2/projects/paper/versions/' + v.id + '/builds/' + b + '/downloads/' + info.downloads.application.name;
      }
    },
    purpur: {
      name: 'Purpur',
      versions: async function () {
        var d = await (await fetch('https://api.purpurmc.org/v2/purpur')).json();
        return d.versions.slice().reverse().map(function (v) { return { id: v }; });
      },
      jar: async function (v) { return 'https://api.purpurmc.org/v2/purpur/' + v.id + '/latest/download'; }
    },
    fabric: {
      name: 'Fabric',
      versions: async function () {
        var d = await (await fetch('https://meta.fabricmc.net/v2/versions/game')).json();
        return d.filter(function (v) { return v.stable; }).map(function (v) { return { id: v.version }; });
      },
      jar: async function (v) {
        var l = (await (await fetch('https://meta.fabricmc.net/v2/versions/loader')).json()).find(function (x) { return x.stable; });
        var i = (await (await fetch('https://meta.fabricmc.net/v2/versions/installer')).json()).find(function (x) { return x.stable; });
        return 'https://meta.fabricmc.net/v2/versions/loader/' + v.id + '/' + l.version + '/' + i.version + '/server/jar';
      }
    }
  };

  function renderVersions(p) {
    p.innerHTML =
      '<h2 class="mcp-h">Version changer</h2><div class="mcp-card">' +
      '<div class="mcp-row"><select class="mcp-in" id="mcp-sw">' +
      Object.keys(SOFT).map(function (k) { return '<option value="' + k + '">' + SOFT[k].name + '</option>'; }).join('') +
      '</select><select class="mcp-in" id="mcp-ver"><option>Loading...</option></select>' +
      '<button class="mcp-btn" id="mcp-apply">Install</button></div>' +
      '<div class="mcp-muted" id="mcp-vm" style="margin-top:12px">Downloads the server jar to server.jar. Stop the server first and back up your world before changing versions, since going to an older version can corrupt it.</div></div>';
    var list = [];
    async function load() {
      var sel = $('mcp-ver'); sel.innerHTML = '<option>Loading...</option>';
      try {
        list = await SOFT[$('mcp-sw').value].versions();
        sel.innerHTML = list.slice(0, 80).map(function (v, i) { return '<option value="' + i + '">' + esc(v.id) + '</option>'; }).join('');
      } catch (e) { sel.innerHTML = '<option>Could not load versions</option>'; $('mcp-vm').textContent = 'Could not load the version list (' + e.message + '). The provider may have changed its API or blocked the request.'; }
    }
    $('mcp-sw').addEventListener('change', load);
    $('mcp-apply').addEventListener('click', async function () {
      var v = list[parseInt($('mcp-ver').value, 10)], s = SOFT[$('mcp-sw').value], m = $('mcp-vm');
      if (!v) return;
      var st = await serverState();
      if (st !== 'offline' && st !== 'unknown') { m.textContent = 'Stop the server first (it is ' + st + ').'; return; }
      if (!confirm('Replace server.jar with ' + s.name + ' ' + v.id + '? Back up your world first.')) return;
      m.textContent = 'Working...'; this.disabled = true;
      try {
        var url = await s.jar(v);
        try { await api('POST', '/files/delete', { root: '/', files: ['server.jar'] }); } catch (e) {}
        await pullFile(url, '/', 'server.jar');
        m.textContent = 'Done: ' + s.name + ' ' + v.id + ' saved as server.jar. Make sure the Startup tab uses server.jar, then start the server.';
      } catch (e) { m.textContent = 'Failed: ' + e.message; }
      this.disabled = false;
    });
    load();
  }

  /* ---------- boot ---------- */
  new MutationObserver(injectLinks).observe(document.documentElement, { childList: true, subtree: true });
  setInterval(function () { if (state.open && location.pathname !== state.path) closeTool(); }, 400);
  injectLinks();
})();
MCP_JS_END

cat > "$PUB/mctools.css" << 'MCP_CSS_END'
:root { --mcp-sidebar: 232px; --mcp-accent: #55c93d; }

/* More transparent glass everywhere */
div[class*="bg-neutral-"], div[class*="bg-gray-"], section[class*="bg-neutral-"], header[class*="bg-neutral-"], nav[class*="bg-neutral-"], form[class*="bg-neutral-"] {
  background-color: rgba(14, 19, 24, 0.34) !important;
  backdrop-filter: blur(16px) saturate(1.2);
  -webkit-backdrop-filter: blur(16px) saturate(1.2);
  border-color: rgba(255, 255, 255, 0.08) !important;
  box-shadow: none !important;
}
/* Top bar */
#app > div:first-child > div:first-child,
div[class*="bg-neutral-900"][class*="shadow"] {
  background-color: rgba(8, 12, 16, 0.28) !important;
  backdrop-filter: blur(18px) saturate(1.2);
  -webkit-backdrop-filter: blur(18px) saturate(1.2);
  border-bottom: 1px solid rgba(255, 255, 255, 0.08);
}
/* Sidebar */
div:has(> div > a[href$="/files"]) {
  background: rgba(8, 12, 16, 0.30) !important;
  backdrop-filter: blur(18px) saturate(1.2) !important;
  -webkit-backdrop-filter: blur(18px) saturate(1.2) !important;
}
/* Lighter overlay so the video shows */
body::before { background: rgba(4, 8, 12, 0.28) !important; }

/* Our tabs */
.mcp-tool-link { cursor: pointer; }
.mcp-tool-link.mcp-active { background: rgba(255,255,255,0.07) !important; color: var(--mcp-accent) !important; }
body.mcp-tool-open div:has(> div > a[href$="/files"]) a.active:not(.mcp-active):not(.mcp-back) {
  background: transparent !important; color: #c9d1d9 !important;
}

/* Tools panel */
#mcp-tools {
  display: none; position: fixed; top: 3.5rem; left: var(--mcp-sidebar); right: 0; bottom: 0;
  overflow: auto; padding: 24px; z-index: 15; color: #e6edf3;
  background: rgba(8, 12, 16, 0.30);
  backdrop-filter: blur(14px); -webkit-backdrop-filter: blur(14px);
}
@media (max-width: 900px) { #mcp-tools { left: 0; top: 0; z-index: 50; } }
.mcp-h { font-size: 1.5rem; font-weight: 700; margin-bottom: 14px; }
.mcp-h3 { font-size: 1.05rem; font-weight: 600; margin: 18px 0 8px; }
.mcp-card {
  background: rgba(14, 19, 24, 0.45); border: 1px solid rgba(255,255,255,0.08);
  border-radius: 14px; padding: 14px; margin-bottom: 10px;
  backdrop-filter: blur(12px); -webkit-backdrop-filter: blur(12px);
}
.mcp-t { font-weight: 600; color: #fff; }
.mcp-muted { color: #9aa4af; font-size: 0.85rem; }
.mcp-err { color: #ff8b8b; }
.mcp-row { display: flex; gap: 8px; flex-wrap: wrap; }
.mcp-hit { display: flex; align-items: center; gap: 12px; }
.mcp-split { display: grid; grid-template-columns: 300px 1fr; gap: 12px; }
@media (max-width: 800px) { .mcp-split { grid-template-columns: 1fr; } }
.mcp-in {
  flex: 1; min-width: 110px; background: rgba(0,0,0,0.35); border: 1px solid rgba(255,255,255,0.1);
  border-radius: 10px; padding: 9px 12px; color: #e6edf3; outline: none;
}
.mcp-in option { background: #14181c; color: #e6edf3; }
.mcp-btn {
  background: var(--mcp-accent); color: #0b0f12; border: 0; border-radius: 10px;
  padding: 9px 16px; font-weight: 600; cursor: pointer;
}
.mcp-btn:disabled { opacity: 0.5; cursor: default; }
.mcp-danger { background: #e5484d; color: #fff; }
.mcp-pl { padding: 8px; border-radius: 10px; cursor: pointer; margin-top: 6px; }
.mcp-pl:hover, .mcp-sel { background: rgba(255,255,255,0.08); }
MCP_CSS_END

cat > "$WRAP" << 'MCP_W_END'
<link rel="stylesheet" href="/extensions/mcpanel/mctools.css?v=2">
<script src="/extensions/mcpanel/mctools.js?v=2" defer></script>
<script>
(function () {
  var VIDEO = '/extensions/mcpanel/bg.mp4';

  function addVideo() {
    if (document.getElementById('mcp-bg')) return;
    var v = document.createElement('video');
    v.id = 'mcp-bg';
    v.src = VIDEO;
    v.autoplay = true;
    v.muted = true;
    v.loop = true;
    v.playsInline = true;
    v.setAttribute('muted', '');
    v.setAttribute('playsinline', '');
    document.body.insertBefore(v, document.body.firstChild);
    var p = v.play();
    if (p && p.catch) p.catch(function () {});
  }

  function addBack() {
    var files = document.querySelector('a[href$="/files"]');
    if (!files || !files.parentElement) return;
    var box = files.parentElement;
    if (box.querySelector('.mcp-back')) return;
    var a = document.createElement('a');
    a.className = 'mcp-back';
    a.href = '/';
    a.textContent = '\u2190 Back to servers';
    box.insertBefore(a, box.firstChild);
  }

  function run() { addVideo(); addBack(); }
  new MutationObserver(run).observe(document.documentElement, { childList: true, subtree: true });
  if (document.body) run(); else document.addEventListener('DOMContentLoaded', run);
})();
</script>
MCP_W_END

chown -R www-data:www-data "$PUB" "$WRAP"
cd "$PANEL" && php artisan view:clear
echo "Done. Hard refresh the panel with Ctrl+Shift+R."
