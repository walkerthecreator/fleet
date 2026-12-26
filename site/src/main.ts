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

const navLinks = new Map<string, HTMLAnchorElement>();
for (const el of document.querySelectorAll<HTMLAnchorElement>(".nav-links a[href^='#']")) {
  navLinks.set(el.hash.slice(1), el);
}

const targets = [...navLinks.keys()]
  .map((id) => document.getElementById(id))
  .filter((el): el is HTMLElement => el !== null);

if (targets.length > 0) {
  // Sections are taller than the viewport, so "visible" is not the question:
  // the one crossing a band just under the nav is.
  const visible = new Set<string>();
  const spy = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) visible.add(entry.target.id);
        else visible.delete(entry.target.id);
      }
      const current = targets.map((t) => t.id).find((id) => visible.has(id));
      for (const [id, link] of navLinks) {
        if (id === current) link.setAttribute("aria-current", "true");
        else link.removeAttribute("aria-current");
      }
    },
    { rootMargin: "-25% 0px -60% 0px" },
  );
  for (const target of targets) spy.observe(target);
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

type State = "waiting" | "working" | "idle" | "unknown";

const ORDER: State[] = ["waiting", "working", "idle", "unknown"];
const GLYPH: Record<State, string> = {
  waiting: "#g-alert",
  working: "#g-loader",
  idle: "#g-check",
  unknown: "#g-dashed",
};

const panel = document.getElementById("panel");
const list = document.getElementById("p-list");
const headline = document.getElementById("p-headline");
const breakdown = document.getElementById("p-breakdown");
const headTile = document.getElementById("p-tile");
const barItem = document.getElementById("mb-fleet");
const barCount = document.getElementById("mb-count");

const rows = list ? [...list.querySelectorAll<HTMLElement>(".p-row")] : [];
const stateOf = (row: HTMLElement): State => (row.dataset.state as State) ?? "unknown";

/** Swaps text and fades the new words in, so a change is noticed but not
    shouted. */
function setText(el: HTMLElement | null, text: string): void {
  if (!el || el.textContent === text) return;
  el.textContent = text;
  if (!still.matches) {
    el.animate(
      [{ opacity: 0, transform: "translateY(3px)" }, { opacity: 1, transform: "none" }],
      { duration: 320, easing: "cubic-bezier(0.16, 1, 0.3, 1)" },
    );
  }
}

/** The same summary the app's header and menu bar item derive (FleetSummary). */
function summarise(): void {
  const count = (s: State) => rows.filter((r) => stateOf(r) === s).length;
  const waiting = count("waiting");

  const rest = (["working", "idle", "unknown"] as State[])
    .map((s) => [count(s), s === "unknown" ? "other" : s] as const)
    .filter(([n]) => n > 0)
    .map(([n, label]) => `${n} ${label}`)
    .join(" · ");

  setText(headline, waiting === 0 ? "All clear" : waiting === 1 ? "1 session needs you" : `${waiting} sessions need you`);
  setText(breakdown, rest);

  const top: State = waiting > 0 ? "waiting" : count("working") > 0 ? "working" : "idle";
  if (headTile && headTile.dataset.state !== top) {
    headTile.dataset.state = top;
    headTile.querySelector("use")?.setAttribute("href", GLYPH[top]);
  }

  if (barCount && barCount.textContent !== String(waiting)) {
    barCount.textContent = String(waiting);
    // Restart the bump rather than letting a running one swallow the change.
    barItem?.classList.remove("is-bumping");
    void barItem?.offsetWidth;
    barItem?.classList.add("is-bumping");
  }
}

/** Puts every row in its state's section, newest first, the way the app sorts,
    and animates each from where it was to where it lands. */
function layout(): void {
  if (!list) return;
  const before = new Map(rows.map((r) => [r, r.getBoundingClientRect().top]));

  for (const state of ORDER) {
    const section = list.querySelector<HTMLElement>(`[data-sec="${state}"]`);
    if (!section) continue;
    const members = rows
      .filter((r) => stateOf(r) === state)
      .sort((a, b) => Number(a.dataset.rank) - Number(b.dataset.rank));
    section.hidden = members.length === 0;
    const n = section.querySelector(".n");
    if (n) n.textContent = String(members.length);
    section.querySelector(".p-rows")?.append(...members);
  }

  if (still.matches) return;
  for (const row of rows) {
    const dy = (before.get(row) ?? 0) - row.getBoundingClientRect().top;
    if (Math.abs(dy) < 1) continue;
    row.animate([{ transform: `translateY(${dy}px)` }, { transform: "none" }], {
      duration: 640,
      easing: "cubic-bezier(0.2, 0.9, 0.2, 1)",
    });
  }
}

function setState(row: HTMLElement, state: State, status: string): void {
  row.dataset.state = state;
  row.querySelector(".tile use")?.setAttribute("href", GLYPH[state]);
  setText(row.querySelector<HTMLElement>(".p-status"), status);
  layout();
  summarise();
}

// One background session blocks, moves itself up into "Needs you", and is
// answered: the whole point of the app, played out where it can be watched.
// It runs only while the panel is on screen and the tab is visible.
const flip = rows.find((r) => r.dataset.flip !== undefined);

if (panel && flip && !still.matches) {
  const busy = flip.dataset.busy ?? "busy";
  const blocked = flip.dataset.blocked ?? "blocked";
  let timer: number | undefined;
  let onScreen = false;

  const stop = (): void => {
    clearTimeout(timer);
    timer = undefined;
    if (stateOf(flip) !== "working") setState(flip, "working", busy);
  };

  const cycle = (): void => {
    setState(flip, "waiting", blocked);
    timer = window.setTimeout(() => {
      setState(flip, "working", busy);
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
