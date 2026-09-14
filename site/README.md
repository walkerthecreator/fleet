# site

The landing page for fleet — one static page, no framework.

```sh
pnpm install
pnpm dev       # http://localhost:5173
pnpm build     # → dist/, ~5 kB of JS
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
the same panel markup and the same state colours as the hero, so a card in
Slack or on a timeline shows the app as the page shows it.

The MacBook in the hero is drawn, not screenshotted: the frame follows a real
14" MacBook Pro's proportions (the geometry is cribbed from `devices.css`), and
the desktop inside it is the app's own menu — same rows, same states, same sort
order — scaled up from life so it stays legible. It is animated, because the one
thing a screenshot cannot show is the thing the app is for: a session blocking,
and sorting itself to the top of the list.

Entrances are gated on a `js` class that an inline script in `<head>` sets, so
a browser that never runs the module gets the whole page rather than a screen
of invisible elements.

The page itself is black and white. The only colour on it is inside the app,
where the colour means something. `base` is relative, so `dist/` can be served
from a domain root or a project subpath (GitHub Pages) without a config change.
