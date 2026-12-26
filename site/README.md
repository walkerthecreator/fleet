# site

The landing page for fleet — one static page, no framework.

```sh
pnpm install
pnpm dev       # http://localhost:5173
pnpm build     # → dist/, ~6 kB of JS
pnpm preview
pnpm og        # re-render public/og.png
```

Vite with plain TypeScript and CSS. There is no router, no data fetching and no
server, so Next would only add a React runtime and a build server to a page that
needs neither.

Before deploying, point `REPO` in `src/main.ts` at the real repository — every
GitHub link and the clone command in the install block read from it. The
`canonical`, `og:url` and `og:image` URLs in `index.html` are the one other
place that has to be pointed at the real host: crawlers read them out of the
served HTML, so they cannot be filled in by script the way the links are.

`public/og.png` is the link preview, and `pnpm og` regenerates it by
screenshotting `og/og.html` in headless Chrome at 1200×630. That page carries
the same panel markup and stylesheet as the hero, so a card in
Slack or on a timeline shows the app as the page shows it.

The dropdown in the hero is drawn, not screenshotted. Every size in its CSS is
the app's own point value (from `Theme.swift`, `SessionListView.swift` and
`SessionRow.swift`) multiplied by one `--pt` variable, and the `--app-*` colours
are the app's `Palette`, so it can be scaled as a whole without drifting from
the real thing. Change one and the other has to follow by hand. On its rows,
Herdr and T3 Code show their own icons (`public/icons`, exported from the
installed apps); Terminal's is a stand-in drawn for this page.
It follows the visitor's light or dark appearance, as the app does.
It is animated because the one thing a screenshot cannot show is what the app
is for: a session blocking and moving itself up into "Needs you". The loop runs
only while the panel is on screen and the tab is visible, and not at all under
reduced motion.

Type is Mona Sans (its width axis narrowed for headings) and Geist Mono; the
drawn app uses the Mac's system font, as the real one does.

To check a narrow layout, headless Chrome will not shrink a window below about
500px, so screenshot a page that frames the site in a 390px or 320px iframe.

Entrances are gated on a `js` class that an inline script in `<head>` sets, so
a browser that never runs the module gets the whole page rather than a screen
of invisible elements.

The page itself is monochrome. The only colour on it is inside the app and the
legend that explains it. `base` is relative, so `dist/` can be served
from a domain root or a project subpath (GitHub Pages) without a config change.

It is live at https://fleet.nitinjaswal.space, hosted on Vercel as the project
`fleet-menubar`: `vercel deploy` from this
folder makes a preview, and `vercel deploy --prod` publishes it.
