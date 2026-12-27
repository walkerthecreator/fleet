import "./styles.css";

/** The only place the repo URL lives — swap it once and every link follows.
    The canonical and og: URLs in index.html are the one other place a real
    deployment has to be pointed at. */
const REPO = "https://github.com/walkerthecreator/fleet";

const still = matchMedia("(prefers-reduced-motion: reduce)");

// ── links ────────────────────────────────────────────────────────────────────

for (const el of document.querySelectorAll<HTMLAnchorElement>("a[data-repo]")) {
  el.href = REPO;
}
for (const el of document.querySelectorAll<HTMLElement>("[data-repo-plain]")) {
  el.textContent = `${REPO}.git`;
}
for (const el of document.querySelectorAll<HTMLElement>("[data-copy]")) {
  el.dataset.copy = (el.dataset.copy ?? "").replace(
    /https:\/\/github\.com\/[^\s]+?\.git/,
    `${REPO}.git`,
  );
}

// ── menu bar clock ───────────────────────────────────────────────────────────

const clock = document.getElementById("clock");

function tick(): void {
  if (!clock) return;
  // The menu bar clock's own format: weekday, date, then the time.
  const now = new Date();
  const date = now.toLocaleDateString([], { weekday: "short", day: "numeric", month: "short" });
  const time = now.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
  clock.textContent = `${date} ${time}`;
}

tick();
setInterval(tick, 20_000);

// ── nav ──────────────────────────────────────────────────────────────────────

const nav = document.getElementById("nav");

// Frosted only once something scrolls underneath it. A zero-height sentinel at
// the top of the page is cheaper than a scroll listener.
if (nav) {
  const sentinel = document.createElement("div");
  sentinel.setAttribute("aria-hidden", "true");
  document.body.prepend(sentinel);
  new IntersectionObserver(([entry]) => {
    nav.classList.toggle("is-stuck", !entry.isIntersecting);
  }).observe(sentinel);
}

// The skip link lands on <main>, which needs focus moved to it explicitly —
// an href alone scrolls without changing where the next Tab goes.
document.querySelector<HTMLAnchorElement>(".skip")?.addEventListener("click", () => {
  document.getElementById("main")?.focus();
});

// ── entrances ────────────────────────────────────────────────────────────────

const seen = new Map<Element, number>();

const revealer = new IntersectionObserver(
  (entries) => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      // Stagger within a section, so a block arrives as one gesture.
      const section = entry.target.closest("section") ?? document.body;
      const n = seen.get(section) ?? 0;
      seen.set(section, n + 1);
      (entry.target as HTMLElement).style.setProperty("--d", `${Math.min(n, 5) * 0.06}s`);
      entry.target.classList.add("in");
      revealer.unobserve(entry.target);
    }
  },
  { rootMargin: "0px 0px -6% 0px", threshold: 0.05 },
);

for (const el of document.querySelectorAll(".reveal")) revealer.observe(el);

// ── the dropdown ─────────────────────────────────────────────────────────────

type State = "waiting" | "working" | "idle";

const ORDER: State[] = ["waiting", "working", "idle"];

const panel = document.getElementById("panel");
const list = document.getElementById("p-list");
const headline = document.getElementById("p-headline");
const detail = document.getElementById("p-detail");
const barItem = document.getElementById("mb-fleet");
const barCount = document.getElementById("mb-count");

const sections = list ? [...list.querySelectorAll<HTMLElement>(".p-sec")] : [];
const rows = list ? [...list.querySelectorAll<HTMLElement>(".p-row")] : [];
const stateOf = (row: HTMLElement): State => row.dataset.state as State;

/** Fades in what just changed, so it is noticed but not shouted. */
function fadeIn(el: Element | null): void {
  if (still.matches) return;
  el?.animate(
    [{ opacity: 0, transform: "translateY(3px)" }, { opacity: 1, transform: "none" }],
    { duration: 320, easing: "cubic-bezier(0.16, 1, 0.3, 1)" },
  );
}

/** The same summary the app's header and menu bar item derive (FleetSummary). */
function summarise(): void {
  const count = (s: State) => rows.filter((r) => stateOf(r) === s).length;
  const waiting = count("waiting");
  const working = count("working");

  const parts: string[] = [];
  if (waiting > 0) parts.push(waiting === 1 ? "1 needs you" : `${waiting} need you`);
  if (working > 0) parts.push(`${working} working`);
  const text = parts.join(", ") || "Nothing needs you";

  if (headline) headline.textContent = rows.length === 1 ? "1 Agent" : `${rows.length} Agents`;
  if (detail && detail.textContent !== text) {
    detail.textContent = text;
    fadeIn(detail);
  }

  if (barCount) barCount.textContent = String(rows.length);
  barItem?.classList.toggle("has-dot", waiting > 0);
}

/** Puts every row in its state's card, newest first, the way the app sorts, and
    animates each from where it was to where it lands. `moved` is the row that
    changed card, so it travels above the others. */
function layout(moved: HTMLElement): void {
  if (!list) return;
  const top = (el: Element) => el.getBoundingClientRect().top;
  const cardOf = (section: HTMLElement) => section.querySelector<HTMLElement>(".p-card");

  const rowTops = new Map(rows.map((r) => [r, top(r)]));
  const sectionTops = new Map(sections.map((s) => [s, top(s)]));
  const cardHeights = new Map(sections.map((s) => [s, cardOf(s)?.offsetHeight ?? 0]));

  for (const state of ORDER) {
    const section = list.querySelector<HTMLElement>(`[data-sec="${state}"]`);
    if (!section) continue;
    const members = rows
      .filter((r) => stateOf(r) === state)
      .sort((a, b) => Number(a.dataset.rank) - Number(b.dataset.rank));
    section.hidden = members.length === 0;
    const n = section.querySelector(".n");
    if (n) n.textContent = String(members.length);
    cardOf(section)?.append(...members);
  }

  if (still.matches) return;
  const timing = { duration: 640, easing: "cubic-bezier(0.2, 0.9, 0.2, 1)" };

  // Measure everything before animating anything: a section in motion would
  // carry its rows with it and throw their positions off.
  const sectionShift = new Map(sections.map((s) => [s, (sectionTops.get(s) ?? 0) - top(s)]));
  const rowShift = new Map(
    rows.map((r) => {
      const section = r.closest<HTMLElement>(".p-sec");
      return [r, (rowTops.get(r) ?? 0) - top(r) - ((section && sectionShift.get(section)) ?? 0)];
    }),
  );

  for (const [section, dy] of sectionShift) {
    if (Math.abs(dy) >= 1) {
      section.animate([{ transform: `translateY(${dy}px)` }, { transform: "none" }], timing);
    }
    const card = cardOf(section);
    const from = cardHeights.get(section) ?? 0;
    if (card && from !== card.offsetHeight) {
      card.animate([{ height: `${from}px` }, { height: `${card.offsetHeight}px` }], {
        ...timing,
        pseudoElement: "::before",
      });
    }
  }

  for (const [row, dy] of rowShift) {
    if (Math.abs(dy) < 1) continue;
    const from: Keyframe = { transform: `translateY(${dy}px)` };
    const to: Keyframe = { transform: "none" };
    if (row !== moved) {
      row.animate([from, to], timing);
      continue;
    }
    // Lifted while it travels, and set down by the time it arrives.
    from.boxShadow = "0 8px 20px -4px rgba(0, 0, 0, 0.28)";
    to.boxShadow = "0 8px 20px -4px rgba(0, 0, 0, 0)";
    const section = row.closest(".p-sec");
    row.classList.add("is-moving");
    section?.classList.add("has-moving");
    const slide = row.animate([from, to], timing);
    slide.onfinish = slide.oncancel = () => {
      row.classList.remove("is-moving");
      section?.classList.remove("has-moving");
    };
  }
}

/** The one row that changes: what it says and shows in each state. */
const FLIP = {
  waiting: {
    detail: '<span class="p-why">Blocked</span> · Claude Code',
    trail: '<span class="p-open">Open</span>',
  },
  working: {
    detail: "Claude Code in background · web-app",
    trail: '<svg class="p-spin"><use href="#g-spinner" /></svg>',
  },
};

function setState(row: HTMLElement, state: keyof typeof FLIP): void {
  row.dataset.state = state;
  const sub = row.querySelector(".p-sub");
  const trail = row.querySelector(".p-trail");
  if (sub) sub.innerHTML = FLIP[state].detail;
  if (trail) trail.innerHTML = FLIP[state].trail;
  fadeIn(sub);
  fadeIn(trail);
  layout(row);
  summarise();
}

// One background session blocks, moves itself up into "Needs you", and is
// answered: the whole point of the app, played out where it can be watched.
// It runs only while the panel is on screen and the tab is visible.
const flip = rows.find((r) => r.dataset.flip !== undefined);

if (panel && flip && !still.matches) {
  let timer: number | undefined;
  let onScreen = false;

  const stop = (): void => {
    clearTimeout(timer);
    timer = undefined;
    if (stateOf(flip) !== "working") setState(flip, "working");
  };

  const cycle = (): void => {
    setState(flip, "waiting");
    timer = window.setTimeout(() => {
      setState(flip, "working");
      timer = window.setTimeout(cycle, 4200);
    }, 6400);
  };

  const start = (): void => {
    if (timer === undefined && onScreen && !document.hidden) {
      timer = window.setTimeout(cycle, 2200);
    }
  };

  new IntersectionObserver(
    ([entry]) => {
      onScreen = entry.isIntersecting;
      if (onScreen) start();
      else stop();
    },
    { threshold: 0.5 },
  ).observe(panel);

  document.addEventListener("visibilitychange", () => (document.hidden ? stop() : start()));
}

// ── copy ─────────────────────────────────────────────────────────────────────

for (const block of document.querySelectorAll<HTMLElement>("[data-copy]")) {
  const button = block.querySelector<HTMLButtonElement>(".copy");
  const label = button?.querySelector(".copy-label");
  const icon = button?.querySelector(".copy-ico use");
  if (!button || !label) continue;

  let reset: number | undefined;
  const settle = (text: string, glyph: string): void => {
    label.textContent = text;
    icon?.setAttribute("href", glyph);
    clearTimeout(reset);
    reset = window.setTimeout(() => {
      label.textContent = "Copy";
      icon?.setAttribute("href", "#g-copy");
      button.classList.remove("is-done");
    }, 1800);
  };

  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(block.dataset.copy ?? "");
      button.classList.add("is-done");
      settle("Copied", "#g-done");
    } catch {
      // Clipboard can be blocked outright; select the commands so they are
      // still one keystroke away rather than pretending the copy worked.
      const code = block.querySelector("code");
      if (code) {
        const range = document.createRange();
        range.selectNodeContents(code);
        getSelection()?.removeAllRanges();
        getSelection()?.addRange(range);
      }
      settle("Press ⌘C", "#g-copy");
    }
  });
}

// ── ask your agent ───────────────────────────────────────────────────────────

// The message has the agent read the script before running it.
const ASK =
  `Install fleet on this Mac. It is the menu bar app from ${REPO}. ` +
  "Read https://fleet.nitinjaswal.space/install.sh first, tell me what it does, then run it.";

const ask = document.getElementById("ask");
const go = ask?.querySelector<HTMLButtonElement>(".ask-go");
const pick = ask?.querySelector<HTMLButtonElement>(".ask-pick");
const menu = ask?.querySelector<HTMLElement>(".ask-menu");
const askIcon = go?.querySelector<HTMLImageElement>(".ask-ico");
const askLabel = go?.querySelector(".ask-label");

if (ask && go && pick && menu && askIcon && askLabel) {
  const items = [...menu.querySelectorAll<HTMLButtonElement>("[data-run]")];
  let agent = items[0];
  let reset: number | undefined;

  const rest = (): void => {
    clearTimeout(reset);
    askLabel.textContent = `Ask ${agent.dataset.name} to install`;
  };

  const open = (): void => {
    menu.hidden = false;
    pick.setAttribute("aria-expanded", "true");
    agent.focus();
  };
  const close = (refocus: boolean): void => {
    if (menu.hidden) return;
    menu.hidden = true;
    pick.setAttribute("aria-expanded", "false");
    if (refocus) pick.focus();
  };

  pick.addEventListener("click", () => (menu.hidden ? open() : close(true)));

  for (const item of items) {
    item.addEventListener("click", () => {
      agent = item;
      for (const other of items) other.setAttribute("aria-checked", String(other === item));
      askIcon.src = item.querySelector("img")?.src ?? askIcon.src;
      rest();
      close(true);
    });
  }

  menu.addEventListener("keydown", (event) => {
    const at = items.indexOf(document.activeElement as HTMLButtonElement);
    const step = { ArrowDown: 1, ArrowUp: -1 }[event.key];
    if (step) {
      event.preventDefault();
      items[(at + step + items.length) % items.length].focus();
    } else if (event.key === "Escape") {
      close(true);
    } else if (event.key === "Tab") {
      close(false);
    }
  });
  document.addEventListener("pointerdown", (event) => {
    if (!ask.contains(event.target as Node)) close(false);
  });

  go.addEventListener("click", async () => {
    const line = `${agent.dataset.run} "${ASK}"`;
    try {
      await navigator.clipboard.writeText(line);
      askLabel.textContent = "Copied. Paste in Terminal";
      clearTimeout(reset);
      reset = window.setTimeout(rest, 2600);
    } catch {
      // Copying can be blocked. Show the line instead, already selected.
      window.prompt("Copy this and paste it in Terminal:", line);
    }
  });
}
