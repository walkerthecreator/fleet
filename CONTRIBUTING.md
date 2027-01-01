# Contributing

Thanks for looking. For anything bigger than a small fix, please open an issue
first, so nobody builds something that will not fit.

## Reporting a bug

Use the [bug report form](https://github.com/walkerthecreator/fleet/issues/new/choose).
If an agent is missing or shows the wrong state, this prints what fleet sees:

```sh
/Applications/fleet.app/Contents/MacOS/fleet --print
```

It includes your session titles and folder names, so change anything private
before you paste it.

## Building

You need macOS 14 or later and Swift 6.

```sh
./Scripts/bundle.sh && open ./build/fleet.app   # build without installing
./Scripts/install.sh                            # replace /Applications/fleet.app and open it
```

macOS only registers a login item for an app in `/Applications`, so use
`install.sh` to work on that.

The `.build/release/Fleet` commands below exist once `bundle.sh` has run.

## Testing

```sh
swift test                     # existing suite; live CLI check skipped by default
FLEET_LIVE_CLI_TESTS=1 swift test --filter LiveCLIIntegrationTests
.build/release/Fleet --print   # dump what the collectors see, then exit
```

`--print` runs the exact production code path from a terminal, which is more
useful than squinting at the menu bar.

The opt-in live check is skipped when Claude is unavailable. An empty session
list is valid; CLI failures and unexpected output still fail the check.

## Seeing it without opening the menu

```sh
.build/release/Fleet --where              # what clicking each session would do
.build/release/Fleet --preview out.png    # every dropdown state, light and dark
.build/release/Fleet --icons sheet.png    # every glyph, at real render sizes
.build/release/Fleet --snapshot now.png    # your own sessions, in a real window
```

`--preview` renders the dropdown headlessly via `ImageRenderer`, so layout work
does not need someone to open the menu and describe what they see. It draws
every state side by side — the everyday list, a failed refresh over a stale
list, empty, unavailable and loading — in light and dark, because the states
nobody opens the menu to see are the ones that quietly rot. `--icons`
does the same for the glyph set: vector path parsing compiles and runs happily
while drawing something subtly wrong — a mirrored arc, an inverted sweep — and
looking at the pixels is the only real check.

Note that `ImageRenderer` cannot draw AppKit-backed controls, so the panel
contains none: the gear opens a real `NSMenu` from a plain button rather than
using SwiftUI's `Menu`, which the renderer drew as a placeholder.

## Adding an agent

To add another agent, give it a case in `AgentSession.Provider`, a parser in
`HookEvent` (none is needed if its plugin sends fleet's own message format) and
a file to install in `HookConnector`.

## Icons

Icons are drawn as vector paths — no font, no asset catalog, no image files.
`Sources/FleetKit/Icons/SVGPath.swift` parses SVG path data at runtime, so
adding one means pasting the elements out of its `.svg` into `Glyph.swift`.

Most glyphs are [Lucide](https://lucide.dev), and sets mix freely because the
parser takes arbitrary path data. `Glyph.renderMode` says whether one is stroked
or filled.

The menu bar item is drawn into an `NSImage`. It has to be: a `MenuBarExtra`
label keeps only text and images, and silently drops SwiftUI shapes.

The app icon, the one Finder and Login Items show, is drawn by
`Scripts/icon.swift` each time `bundle.sh` runs. It is the same logo as
`site/public/favicon.svg`; change one and the other has to follow by hand.

The menu bar item and the panel's header are derived from the same
`FleetSummary`, so they can never disagree. `Palette` in `Theme.swift` holds the
panel's colours.

## Site

The landing page lives in [`site/`](site) — Vite, plain TypeScript, no
framework. `cd site && pnpm install && pnpm dev`. The dropdown in its hero is
drawn in HTML from the same states and sort order as the app rather than
screenshotted, so it never goes stale against a redesign.

## Releases

`./Scripts/package.sh` makes the two files a release needs, `fleet.zip` and its
checksum. The installer people run is `site/public/install.sh`.

## License

By contributing, you agree that your work is released under the
[MIT License](LICENSE).
