// The bar of hidden icons under the chevron (`hide.reveal_as` "panel"): a small window of its own.
// A click opens the icon's own menu and closes the bar; the menu bar stays as it is.
(() => {
  const root = document.getElementById("panel");
  const call = async (cmd, args) => {
    try { return await window.__TAURI__.core.invoke("rpc", { cmd, args: args || null }); } catch (e) { return { __error: String(e) }; }
  };
  const native = (name, args) => { try { return window.__TAURI__.core.invoke(name, args).catch(() => {}); } catch (_) { return null; } };
  const close = () => native("close_window");

  // The theme picked in Settings › Appearance. A light or dark theme draws the window that way.
  const pref = (k) => { try { return localStorage.getItem("bw-" + k) || ""; } catch (_) { return ""; } };
  const theme = pref("theme") || "system";
  if (theme !== "system") document.documentElement.dataset.theme = theme;
  // A custom theme's colours, then the accent, as the dashboard lays them on (`applyTheme` in app.js).
  let custom = {};
  try { custom = JSON.parse(pref("customtheme") || "{}") || {}; } catch (_) { /* a broken custom theme is ignored */ }
  for (const [k, v] of Object.entries(custom)) {
    if (/^--[a-z0-9-]{1,40}$/.test(k) && typeof v === "string" && v.length < 200 && !/[;{}<>]/.test(v)) document.documentElement.style.setProperty(k, v);
  }
  if (/^#[0-9a-f]{6}$/i.test(pref("accent"))) document.documentElement.style.setProperty("--accent", pref("accent"));
  // "schedule": dark from one time of day until the other.
  const scheduled = () => {
    const minutes = (t) => { const m = /^(\d{1,2}):(\d\d)$/.exec(t); return m && m[1] < 24 && m[2] < 60 ? m[1] * 60 + +m[2] : null; };
    const from = minutes(pref("schedule-dark") || "20:00"), to = minutes(pref("schedule-light") || "07:00");
    if (from == null || to == null || from === to) return "light";
    const now = new Date(), m = now.getHours() * 60 + now.getMinutes();
    return (from < to ? m >= from && m < to : m >= from || m < to) ? "dark" : "light";
  };
  const looks = pref("appearance") === "schedule" ? scheduled() : pref("appearance");
  if (looks === "light" || looks === "dark") {
    document.documentElement.style.colorScheme = looks;
    native("set_theme", { mode: looks });
  }

  // Items of macOS have no picture of their own: the shapes the settings list uses for them.
  const SYS = {
    0: '<path d="M7.2 7h7.6c4.3 0 4.7.4 4.7 4.7v.6c0 4.3-.4 4.7-4.7 4.7H7.2c-4.3 0-4.7-.4-4.7-4.7v-.6c0-4.3.4-4.7 4.7-4.7z"/><path d="M22 10.4v3.2M6 10.5v3"/>',
    1: '<path d="M7 7.5l10 9-5 4.2V3.3L17 7.5l-10 9"/>',
    2: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5.2l3.2 1.9"/>',
    3: '<circle cx="12" cy="12" r="4"/><path d="M12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4"/>',
    4: '<path d="M6.8 6h10.4c3.9 0 4.3.4 4.3 4.3v3.4c0 3.9-.4 4.3-4.3 4.3H6.8c-3.9 0-4.3-.4-4.3-4.3v-3.4C2.5 6.4 2.9 6 6.8 6z"/><path d="M6 10h.01M10 10h.01M14 10h.01M18 10h.01M8 14h8"/>',
    5: '<path d="M9 17.5V5.5l11-2v12"/><circle cx="6.5" cy="17.5" r="2.5"/><circle cx="17.5" cy="15.5" r="2.5"/>',
    6: '<path d="M2.6 9.2a14 14 0 0 1 18.8 0M5.7 12.6a9.4 9.4 0 0 1 12.6 0M8.9 16a4.8 4.8 0 0 1 6.2 0"/><circle cx="12" cy="19.2" r="1.1"/>',
    7: '<path d="M7.4 5h9.2c2.6 0 2.9.3 2.9 2.9v4.7c0 2.6-.3 2.9-2.9 2.9H7.4c-2.6 0-2.9-.3-2.9-2.9V7.9C4.5 5.3 4.8 5 7.4 5z"/><path d="M2.5 19h19"/>',
    8: '<path d="M4 6h7M17 6h3M4 12h3M13 12h7M4 18h9M19 18h1"/><circle cx="14" cy="6" r="2.2"/><circle cx="10" cy="12" r="2.2"/><circle cx="16" cy="18" r="2.2"/>',
  };

  const el = (tag, cls, text) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  };
  const picture = (item) => {
    if (item.icon) { const img = el("img"); img.alt = ""; img.src = item.icon; return img; }
    const sys = /^sys:(\d)$/.exec(item.id);
    const box = el("span", sys && SYS[sys[1]] ? "pic sys" : "pic");
    // Only the fixed shapes above are written as markup; names are set as text.
    if (sys && SYS[sys[1]]) box.innerHTML = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">${SYS[sys[1]]}</svg>`;
    else box.textContent = Array.from(item.name)[0] || "?";
    box.setAttribute("aria-hidden", "true");
    return box;
  };

  // What you open most comes first, counted with the finder's picks (`iconUses` in app.js).
  const uses = () => { try { const u = JSON.parse(pref("icon-uses") || "{}"); return u && typeof u === "object" ? u : {}; } catch (_) { return {}; } };
  const countUse = (id) => {
    const u = uses(); u[id] = (Number(u[id]) || 0) + 1;
    // Halved now and then, so an icon you used a lot last year does not stay on top.
    if (Math.max(...Object.values(u)) > 50) Object.keys(u).forEach((k) => { u[k] = Math.floor(u[k] / 2); if (!u[k]) delete u[k]; });
    try { localStorage.setItem("bw-icon-uses", JSON.stringify(u)); } catch (_) { /* private mode */ }
  };
  const mostUsedFirst = (items) => { const u = uses(); return items.slice().sort((a, b) => (Number(u[b.id]) || 0) - (Number(u[a.id]) || 0)); };

  // One click, one action: a second one before the window is gone does nothing.
  let used = false;
  const act = async (cmd, args) => {
    if (used) return;
    used = true;
    if (cmd === "hidden_open") countUse(args.id);
    await call(cmd, args);
    close();
  };
  const button = (item) => {
    const b = el("button", "item");
    b.type = "button";
    b.title = item.name;
    b.append(picture(item), el("span", "name", item.name));
    b.addEventListener("click", () => act("hidden_open", { id: item.id, right: false }));
    b.addEventListener("contextmenu", (e) => { e.preventDefault(); act("hidden_open", { id: item.id, right: true }); });
    return b;
  };
  const row = (items) => { const r = el("div", "row"); r.append(...items.map(button)); return r; };
  const action = (label, run) => { const b = el("button", null, label); b.type = "button"; b.addEventListener("click", run); return b; };

  // Typing narrows the icons to the names that hold those letters; Return opens the first one.
  let typed = "";
  const shown = () => Array.from(root.querySelectorAll("button")).filter((b) => !b.hidden);
  const find = (text) => {
    typed = text;
    const want = text.toLowerCase();
    const items = Array.from(root.querySelectorAll(".item"));
    items.forEach((b) => { b.hidden = !b.title.toLowerCase().includes(want); });
    const note = root.querySelector(".typed");
    if (note) note.textContent = !text ? "" : items.some((b) => !b.hidden) ? `Find: ${text}` : `Nothing has “${text}”`;
    const first = items.find((b) => !b.hidden);
    if (first) first.focus();
    else if (document.activeElement) document.activeElement.blur();
  };

  const draw = (answer) => {
    const items = (answer && answer.items) || [];
    const usual = mostUsedFirst(items.filter((i) => !i.always)), always = mostUsedFirst(items.filter((i) => i.always));
    const parts = [];
    if (answer && answer.__error) parts.push(el("p", "empty", "The hidden icons could not be read"));
    else if (!items.length) parts.push(el("p", "empty", "No hidden icon is running"));
    if (usual.length) parts.push(row(usual));
    if (always.length) parts.push(el("div", "sep"), el("p", "head", "Always Hidden"), row(always));
    const foot = el("div", "foot");
    const note = el("p", "typed");
    note.setAttribute("aria-live", "polite");
    foot.append(
      note,
      action("Show on menu bar", () => act("hide_mode", { mode: "revealed" })),
      action("Settings…", () => act("open_settings", { section: "hide" })),
    );
    parts.push(el("div", "sep"), foot);
    root.replaceChildren(...parts);
  };

  // Arrows move along the icons; Escape clears what was typed, then closes. Return presses the focused button.
  addEventListener("keydown", (e) => {
    if (e.key === "Escape") { e.preventDefault(); if (typed) find(""); else close(); return; }
    if (e.key === "Backspace" && typed) { e.preventDefault(); find(typed.slice(0, -1)); return; }
    // Space starts no search: on its own it presses the focused button.
    if (e.key.length === 1 && !e.metaKey && !e.ctrlKey && !e.altKey && (typed || e.key !== " ")) {
      e.preventDefault();
      find(typed + e.key);
      return;
    }
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
    if (!step) return;
    e.preventDefault();
    const all = shown();
    const i = all.indexOf(document.activeElement);
    const next = i < 0 ? (step > 0 ? 0 : all.length - 1) : (i + step + all.length) % all.length;
    if (all[next]) all[next].focus();
  });

  (async () => {
    draw(await call("hidden_list"));
    // Started while the pointer was only on its way to the chevron: wait for the click, then read again.
    if (window.__WARM) {
      if ((await call("panel_wait")) !== true) return close();
      draw(await call("hidden_list"));
    }
    // The window takes the size of what was drawn, then shows.
    const box = root.getBoundingClientRect();
    native("panel_ready", { width: box.width, height: box.height });
  })();
})();
