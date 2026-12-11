# Third-party notices

## HTML named character reference data

`HtmlEntities.js` is a generated lookup table. The repository script
`scripts/generate_html_entities.py` produces it from Python's standard-library
`html.entities.html5` mapping, whose definitions follow the HTML Living
Standard's named character references.

Python and its standard library are distributed under the Python Software
Foundation License Version 2. The license text and Python's bundled-license
history are published in the
[Python documentation](https://docs.python.org/3/license.html).

The generated table is included so JotPin can decode Markdown character
references locally at runtime. JotPin does not import Python or contact an
external service while running.

## Bundled spellcheck

The local spellcheck worker bundles `nspell` with its `is-buffer` dependency
and the English (US) Hunspell dictionary from the English Speller Database
(ESDB).

- [`nspell` MIT license](vendor/licenses/nspell-MIT.txt)
- [`is-buffer` MIT license](vendor/licenses/is-buffer-MIT.txt)
- [ESDB US English dictionary license and attribution](vendor/licenses/esdb-en-US.txt)

## Bundled syntax highlighting

The syntax worker bundles Highlight.js and the `@exercism/highlightjs-gdscript`
language definition.

- [Highlight.js BSD 3-Clause license](vendor/licenses/highlight.js-BSD-3-Clause.txt)
- The GDScript package's npm metadata lists MIT and its license file contains
  BSD 3-Clause text. [GDScript package license](vendor/licenses/highlightjs-gdscript.txt)

## Bundled Markdown parser

The local Markdown worker bundles micromark, mdast and hast packages, and
their utility dependencies. Each bundled package is listed alongside its
upstream license text. [Markdown dependency notices](vendor/licenses/markdown-dependencies.txt)

The version inventory records the ESDB release and npm packages that contribute
to each worker. [Bundled versions](vendor/VERSIONS.json)

Build the workers with Node.js 26.14.0 and `unzip`.

```bash
npm ci --ignore-scripts --prefix scripts/vendor
node scripts/build_vendor_bundles.mjs
node scripts/build_markdown_bundle.mjs
```

All three workers are bundled with esbuild. JotPin runs them offline in
Quickshell without npm or a build tool.
