import "./styles.css";

/** The only place the repo URL lives — swap it once and every link follows.
    The canonical and og: URLs in index.html are the one other place a real
    deployment has to be pointed at. */
const REPO = "https://github.com/walkerthecreator/fleet";

// ── links ────────────────────────────────────────────────────────────────────

for (const el of document.querySelectorAll<HTMLAnchorElement>("a[data-repo]")) {
  el.href = REPO;
}
for (const el of document.querySelectorAll<HTMLElement>("[data-repo-plain]")) {
  el.textContent = `${REPO}.git`;
}
for (const el of document.querySelectorAll<HTMLElement>(".code[data-copy]")) {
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

// ── entrances ────────────────────────────────────────────────────────────────

const still = matchMedia("(prefers-reduced-motion: reduce)");

const reveals = document.querySelectorAll<HTMLElement>(".reveal");
const seen = new Map<Element, number>();

const revealer = new IntersectionObserver(
  (entries) => {
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      // Stagger within a section, so a block arrives as one gesture.
      const section = entry.target.closest("section") ?? document.body;
      const n = seen.get(section) ?? 0;
      seen.set(section, n + 1);
      (entry.target as HTMLElement).style.setProperty("--d", `${Math.min(n, 5) * 0.07}s`);
      entry.target.classList.add("in");
      revealer.unobserve(entry.target);
    }
  },
  { rootMargin: "0px 0px -8% 0px", threshold: 0.05 },
);

for (const el of reveals) revealer.observe(el);

// ── nav ──────────────────────────────────────────────────────────────────────

const navLinks = new Map<string, HTMLAnchorElement>();
for (const el of document.querySelectorAll<HTMLAnchorElement>(".nav-links a[href^='#']")) {
  navLinks.set(el.hash.slice(1), el);
}

const targets = [...navLinks.keys()]
  .map((id) => document.getElementById(id))
  .filter((el): el is HTMLElement => el !== null);

if (targets.length > 0) {
  // Sections are taller than the viewport, so "visible" is not the question —
  // the one whose top last crossed the nav is.
  const visible = new Set<string>();

  const spy = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) visible.add(entry.target.id);
        else visible.delete(entry.target.id);
      }
      const current = targets.map((t) => t.id).filter((id) => visible.has(id))[0];
      for (const [id, link] of navLinks) {
        link.classList.toggle("is-here", id === current);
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
  document.getElementById("top")?.focus();
});

// ── the dropdown ─────────────────────────────────────────────────────────────

type State = "waiting" | "working" | "idle" | "unknown";

const RANK: Record<State, number> = { waiting: 0, working: 1, idle: 2, unknown: 3 };
const GLYPH: Record<State, string> = {
  waiting: "#g-alert",
  working: "#g-loader",
  idle: "#g-check",
  unknown: "#g-dashed",
};

const list = document.getElementById("rows");
const summary = document.getElementById("summary");
const badgeCount = document.getElementById("bar-count");
const badge = document.getElementById("bar-badge");
const rows = list ? Array.from(list.querySelectorAll<HTMLElement>(".row")) : [];

const stateOf = (row: HTMLElement): State => (row.dataset.state as State) ?? "unknown";

/** Blocked first, then original order — the same rule the app sorts by. */
function displayOrder(): HTMLElement[] {
  return rows
    .map((el, i) => ({ el, i }))
    .sort((a, b) => RANK[stateOf(a.el)] - RANK[stateOf(b.el)] || a.i - b.i)
    .map((x) => x.el);
}

let step = 0;

/** Row pitch has to be read from the flow layout: once rows are absolute they
    all share a static position, so there is nothing left to measure. */
function measure(): void {
  if (!list || rows.length === 0) return;
  list.classList.remove("is-live");
  list.style.height = "";
  const height = list.getBoundingClientRect().height;
  step = rows.length > 1 ? rows[1].offsetTop - rows[0].offsetTop : rows[0].offsetHeight;
  list.style.height = `${height}px`;
  list.classList.add("is-live");
  place();
}

function place(): void {
  displayOrder().forEach((row, i) => row.style.setProperty("--y", `${i * step}px`));
}

function countUp(): void {
  const waiting = rows.filter((r) => stateOf(r) === "waiting").length;
  const working = rows.filter((r) => stateOf(r) === "working").length;

  const parts: string[] = [];
  if (waiting > 0) parts.push(`${waiting} waiting`);
  if (working > 0) parts.push(`${working} working`);
  if (parts.length === 0) parts.push(`${rows.length} idle`);
  if (summary) summary.textContent = parts.join(" \u00b7 ");

  if (badgeCount && badgeCount.textContent !== String(waiting)) {
    badgeCount.textContent = String(waiting);
    // Restart the bump rather than letting a running one swallow the change.
    badge?.classList.remove("is-bumping");
    void badge?.offsetWidth;
    badge?.classList.add("is-bumping");
  }
}

function setState(row: HTMLElement, state: State, status: string): void {
  row.dataset.state = state;
  row.querySelector("use")?.setAttribute("href", GLYPH[state]);
  const label = row.querySelector(".r-status");
  if (label) label.textContent = status;
  countUp();
  place();
}

if (list && rows.length > 0) {
  measure();

  let frame = 0;
  addEventListener("resize", () => {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(measure);
  });

  // One background session blocks, sorts itself to the top, and is answered —
  // the whole point of the app, played out where it can be watched. Runs only
  // while the panel is actually on screen.
  const flip = rows.find((r) => r.dataset.flip !== undefined);
  if (flip && !still.matches) {
    const busy = flip.dataset.busy ?? "busy";
    const blocked = flip.dataset.blocked ?? "blocked";
    let timer: number | undefined;

    const cycle = (): void => {
      setState(flip, "waiting", blocked);
      timer = setTimeout(() => {
        setState(flip, "working", busy);
        timer = setTimeout(cycle, 4200);
      }, 6600);
    };

    new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting && timer === undefined) {
          timer = setTimeout(cycle, 2600);
        } else if (!entry.isIntersecting && timer !== undefined) {
          clearTimeout(timer);
          timer = undefined;
          setState(flip, "working", busy);
        }
      },
      { threshold: 0.4 },
    ).observe(list);
  }
}

// ── copy ─────────────────────────────────────────────────────────────────────

for (const block of document.querySelectorAll<HTMLElement>(".code[data-copy]")) {
  const button = block.querySelector<HTMLButtonElement>(".copy");
  const label = button?.querySelector(".copy-label");
  if (!button || !label) continue;

  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(block.dataset.copy ?? "");
      label.textContent = "Copied";
      button.classList.add("is-done");
      setTimeout(() => {
        label.textContent = "Copy";
        button.classList.remove("is-done");
      }, 1800);
    } catch {
      // Clipboard can be blocked outright; select the text so it is still
      // one keystroke away rather than pretending the copy worked.
      const range = document.createRange();
      range.selectNodeContents(block);
      const selection = getSelection();
      selection?.removeAllRanges();
      selection?.addRange(range);
      label.textContent = "Press ⌘C";
    }
  });
}
