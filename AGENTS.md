# Repository Guidelines

## Project Overview

Nativum is a **passive, zero-JavaScript UI system**: one stylesheet (`dist/nativum.css`, v0.1.0, MIT) plus HTML conventions. "HTML is the component API; the browser is the UI runtime."

- Nativum owns appearance, typography, spacing, layout, native-interaction styling, and CSS motion. Logic, state, routing, and data fetching belong to the host app.
- Host apps may use JavaScript; **Nativum Core itself never ships any** (`docs/SECURITY.md`).
- If the Web Platform has no semantic primitive for a UI (tabs, combobox, toast queue, tree view, …), Nativum does not provide it. Never emulate one with CSS hacks; the negative spec is `skills/nativum-ui/references/anti-patterns.md`.
- Four artifacts ship together and must stay in sync: `src/` → `dist/`, `docs/`, `examples/`, and the vendorable agent skill `skills/nativum-ui/`.
- Downstream `../nativum-site` pins a nativum git rev in its `flake.nix` and copies `dist/nativum.css` from that rev into its own build (it does not build this package). Changes reach it only when the pin is bumped.

## Architecture & Data Flow

```mermaid
flowchart LR
  V[".release/version"] --> B["tools/build.sh"]
  S["src/NN-*.css, order = FILES in build.sh"] --> B
  B --> D["dist/nativum.css + dist/SHA256SUMS, committed"]
  D --> E["examples/*.html"]
  D --> R["GitHub Release assets"]
  D --> N["nix build"]
  D --> W["../nativum-site"]
  S -. "class and token names" .-> K["docs/ + skills/nativum-ui/"]
```

**Build is banner + `cat`.** A 10-line comment header carrying the version, then each file in `FILES` preceded by one blank line; `SHA256SUMS` is `sha256sum` (or `shasum -a 256`) of `nativum.css`. No preprocessing, minification, or source maps. `FILES` is the only ordering source and the only inclusion list: a `src/NN-*.css` file missing from it never reaches `dist/`, and you must not count on the build to flag the omission, so list new files there first. `dist/` is the release artifact, so it is committed and must byte-match a fresh build.

**Cascade layers.** `src/00-layer.css` declares the order once; every other rule lives inside one of these layers. There is no unlayered CSS, so unlayered host CSS always wins.

| File | Layer | Contents |
|---|---|---|
| `00-layer.css` | order statement only | `nativum.reset, .tokens, .base, .layout, .forms, .components, .motion, .utilities` |
| `10-reset.css` | `nativum.reset` | Minimal UA normalisation |
| `20-tokens.css` | `nativum.tokens` | Every `--nv-*` token, light/dark, `data-theme` |
| `30-base.css` | `nativum.base` | Classless element styling, global `:focus-visible`, `::selection` |
| `40-layout.css` | `nativum.layout` | `.nv-stack`, `-sm`, `-lg`; `.nv-cluster`, `-between`, `-end`; `.nv-grid`; `.nv-container`, `-narrow` |
| `50-forms.css` | `nativum.forms` | Native form controls, fieldset, validation states; `.nv-field`, `.nv-field-hint`, `.nv-field-error` |
| `60-components.css` | `nativum.components`, then `nativum.utilities` | `nv-primary` / `nv-danger` on buttons, `.nv-table-striped`, `.nv-table-scroll`, `.nv-card`, `.nv-badge` (+ `-primary/-success/-warning/-danger`), `.nv-notice` (+ `-info/-success/-warning/-danger`), `.nv-nav`, `.nv-breadcrumb`, `.nv-pagination`, `.nv-toolbar`, `.nv-accordion`, dialog, popover, `.nv-dropdown`, `-trigger`, `-end`; then a trailing `@layer nativum.utilities` block with the only two utilities, `.nv-visually-hidden` and `.nv-text-muted` |
| `70-motion.css` | `nativum.motion` | Transitions, dialog/popover enter and exit, reduced motion |

- Cross-layer precedence comes from `00-layer.css`, not file order; later layers win: `utilities > motion > components > forms > layout > base > tokens > reset`. Source order only matters inside one layer.
- `nativum.motion` outranks `nativum.components` (e.g. `dialog { opacity: 0 }` in `70-motion.css` wins).

**Interaction model.** State lives in the platform, never in classes or scripts.

| Need | Primitive | Styled via |
|---|---|---|
| Disclosure, accordion | `<details>` (`name` for exclusivity), `.nv-accordion` wrapper | `details[open]` |
| Modal | `<dialog>`; declarative open/close via `<button commandfor="id" command="show-modal">` is an Enhancement (fallback: server-rendered `<dialog open>`) | `dialog[open]`, `::backdrop` |
| Popover, dropdown | `popover` + `popovertarget`; `.nv-dropdown-trigger`, `.nv-dropdown` | `:popover-open`, CSS anchor positioning |
| Validation | Native constraints; server-rendered errors | `:user-invalid`, `[aria-invalid="true"]` |
| Current page | Server-rendered attribute | `[aria-current="page"]` |
| Theme | OS setting, or server-rendered `data-theme="dark"` / `"light"` on `<html>` | `color-scheme`, `light-dark()`, static per-theme token blocks |

**Capability tiers** (`docs/browser-policy.md`): *Core* (the component cannot exist without it), *Enhancement* (must degrade gracefully behind `@supports` or `prefers-reduced-motion`), *Experimental* (opt-in only; `@view-transition` is documented but not enabled).

## Key Directories

| Path | Purpose |
|---|---|
| `src/` | 8 numbered CSS sources; the only place styling changes |
| `dist/` | Committed build output (`nativum.css`, `SHA256SUMS`). Never hand-edit |
| `examples/` | 8 pages (`index`, `forms`, `dialog`, `popover`, `dashboard`, `login`, `settings`, `settings-dark`) linking `../dist/nativum.css`; reference implementations for `docs/patterns/` |
| `docs/` | Human docs: `SECURITY.md`, `browser-policy.md`, `components/*.md` (13), `patterns/*.md` (4: dashboard, login-form, server-actions, settings-page) |
| `skills/nativum-ui/` | Agent Skill: `SKILL.md`, `references/` (`principles`, `security`, `compatibility`, `anti-patterns`, `components/*.md` (13), `patterns/*.md` (4)), `examples/*.html` (6: dashboard, dialog, forms, login, popover, settings; own copies, not byte-identical to `examples/`) |
| `tools/` | Four POSIX `sh` scripts: the whole toolchain |
| `.release/version` | Single version source (read by `build.sh`, `flake.nix`, `release.yml`) |
| `.github/` | `workflows/{ci,release}.yml`, `release-notes/v<version>.md` |
| `.opencode/` | `opencode.json` wiring `playwright-mcp`; its own `.gitignore` excludes `node_modules`, `package*.json`, `bun.lock` |

Ignored local state: `.direnv/`, `result*`, `.playwright-mcp/`, `.opencode/node_modules/`, `.vscode/`, `.idea/`, `.DS_Store`.

## Development Commands

```sh
direnv allow                      # `.envrc` is `use flake`; or `nix develop`: python3, coreutils, playwright-mcp
./tools/build.sh                  # src/ → dist/nativum.css + dist/SHA256SUMS
./tools/verify.sh                 # Security Contract + dist drift (builds into a temp dir, never rewrites dist/)
./tools/check-skill-examples.sh   # skill examples/references use only classes/tokens present in src/
./tools/serve.sh [port]           # examples + dist on http://localhost:8080/examples/ (127.0.0.1 only; needs python3)
nix build                         # result/{nativum.css,SHA256SUMS,LICENSE,SECURITY.md}
NATIVUM_DIST=/tmp/nv ./tools/build.sh   # build somewhere else
```

Full gate, identical to the steps of `.github/workflows/ci.yml`:

```sh
./tools/build.sh && git diff --exit-code -- dist/ && ./tools/verify.sh && ./tools/check-skill-examples.sh
```

`git diff --exit-code -- dist/` compares the working tree to the index, so locally a stale `dist/` that you already staged passes it; `verify.sh` (temp build + `cmp`) is the check that always catches drift. There is no lint, format, or test command and no Makefile or `package.json`; do not invent any.

`serve.sh` symlinks only `examples/` and `dist/` into a temp dir and serves that, so `docs/`, `src/`, and `skills/` are not reachable over HTTP.

## Code Conventions & Common Patterns

### CSS (`src/`)

- **File shape:** line 1 is `/* Nativum 0.1.0 — <Name> */` (the release workflow greps every `src/*.css` for `Nativum <version>`), then purpose comments, then a single `@layer nativum.<name> { … }` block (`00-layer.css` is the exception: the order statement). Section markers are `/* --- Name --- */`; `60-components.css` uses `/* ==== … ==== */` banners, and its utilities banner and layer block sit at column 0 after the components block.
- **Format:** 2-space indent, double quotes, one declaration per line, one selector per line in lists; single-declaration rules may be one-liners (`.nv-notice-info { … }`). Comments are Japanese.
- **Classes:** `nv-` prefix, flat kebab-case `nv-<block>[-<variant>]`. No BEM, no state classes (`is-open`), no utility framework. Only genuinely new visual concepts get a class; standard elements are styled by element selector and need none (`<button>`, `<table>`, `<details>`, `<dialog>`, `[popover]`, form controls).
- **Modifiers need their base class:** `nv-cluster-between` / `-end` (`nv-cluster`), `nv-badge-*` (`nv-badge`), `nv-notice-*` (`nv-notice`), `nv-dropdown-end` (`nv-dropdown`). Standalone: `nv-stack-sm`, `nv-stack-lg`, `nv-container-narrow`, `nv-table-striped`, `nv-table-scroll`, `nv-dropdown-trigger`. `nv-primary` / `nv-danger` apply to `<button>` and button-type `<input>` only (`:where(...)` scoped).
- **Tokens:** `--nv-<category>-<name>` (`font-size`, `space`, `radius`, `duration`, `ease`, `control-height`, `shadow`, `color`, …), all on `:root` in `20-tokens.css`. Use `var(--nv-*)` instead of literals for color, spacing, radius, type, and timing. Tokens that Core does not consume carry an `override-only` comment (reserved for hosts); keep that comment accurate when you start or stop consuming a token.
- **Colors:** a themed color token is declared in four places in `20-tokens.css`: static light value in `:root`, `light-dark()` value in the `@supports (color: light-dark(#000, #fff))` block, and static values in `:root[data-theme="dark"]` and `:root[data-theme="light"]` (those also set `--nv-shadow-*` and `--nv-select-icon`, since `light-dark()` is `<color>`-only; `@media (prefers-color-scheme: dark)` repeats shadows and icon for the no-`data-theme` case). `.nv-danger` and `.nv-badge-{success,warning,danger}` read the `--nv-color-{danger,success,warning}-strong[-hover]` names, which are tied to the base status tokens by `var()` aliasing. The comment above the `-strong` block in `20-tokens.css` is the source of truth for the alias direction and for which tokens a host must override: read it before changing status colors and keep it accurate.
- **Specificity:** keep type lists at zero specificity with `:where()` so classes and host overrides win: the text-field list in `50-forms.css`, and the button scope of the variants in `60-components.css` (`:where(button, input[type="submit"], …).nv-primary`). State rules look like `…:hover:not(:disabled)`. No `!important`, IDs, nesting, `:has()`, or `:checked` / `:target` state hacks.
- **New input `type`:** add it to both multi-line `:where(...)` lists in `50-forms.css` (base rule and `:hover:not(:disabled)`); the lists must stay textually identical, and `verify.sh` fails when they differ. Validation rules use plain `input:user-invalid` / `input[aria-invalid="true"]` and need no change.
- **Logical properties** (`margin-block`, `padding-inline`, `inset-inline-start`, `text-align: start`) over physical ones.
- **Progressive enhancement:** newer features go behind `@supports` (`light-dark()`, anchor positioning, `:popover-open`); normal motion goes inside `@media (prefers-reduced-motion: no-preference)`, and reduced motion shrinks `--nv-duration-*` to `0.01ms` instead of disabling host animations. Record any new platform feature, with its tier and fallback, in both `docs/browser-policy.md` and `skills/nativum-ui/references/compatibility.md`.
- **Resources:** the only `url()` allowed is an inline `data:image/svg+xml` (`--nv-select-icon`). No `@import`, `@font-face`, web or icon fonts, or remote URLs; system font stacks only.
- **`--nv-anchor` is not a token:** each dropdown sets a page-unique dashed ident inline on a wrapper shared by trigger and menu, `style="--nv-anchor: --nv-anchor-actions"`.

### HTML (examples, doc snippets, skill examples)

- Skeleton: `<!doctype html>`, `<html lang="ja">`, charset + viewport meta, one `<link rel="stylesheet">` (`../dist/nativum.css` in `examples/`, `nativum.css` in skill examples, which also keep the vendored path `/vendor/nativum/nativum.css` in a comment).
- `examples/` pages (except `dashboard.html`, which has its own `aria-label="Main"` nav) share `<nav class="nv-nav" aria-label="Examples">` listing the pages and marking the current one with `aria-current="page"`; update every page's nav when adding one. `settings-dark.html` is `settings.html` with `<html data-theme="dark">`.
- Never: `<script>`, `<style>`, inline event handlers, `javascript:`, remote `src` / `href` / `action` / meta `content`, `<div role="button">`, `<div role="dialog">`, `role="menu"` on link lists, hand-synced `aria-expanded` or `aria-haspopup="true"` on popover triggers.
- Forms are real `<form action method>` with `<label for>` inside `.nv-field`; server-rendered errors use `aria-invalid="true"` + `aria-describedby` + `.nv-field-error`.
- Dialog: direct-child `<header>` / `<footer>` get the chrome, other direct children get body padding; footer submit buttons target their form with `form="<form-id>"`.
- Short inline `style` is accepted for one-off spacing, `--nv-grid-min`, and `--nv-anchor`.

### Shell (`tools/`)

`#!/usr/bin/env sh`, `set -eu`, `cd "$(dirname "$0")/.."` (`serve.sh` resolves `ROOT` instead), mode 755. POSIX only: no bashisms, ERE without `\b` or `\s`, GNU and BSD userland both supported. Failures go through `fail()` → `VERIFY FAIL: …` / `EXAMPLES FAIL: …` on stderr, exit 1. Comments and messages are Japanese.

### Docs and skill

- Prose is Japanese with English technical terms. Match the directory you edit: `docs/` uses full-width `（）`; skill files use half-width `( )` with a space before.
- `docs/components/*.md` skeleton (English headings): Purpose → Native primitive → Required markup → Optional classes → Supported interactions → Accessibility → Progressive enhancements → Fallback behavior → Examples → Anti-patterns. `docs/patterns/*.md`: `## Purpose`, then Japanese headings (構成要素, 完成例, フォールバック, アンチパターン; `server-actions.md` uses numbered patterns).
- `skills/nativum-ui/references/components/*.md` skeleton (Japanese headings): 目的 → ネイティブprimitive → Required markup → Nativum classes → 動作 (ネイティブのinteraction) → フォールバック → Anti-patterns → 詳細 (a few add Accessibility). `references/patterns/*.md`: シナリオ → 必要component → 構造の要点 → Nativum外の実装境界 (+ 補足).
- The skill is vendored without the repo and is self-contained: `references/` is the agent-canonical API and its rule is "a class or token not in `references/` does not exist". Every public `.nv-*` class in `src/` must be documented in both `docs/components/` and `references/components/` (utilities live in `utilities.md`, with a row in the `SKILL.md` 参照ファイル table). Skill files must not point readers at `docs/…` or `src/…`, nor at repo-level `examples/` files the skill does not ship; the `## 詳細` footer ("この Skill 内の該当 section が正本") is the standard closing.

### Change checklists

- **Class, token, or markup:** edit `src/` → `./tools/build.sh` → stage `dist/` → update `docs/components/<c>.md` and `skills/nativum-ui/references/components/<c>.md` → update `examples/` and skill examples → run the gate.
- **New `src/NN-name.css`:** add it to `FILES` in `tools/build.sh`, give it the version banner, and wrap its rules in a declared layer (new layers go in `00-layer.css`, in the intended precedence position).
- **Version bump:** `.release/version`, line 1 of all 8 `src/*.css`, the version block in `skills/nativum-ui/SKILL.md` (three strings, exact spacing), a new `.github/release-notes/v<version>.md` starting with `## Nativum v<version>`, then rebuild `dist/`. Pushing a `.release/version` change to `main` tags and publishes a GitHub Release; never bump incidentally.

### Git

Mostly Conventional Commits with a scope (`fix(css): …`, `docs(dialog): …`, `chore(release): …`, `ci: …`); recent PR titles are `Fix R<n>: …` or `fix(hygiene): …` with a `(#N)` suffix. Subjects are Japanese or English (older ones mostly Japanese, recent ones English). Branches are `fix/<issue#>-<slug>`, `docs/<slug>`, `chore/<slug>`, `release/v<version>`, merged into `main` by PR.

## Important Files

| File | Role |
|---|---|
| `src/00-layer.css` | Layer order: the cascade contract |
| `src/20-tokens.css` | Every `--nv-*` token and the theming rules |
| `src/60-components.css` | All components plus the trailing `nativum.utilities` block |
| `tools/build.sh` | `FILES` order, dist banner, `SHA256SUMS`; honours `NATIVUM_DIST` |
| `tools/verify.sh` | Executable form of the Security Contract, dist drift, `:where()` list identity |
| `tools/check-skill-examples.sh` | Skill ↔ `src/` class/token sync |
| `docs/SECURITY.md` | Normative Security Contract (also installed by `nix build`) |
| `docs/browser-policy.md` | Core / Enhancement / Experimental classification with `src/` locations and fallbacks; agent mirror is `skills/nativum-ui/references/compatibility.md` |
| `skills/nativum-ui/SKILL.md` | Agent rules (MUST / MUST NOT, anti-hallucination), 参照ファイル table, and the version block |
| `skills/nativum-ui/references/anti-patterns.md` | Unsupported components |
| `.release/version` | Version; changing it on `main` triggers a release |
| `.github/workflows/ci.yml`, `release.yml` | CI gate; release (version-consistency greps → gate → tag and GitHub Release with `dist/nativum.css` + `dist/SHA256SUMS`) |
| `flake.nix` | `packages.default` and `devShells.default` only |

## Runtime/Tooling Preferences

- **No runtime, no package manager.** The toolchain is POSIX `sh` plus standard Unix tools; `python3` only for `serve.sh`; `git` only optionally, in `verify.sh` local mode (the git state is decided once with `git rev-parse --is-inside-work-tree`; for a work tree one `git ls-files` then lists the index: tracked markdown under top-level dot directories and every tracked name for the file-name check; strict mode never calls git). No git, or a tree outside any repository, degrades to one printed info line that skips only the tracked dot-directory markdown and the index name check; an index listing with no file of this tree (a tree extracted inside someone else's repository, a fresh `git init` before the first `git add`) keeps the work-tree state and prints its own info line. A git that fails *inside* a repository (a `.git` entry in the working directory or an ancestor, or `GIT_DIR` set) is an internal error, never read as "not a work tree" (usual fix for "dubious ownership": `git config --global --add safe.directory <path>`). Nix flake + direnv provides the devshell (`python3`, `coreutils`, `playwright-mcp`).
- **Node tooling is forbidden and enforced.** `verify.sh` fails on any `*.js *.jsx *.ts *.tsx *.mjs *.cjs *.mts *.cts` file or symlink of that name (case-insensitive; links are not followed) outside `.git/` (never scanned: git cannot store a path under it) and, in local mode, `.direnv/` and `.opencode/`; any `node_modules/` directory, any `package-lock.json` / `pnpm-lock.yaml` / `yarn.lock` / `npm-shrinkwrap.json`, and a root `vite.config.*`, `webpack.config.*`, or `postcss.config.*`. Other ignored directories (e.g. `.playwright-mcp/`) are scanned, so never drop helper scripts in the repo. A root `package.json` is tolerated only as passive metadata (empty dependency maps, no install hooks, no `main` / `module` / `exports` / `bin` pointing at JS or TS).
- **CI runs `verify.sh` in strict mode.** Strict mode is on exactly when the environment variable `GITHUB_ACTIONS` equals `true` (GitHub Actions always sets it; nothing else on a developer machine does); the script prints one info line saying so. `CI=true`, which agent shells and other tools export, does NOT enable it: `CI` is not consulted at all. Every repository-wide walk then prunes `.git` only, so `.direnv/` and `.opencode/` are checked too: a fresh checkout holds only tracked files, so everything there is repository content (`.opencode/opencode.json` is tracked, and an ignored path can be force-added). Local mode keeps excluding them because they hold tool runtime files (`.opencode/package-lock.json`, `.opencode/node_modules/`, nix-direnv links). Reproduce CI in a fresh clone with `GITHUB_ACTIONS=true ./tools/verify.sh`; a working tree with ignored tool files can fail in strict mode.
  - Markdown is the exception to the local dot-directory exclusion: when the git state is a work tree, local mode also checks every file in the git index (`git ls-files`: tracked or staged, never untracked) whose first path component starts with `.` and whose name matches `*.md` / `*.markdown` (e.g. `.github/release-notes/v<version>.md`). Untracked files there (`.omp/`, …) are checked only in strict mode. With no git, outside a repository, or with an empty index listing, it prints one info line and skips them; inside a repository a failing git is an internal error (see the first bullet).
- No Sass, PostCSS, minifier, or bundler: authored CSS is shipped CSS.
- **CI** (`ci.yml`: push to `main` and pull requests; `release.yml`: push to `main` touching `.release/version`, or manual dispatch) runs on `ubuntu-latest` without Nix, executing the scripts via shebang. `release.yml` first checks the version is digits and dots, greps `Nativum <v>`, `nativum.css       <v>`, and `nativum-ui Skill  <v>` in `SKILL.md`, `Nativum <v>` in every `src/*.css`, and `## Nativum v<v>` in the release notes; then runs the gate, refuses an existing tag/release, and calls `gh release create`.
- `flake.nix` runs `sh tools/build.sh` because `/usr/bin/env` is missing in the Linux Nix sandbox. Scripts must work both ways. The flake has no `checks`, `apps`, or `formatter`; `nix flake check` does not run the gate.
- Browser checks use `playwright-mcp` from the devshell (wired in `.opencode/opencode.json`); its output lands in ignored `.playwright-mcp/`.
- Browser baseline: evergreen browsers from 2022 on for Core CSS; Core features newer than that (e.g. `:user-invalid`, `<details name>`) rely on the per-feature fallbacks in `docs/browser-policy.md`. `command` / `commandfor` is newer still (Chrome 135, Firefox 144, Safari 26.2), is classed as an Enhancement, and needs the documented server-rendered `<dialog open>` fallback.

## Testing & QA

There are no unit tests, no test framework, no linter or formatter, and no coverage target. QA is the CI gate plus a real-browser check.

`tools/verify.sh` prints `VERIFY OK — …` or `VERIFY FAIL: <reason>`; it stops at the first failure. A tool error (a `grep`, `find`, `sort`, `awk`, `tr`, `dd`, `cmp`, or `git` that exits with an error rather than "no match" or "differs") also fails the gate, as `VERIFY FAIL: 内部エラー: …`, and is never read as "no violation"; that includes `git rev-parse` failing inside a repository (outside any repository it only means "not a work tree").

1. No JS/TS files, `node_modules/`, lockfiles, or root Node build configs; a root `package.json` must be passive. Local mode skips `.direnv/` and `.opencode/`; strict mode (GitHub Actions) skips only `.git/`.
2. A temp build byte-matches the committed `dist/nativum.css` and `dist/SHA256SUMS`.
3. CSS: no remote or protocol-relative `@import` / `url()` / `src()` / `image-set()` / `image()` / `cross-fade()` (`data:` URIs pass), no `font-family` or `@font-face` declaration containing `url(`.
   - Line-based greps on `src/` (the original three checks, unchanged).
   - Scanned file sets (CSS, HTML, XML document types; helper `scan_set`): the union of the official roots (CSS: `src/`, `examples/`, `skills/`; HTML and XML types: `examples/`, `skills/`; extension case-insensitive, recursive, symlinked files and directories followed) and the whole repository by name (same prune list as the JS check, `PRUNE_EXPR`: `.git`, plus `.direnv` and `.opencode` in local mode only; links are not followed, but a link named like a page is read through, and dangling links and links to directories are dropped). So `docs/`, the repository root, `tools/`, `.github/` and ignored local directories such as `.playwright-mcp/` are scanned too.
   - Content sniffing (helpers `sniff_list` and `sniff_classify`; any file whose name is not already covered by a set above, i.e. not `html htm shtml css`, not the seven XML extensions, not `md markdown`): the union of `src/ examples/ skills/` (links followed) and the whole repository (links not followed; strict mode prunes `.git` only, local mode every top-level entry whose name starts with `.`: `.omp/`, `.playwright-mcp/`, `.direnv/`, …, because local tool state can hold arbitrary cached pages). The first 1024 bytes are read (`dd`), NUL and BOM bytes (`EF BB BF FF FE`) are removed (`tr -d`), leading whitespace is skipped (`awk`): `<?` → `unverifiable document type found in official examples: <path>` (reported with the XML types, last); `<!` or `<` + ASCII letter → the file joins the HTML scan set (item 4 and every HTML check apply), so `.txt`, `.php` and extensionless pages are scanned; anything else (`<3`, prose, binaries) is ignored. Markdown is never sniffed; it has its own set and stripper (item 4). The classifier is self-tested at run time like the decoder.
   - Before a file is decoded, every scanned CSS and HTML file (sniffed ones included) must contain no NUL byte (`unverifiable encoding (NUL byte) found in official examples: <path>`; `tr -d` + `cmp`): a UTF-16 page renders in browsers, but the byte-oriented greps only see `<\0s\0c\0r…`.
   - Then every scanned `*.css` (the file path is printed before the failure) is decoded for CSS escapes (`url(\68ttps://…)`, `@\69mport`, `\75rl(`; the shared awk program with `css=1`) and flattened to one line like HTML, so `url(⏎"https://…")`, `@import⏎"https://…"`, `@import/**/"https://…"` and a multi-line `@font-face { … src: url(…) }` are caught. URL contexts: `url(` and `src(` (the string form of `url()`), `@import` (whitespace and comments allowed) followed by a quote or `url(` / `src(`, and the named functions `image-set(`, `image(` and `cross-fade(` (also `-webkit-`) followed by a quote. Functions are listed by name on purpose: `a:not([href^="https://…"])` and other pseudo-classes holding an attribute selector stay allowed. Remote = `http:` / `https:` (with or without `//`); protocol-relative = two slash/backslash characters. `@import` of a `data:` URL fails too (`data: URL stylesheet found in CSS`); `url(data:…)` still passes.
   - An `@import` target (string, `url(` or `src(` form) must end in `.css` (case-insensitive; an optional `?query` / `#fragment` and whitespace inside the quotes are ignored): `non-.css @import found in CSS`, path printed first. Remote and `data:` targets keep their own messages, which run first.
4. Every scanned `*.html` / `*.htm` / `*.shtml`, every sniffed file (see the file sets in item 3; at least one named HTML file must exist under `examples/` or `skills/`) and every markdown file (code stripped first, see the Markdown bullet below). Matching is case-insensitive on a copy flattened to one line per file, so tags broken across lines are checked whole. Attributes are reached by walking the opening tag attribute by attribute (shared `H_*` variables in `verify.sh`), so `>` inside a quoted value, `/` as separator (`<img/src=…>`) or a value glued to the next attribute (`alt="x"src=…`) hides nothing, and attribute-like text inside a value is not read as an attribute.
   - Preprocessing: each file is first decoded as a whole (text content and attribute values; one `LC_ALL=C awk` program with two switches, `ent` and `css`, self-tested at run time against fixed samples for each switch and both together; a failing or misbehaving `awk` is an internal error).
     - `ent`: numeric character references and the named ones for ASCII punctuation (`&#104;`, `&#x2F;`, `&colon;`, `&sol;`, …) become their characters, except `& < > " '` (so `&lt;script src="https://…"&gt;` in a code sample stays inert).
     - `css` (applied after `ent`): a backslash plus 1–6 hex digits (one following space/TAB is consumed) becomes its character for code points 1–126, and a backslash plus any other character becomes that character (`\\` → `\`, `\h` → `h`); `& < > " '` stay escaped and other code points stay as written.
     - Most HTML checks read the `ent` copy only (`src="\\host\x"` must keep its two backslashes). The CSS-context checks (inline `style` and attribute `url()` / `image-set()`, below) also read an `ent` + `css` copy.
     - The decoded text is then flattened to one line per file: raw FF → space, CR/LF/TAB (also from `&#9;` / `&#10;` / other C0 references) → FF marker. Both count as whitespace for the tag walker, but the browser's URL parser deletes tab/newline inside a URL, so URL starts and schemes (`http(s):`, `//`, `data:`, `javascript:`) tolerate the marker between characters (real spaces are not tolerated).
   - No `<script`, `<style`, or `javascript:` anywhere.
   - No `on*=` handler: quoted `on…="…"` anywhere for any name; unquoted `on…=` for any name in attribute position of an opening tag (`once=` in prose or inside a quoted value is not flagged).
   - No remote or protocol-relative URL at the start of a resource attribute value on **any** element: `src`, `srcset`, `imagesrcset`, `data`, `poster`, `action`, `formaction`, `background`, `ping`, `href`, `xlink:href`, plus `codebase`, `classid`, `manifest`, `lowsrc`, `dynsrc`, `attributionsrc`, `archive`, `values` and the SMIL `to` / `from` / `by`. Remote = `http:` / `https:` (with or without `//`); protocol-relative = two slash/backslash characters in any mix (`//`, `\\`, `/\`). Quoted or unquoted; leading whitespace inside the quotes is ignored; for `srcset` / `imagesrcset` the start of every candidate, for `ping` / `attributionsrc` the start of every token, for `archive` of every whitespace- or comma-separated item, for `values` of every `;`-separated item. A URL later inside one value (query string, `data:` URI) is not flagged. Only `href` / `xlink:href` on `<a>` and `<area>` are exempt.
   - No remote URL in `<meta content>`: `http(s)://` anywhere in any `<meta>`, and an `http(s):` or slash/backslash-pair refresh target (`content="0;url=//host/"`, `0;url=https:host`) in a `<meta http-equiv="refresh">` (value exactly `refresh`, quoted or not, either attribute order); `content="2024 // roadmap"` on any other `<meta>` passes.
   - No remote or protocol-relative `url()` / `src()` in an inline `style`, nor in **any** attribute (`fill="url(https://…)"`, `cursor="url(//…)"`, SMIL `to="url(…)"`), nor `image-set("https://…")` / `image("https://…")` / `cross-fade(url(a.png), '//…', 50%)` / `image-set(url(a.png) 1x, '//…')` in an attribute (the string's quote is the one the attribute does not use); `url(#id)` and relative paths pass. This also flags `title="url(https://…)"` and `data-bg="url(//…)"` on purpose. Both copies are read, so `style="background:url(\68ttps://…)"` and `url(&#92;68ttps://…)` fail; `image-set(` / `image(` / `cross-fade(` / `src(` in text content is not flagged.
   - No nested documents: any `srcdoc` attribute, and no `data:` URL at the start of `src` / `data` of `<iframe>`, `<frame>`, `<object>`, `<embed>` (`<img src="data:image/svg+xml,…">` and `<link rel=icon href="data:,">` stay allowed).
   - No `data:` stylesheet: a `<link>` whose `rel` has `stylesheet` as a whitespace-separated token (quoted or not, any case) and whose `href` starts with `data:`, in either attribute order. `<link rel=icon href="data:,">` and other `rel` values stay allowed.
   - No server-side include: `<!--#` followed by an ASCII letter (`<!--#include`, `<!--#exec`, any case) → `server-side include directive found in official examples`. `<!-- #region -->`, `<!--# x -->` and `<!--[if IE]>` pass; a directive quoted inside another comment fails too.
   - No server-side template tag → `server-side template tag found in official examples`, checked right after the SSI check: a literal `<?` or `<%` in the flattened copy (`<?php … ?>`, `<?= … ?>`, `<% … %>`; `&lt;?php` in a code sample stays inert because `<` is never decoded; an `.html` that starts with `<?xml` fails too), and raw text in any file of the HTML scan set with `{` immediately followed by `{` or `%` (Liquid, Jinja, Twig, Go templates; `&#123;&#123;` passes).
   - The same raw-text rule applies to every markdown file → `server-side template tag found in markdown: <path>:<line>` (first hit, checked right after the HTML one; one `gr` call over the whole markdown set). Static-site generators (Jekyll/Liquid, Eleventy, Hugo, Zola, MkDocs) run their template engine over the markdown source before the renderer, code blocks included, so nothing is stripped: prose, inline code and fenced code all fail. To show the characters, write the references `&#123;&#123;` outside code.
   - A `<link>` whose `rel` has `stylesheet` as a whitespace-separated token and that has an `href` must point at `.css` (case-insensitive; an optional `?query` / `#fragment` and whitespace inside the quotes are ignored; either attribute order, quoted or not) → `non-.css stylesheet link found in official examples`. A stylesheet `<link>` with more than one `href` attribute fails too (HTML keeps only the first, so "some `href` ends in `.css`" proves nothing; `data-href=` is not an `href`). A stylesheet `<link>` without `href` and other `rel` values are ignored. Implemented like `nav_remote`: `grep -o` extracts the opening tags into files, then `grep` / `grep -v` narrow them.
   - No document type the browser parses as XML (`.svg .svgz .xhtml .xht .xml .xsl .xslt`, case-insensitive) in the scanned set, i.e. anywhere in the repository outside the pruned directories, so also an `.svg` in `docs/` that an example page embeds: the greps cannot check namespace prefixes, entities or processing instructions (`unverifiable document type found in official examples: <path>`, the first path in `LC_ALL=C` sort order). A file of any other extension that starts with `<?` (XML declaration or server-side script; see content sniffing) is reported the same way. Inline `<svg>` in an `.html` page stays allowed and is scanned.
   - No `<div>` / `<span>` whose `role` has `button` as any whitespace-separated token (`role="button link"`, unquoted `role=button`).
   - Markdown (`*.md`, `*.markdown`, case-insensitive; helpers `md_set` and `md_strip_run`, awk program `MD_AWK`, self-tested at run time on fixed samples; a failing `awk` is an internal error). A renderer that passes raw HTML through turns a `<script>` or `<img src=https://…>` into live markup, and the `<a href="…">` that a markdown link generates can close an attribute value that raw HTML left open. So **raw HTML, comments included, is not allowed in markdown outside code**. Set: `examples/` + `skills/` (links followed) ∪ the whole repository by name (links not followed, `[ -f ]` filter, the same prune as content sniffing) ∪, in local mode inside a git work tree, the tracked or staged markdown under top-level dot entries (`git ls-files`, same name match and `[ -f ]` filter; a tracked file deleted from disk is skipped). Each file: NUL check → stripper (same lines, recognised code replaced by spaces, plus appended `<img src="…">` / `<a href="…">` lines for markdown images and destinations) → the usual decode, flatten and two copies. The model is CommonMark + GFM (tables, bare autolinks); kramdown, MDX and other dialects are not modelled. The stripper is one-sided: whatever might be live stays, so an unrecognised quote fails and the fix is to rewrite the document, never to relax the stripper.
     - Rule H → `raw HTML found in markdown: <path>:<line>`: on every output line except blanked fence lines, a `<` followed by an ASCII letter, `/`, `!` or `?` is a violation unless it starts an autolink (`<scheme:…>` or `<user@host>`). This is sound because raw HTML always starts with such a `<` outside CommonMark code, and the code recognised here is a subset of CommonMark code.
     - Recognised as code: a fenced block (opens on 0–3 spaces; closes on a line of at least as many of the same character, indented 0–3 spaces and, when the opener is indented 2–3, at least as deep as the opener) and an inline code span that opens and closes on one line.
     - Recognition stops for the rest of the paragraph (poison) at: a backtick that is unmatched on its line or backslash-escaped; a backtick inside a link destination or label (`](` … `)`, `][` … `]`) or right after a bare URL (`://`, `www.`); in a table group (a line made only of `- : |` and spaces) a `|` before the closing backticks.
     - Recognition stops for the rest of the file (`dead`) at: a fence-like line (3+ backticks or tildes after any run of `space tab > * + - digits . )`) that is not a clean opener (in a block quote or list item, tab- or 4-space indented, a backtick in the info string, inside front matter); a closer-like line at another indent; a dedented line inside a fence opened at indent 2–3; a UTF-8 BOM; a CR inside a line. Rule H and the image pass still run.
     - Images and destinations: in a paragraph with `![`, every `](dest)`, and in a file with an image every `[ref]: dest`, appends `<img src="dest">` (also without backslashes) for the resource-attribute checks. Every `](dest)` and `[ref]: dest` whose dest contains a backslash also appends `<a href="dest without backslashes">`, because CommonMark drops that backslash (`javascript\:` renders a `javascript:` href) and the `javascript:` check then sees it; a remote `<a href>` stays allowed. A remote link after an image in the same paragraph, `[![a](b.png)](https://…)`, and a remote reference definition in a file that has an image fail.
5. The multi-line `:where()` lists in `src/50-forms.css` are identical.
6. File names (the first check; helpers `names_check`, `nl_check`, `unverifiable_name_fail`): the file lists `verify.sh` builds are newline-separated files iterated unquoted, so a name with whitespace or another ASCII control character (a newline included), a glob character `*` `?` `[`, `"`, `\`, `:`, or a path that starts with `-`, fails as `unverifiable file name found: <path>` (control characters are shown as `?`). `:` is on the list because the markdown template-tag check reads `path:line:text` from `grep -n`, `"` and `\` because `git ls-files` C-quotes them. Non-ASCII names, `'`, `$`, `{`, `}`, `;`, `&`, `(`, `)`, `+`, `,`, `=`, `@`, `~`, `#` and `%` stay allowed. Every list is checked where it is built (step 0 of the script, before any file is read; a newline cannot be seen in a line list, so `find` runs the same walk again with `-path` and a newline), and in local mode with a work tree every line of the index listing is checked too, wherever the path is (a tracked `.github/my file.yml` fails locally as in CI). Untracked files under top-level dot directories are not checked locally, because no local walk reads them; strict mode checks them.

`tools/check-skill-examples.sh` prints `EXAMPLES OK — …` or `EXAMPLES FAIL: …`. It requires `skills/nativum-ui/examples/popover.html`, then checks every `*.html` and `*.md` under `skills/nativum-ui/examples/` and `skills/nativum-ui/references/`: each `nv-*` inside a single-line `class="…"` / `class='…'` must match a `.nv-*` string in `src/*.css`, and each `var(--nv-*)` a `--nv-*` string there (comments count as matches). It does not scan `SKILL.md`, `docs/`, `examples/`, prose, or markup correctness, and does not check the reverse direction (that every `src/` class is documented); do those by hand. A tool error (a `grep` or `find` that exits with an error rather than "no match", e.g. an unreadable file or directory) also fails it, as `EXAMPLES FAIL: 内部エラー: …`, and is never read as "no violation" or "no files".

Gotchas:

- The checks are plain `grep` (the HTML ones run on a one-line-per-file copy and ignore case, so `<SCRIPT` and a tag split over several lines count): the literal text `<script` or `<style` in any scanned HTML page (even inside a comment) or `url(https://` in a scanned CSS comment fails the gate. So does `https://` in a `<meta content>`, and a remote or `//` URL in a resource attribute of any element (`<track src>`, `<a ping>`, `<body background>`, `<object codebase>`, SVG `<image href>`); only `href` on `<a>` / `<area>` is exempt.
- Character references are decoded before the checks (`href="&#104;ttps://…"` fails) and `url(https://…)` fails in any attribute, so keep such text out of attribute values; show code samples in `<pre><code>` with `&lt;` / `&gt;`, which stays inert.
- Quoting forbidden markup in markdown: use a fenced block that starts at column 0–3 outside a block quote and a list marker, or an inline code span that opens and closes on one line, not right after a bare URL, and not containing an unescaped `|` inside a table. Raw HTML outside code fails, even `x<y` without a space, `Vec<T>` or a `<path>` placeholder; put them in code. A fence in a block quote, a tab- or 4-space-indented fence, or one lone or backslash-escaped backtick switches recognition off (for the rest of the file or paragraph), so later quotes fail too. Anything else fails the gate; rewrite the document.
- Template syntax in markdown fails even inside code (the generators expand the source, not the rendered page). Write `&#123;&#123;` outside code when a document must show it; a code span or fence does not help.
- Known over-approximations: a raw newline/tab in an unquoted value ends it in HTML but the URL patterns tolerate it (`<img src=ht⏎tps://x>`), `ping` / `srcset` lists also split on it, and `Java⏎script:` split across lines in prose still counts as `javascript:`. CSS escapes are decoded in CSS files and in the CSS-context checks of HTML, so `title="C:\75rl(https://x)"` is flagged; a CSS comment or string holding `url(https://…)` / `src("https://…")` / `image-set("https://…")` / `image("https://…")`, an attribute such as `title='image("https://…")'`, and an `@font-face` with a `data:` font, are flagged too.
- Out of scope: content under `.git/` (always); in local mode `.direnv/` and `.opencode/`, and top-level dot directories for content sniffing (strict mode checks them), and untracked markdown and file names under top-level dot directories (tracked or staged markdown and names there are checked locally in a git work tree; strict mode checks all of it; with no git, or outside a repository, the tracked ones are skipped with an info line too); HTML or CSS in a file that does not start with markup (prose before a `<script>` in a `.txt`, a UTF-16 text file that does not start with `<`); markdown dialects other than CommonMark + GFM (kramdown, MDX); a file outside the repository or an absolute server path (`href="/vendor/x.css"`); and CSS functions that take a string URL other than `url()` / `src()` / `image-set()` / `image()` / `cross-fade()` / `@import`.
- Known over-approximations of the new checks: a `.txt` starting with `<b>` is scanned as HTML (and fails if it holds `<script`); `<!--#include` quoted inside another comment, an empty `href=""` and an unquoted `href=x.css/` on a stylesheet `<link>` fail; sniffing treats the five BOM bytes anywhere in the first 1024 bytes as removable.
- Known over-approximations of the markdown scan (each fails; rewrite the document): `x<y` without a space, a backslash-escaped `\<tag>`, generic types and `<placeholder>` outside code, an angle-bracket link destination such as `[x](<my file.md>)` (write the destination without angle brackets and percent-encode the space), a fence in a block quote or a list item at indent 4+, a code span that continues on the next line, a `|` inside a table-cell span, a remote link in the same paragraph as an image, `[![logo](a.png)](https://…)`, and a remote `[ref]: https://…` definition in a file that has any image.
- A `find`, `grep`, `sort`, `awk`, `tr`, `dd`, or `cmp` call in `verify.sh` must go through the `gr` / `find_run` / `find_any` / `scan_set` / `sniff_list` / `sniff_classify` / `md_set` / `names_check` / `nl_check` / `sort_union` / `nul_check` helpers or the dedicated `decode_run`, `md_strip_run`, `sniff_kind` and normalization steps, and one in `check-skill-examples.sh` through its copies of `gr` / `find_run`, so a tool error fails closed instead of reading as "no match". The `git` calls (`git rev-parse --is-inside-work-tree`, then `git -c core.quotePath=false ls-files`) live in the git-state block of `verify.sh` (local mode only, once; `md_set` and the name check read the saved index listing) and follow the same fail-closed pattern inline: `tool_error` on a failed `ls-files`, and on a failed `rev-parse` when `.git` exists in the working directory or an ancestor (or `GIT_DIR` is set). The helpers are duplicated (each script stands alone), so keep the two copies of `gr` / `find_run` in sync.
- In skill references, name nonexistent classes (`nv-text-center`, `nv-sr-only`, …) in prose only; `class="nv-made-up"` in an anti-pattern snippet fails the sync check.
- Editing `src/` without rebuilding `dist/` fails `verify.sh`, and the CI diff step.
- `verify.sh` iterates unquoted file lists, so it rejects every name it cannot iterate safely (Testing & QA item 6) instead of relying on a convention: keep whitespace, control characters, `*` `?` `[`, `"`, `\` and `:` out of file names, and do not start a path with `-`.

For any visual change, run `./tools/serve.sh` and check the affected `examples/*.html` in a browser: light and dark (`data-theme`), `prefers-reduced-motion`, keyboard focus rings, and the fallback path for anchor positioning and invoker commands. Every example must work with JavaScript disabled.
