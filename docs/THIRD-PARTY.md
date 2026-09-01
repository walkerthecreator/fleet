# Third-party licenses

## Lucide

Most icon geometry in `Sources/FleetKit/Icons/Glyph.swift` is transcribed
verbatim from [Lucide](https://lucide.dev) (`lucide-static` v1.39.0). No Lucide
code is bundled — only the SVG path data for the icons this app draws.

```
ISC License

Copyright (c) 2026 Lucide Icons and Contributors

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
```

Some Lucide icons derive from [Feather](https://github.com/feathericons/feather)
(MIT, © 2013-2023 Cole Bemis).

## Remix Icon

The `loader3` glyph in `Sources/FleetKit/Icons/Glyph.swift` is transcribed from
[Remix Icon](https://remixicon.com) v4.9.1 (`loader-3-line`), which is licensed
under Apache License 2.0. Remix icons are filled rather than stroked, which is
why `Glyph.renderMode` exists.
