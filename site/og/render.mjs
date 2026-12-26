// Renders og/og.html to public/og.png at 1200×630, the size every link-preview
// card is cropped from. Headless Chrome is the only dependency, and it is
// already on the machine — a screenshot toolchain would be more to install and
// keep working than this page is worth.
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, rmSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const out = resolve(here, "../public/og.png");
const page = resolve(here, "og.html");

const CANDIDATES = [
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  "/Applications/Chromium.app/Contents/MacOS/Chromium",
  "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
  "/usr/bin/google-chrome",
  "/usr/bin/chromium",
];

const chrome = CANDIDATES.find((p) => existsSync(p));
if (!chrome) {
  console.error("No Chrome found. Looked in:\n  " + CANDIDATES.join("\n  "));
  process.exit(1);
}

mkdirSync(dirname(out), { recursive: true });
rmSync(out, { force: true });

try {
  execFileSync(
    chrome,
    [
      "--headless",
      "--disable-gpu",
      "--hide-scrollbars",
      "--force-color-profile=srgb",
      "--window-size=1200,630",
      // The card is designed dark; do not let the machine's appearance decide.
      "--blink-settings=preferredColorScheme=0",
      // Webfonts come off the network, so give them time to land before the shot.
      "--virtual-time-budget=6000",
      `--screenshot=${out}`,
      `file://${page}`,
    ],
    // Headless Chrome sometimes writes the file and then never exits.
    { stdio: ["ignore", "ignore", "pipe"], timeout: 30_000 },
  );
} catch (error) {
  if (!existsSync(out)) throw error;
}

if (!existsSync(out)) {
  console.error("Chrome exited without writing an image.");
  process.exit(1);
}

console.log(`wrote ${out}`);
