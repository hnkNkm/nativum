# Design Tokens

## Purpose

`src/20-tokens.css` は Nativum の design token の唯一の正本（source of truth）である。このページはその内容を説明する人間向けドキュメントであり、値・宣言・テーマ規則に差異があれば CSS が優先する。

`--nv-*` トークンは公開 API である。Nativum Core は色・余白・角丸・typography・timing をすべてこれらのトークン経由で参照し、ホストアプリは `:root` でトークンを上書きすることで、クラスを変更せずに外観を変えられる。すべてのトークンの既定値は `@layer nativum.tokens` の `:root` で宣言される。例外は `prefers-reduced-motion: reduce` 時の `--nv-duration-fast` と `--nv-duration-normal` で、`70-motion.css` が `0.01ms` に上書きする（後述）。Nativum はレイヤー外の CSS を持たないため、ホストアプリのレイヤー外 `:root` 宣言は常に Nativum のトークン層より優先される。

Agent 向けの正本は `skills/nativum-ui/references/tokens.md` であり、同じトークン集合を記述する。

## テーマモデル

色トークンのうち 21 の実値（base color）は次の 4 か所で宣言される。8 つの alias（danger / success / warning の `-strong` と `-strong-hover`、`link` と `link-hover`）は `:root` だけで宣言され、テーマブロックには現れない。テーマに依存しない typography・spacing・radius・sizing・layout・focus のトークンも `:root` の 1 か所だけである（motion の duration 2 トークンは reduced-motion の例外があるため後述）。

| 宣言箇所 | セレクタ | 役割 |
|---|---|---|
| 静的ライト | `:root` | `light-dark()` 非対応環境を含む全環境のフォールバック。ライト値を静的宣言する |
| 自動テーマ | `@supports (color: light-dark(#000, #fff))` 内の `:root` | 色トークンを `light-dark()` に置き換え、`data-theme` が無い場合に OS 設定へ追従する |
| 強制ダーク | `:root[data-theme="dark"]` | `color-scheme: dark` と静的ダーク値を宣言する。色は OS 設定より優先され、影とアイコンは OS ダーク時と同じ値 |
| 強制ライト | `:root[data-theme="light"]` | `color-scheme: light` と静的ライト値を宣言する。色は OS 設定より優先され、影とアイコンは OS ダーク用 media block の対象外 |

`@media (prefers-color-scheme: dark)` には `:root:not([data-theme="light"])` のブロックがあり、OS がダークのとき、`data-theme` が未指定または `dark` の場合に影と select の矢印アイコンをダーク値にする。

### 影と `--nv-select-icon` を別に宣言する理由

`light-dark()` は `<color>` だけを受け取る。影のトークンは影のリスト、`--nv-select-icon` は `url()` の値であり、`light-dark()` では表現できない。そのため次の 3 か所では色トークンに加えて影とアイコンを明示的に再宣言する。

- `:root[data-theme="dark"]`: 強制ダークでも `light-dark()` の対応可否に関係なく完全なダーク値を使えるようにする
- `:root[data-theme="light"]`: 強制ライトでも OS がダークの場合にライトの影とアイコンを使えるようにする
- `@media (prefers-color-scheme: dark)` の `:root:not([data-theme="light"])`: `data-theme` が無い場合の OS ダーク設定に影とアイコンを合わせる

### `data-theme` の優先順位

`:root[data-theme="dark"]` と `:root[data-theme="light"]` は `:root` より specificity が高く、`light-dark()` の自動値も上書きする。色については `data-theme` が OS 設定より優先される。影と `--nv-select-icon` については、OS ダーク用の `:root:not([data-theme="light"])` が `:root[data-theme="dark"]` と同じ specificity で同じダーク値を持つため、`data-theme` の有無による観測可能な差はない。`data-theme="light"` は media block から除外され、続く `:root[data-theme="light"]` がライト値を再宣言する。

`--nv-color-link` と `--nv-color-link-hover`、status の `-strong` と `-strong-hover` は base トークンの `var()` alias である。base トークンの値が変われば、alias 経由で自動的に追従する。

## トークン一覧

以下の表は `src/20-tokens.css` の全 72 トークンをカテゴリごとに 1 回ずつ掲載する。`override-only` は Core が `var()` で直接消費しない予約トークンであり、詳細は後述の専用 section にまとめる。

### Typography

| トークン | 既定値 | 用途・consumer |
|---|---|---|
| `--nv-font-sans` | `system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, "Noto Sans", "Hiragino Sans", sans-serif` | `body` の基本フォント |
| `--nv-font-mono` | `ui-monospace, "SF Mono", "Cascadia Code", Menlo, Consolas, "Liberation Mono", monospace` | `code` / `pre` / `kbd` |
| `--nv-font-size-xs` | `0.75rem` | `.nv-field-hint` / `.nv-field-error` / `.nv-badge` / `thead th` |
| `--nv-font-size-sm` | `0.875rem` | `small` / `pre` / `figcaption` / `label` / form controls / `button` / `table` / `caption` / `.nv-notice` / `.nv-nav` / `.nv-breadcrumb` / `.nv-pagination` / `details > summary` |
| `--nv-font-size-md` | `1rem` | `body` / `h6` |
| `--nv-font-size-lg` | `1.125rem` | `h5` |
| `--nv-font-size-xl` | `1.25rem` | `h4` |
| `--nv-font-size-2xl` | `1.5rem` | `h3` |
| `--nv-font-size-3xl` | `1.875rem` | `h2` |
| `--nv-font-size-4xl` | `2.25rem` | `h1` |
| `--nv-line-height-tight` | `1.25` | `h1` から `h6` の見出し |
| `--nv-line-height-normal` | `1.6` | `body` の本文 |
| `--nv-font-weight-medium` | `500` | `label` / `button` / `.nv-nav` / `.nv-breadcrumb` の現在地 / `.nv-pagination` の現在地 / `details > summary` / `.nv-field-error` |
| `--nv-font-weight-semibold` | `600` | `h1` から `h6` / `strong` / `legend` / `thead th` / `.nv-badge` |

### Spacing

| トークン | 既定値 | 用途・consumer |
|---|---|---|
| `--nv-space-1` | `0.25rem` | `li` の間隔 / `.nv-badge` / `.nv-nav` / `.nv-pagination` の gap |
| `--nv-space-2` | `0.5rem` | `figcaption` / `.nv-stack-sm` / `.nv-cluster` の gap / label と control の間隔 / button の横 padding / caption と table の間隔 |
| `--nv-space-3` | `0.75rem` | `th` / `td` / `.nv-notice` / `.nv-nav` の link / `details > summary` の padding |
| `--nv-space-4` | `1rem` | 見出し・段落・リスト・`pre`・`blockquote`・`figure` の余白 / `.nv-stack` / `.nv-cluster` / `.nv-grid` の gap / `.nv-container` と `.nv-container-narrow` の横 padding / `fieldset` / `.nv-field` / button / table / `.nv-notice` / `.nv-breadcrumb` / `.nv-toolbar` / dialog の padding |
| `--nv-space-6` | `1.5rem` | `ul` / `ol` の余白 / `.nv-stack-lg` の gap / `.nv-card` / dialog の header・footer・本文の padding |
| `--nv-space-8` | `2rem` | `hr` の上下 margin |
| `--nv-space-12` | `3rem` | override-only。Core は消費しない |
| `--nv-space-16` | `4rem` | override-only。Core は消費しない |

### Border / Radius

| トークン | 既定値 | 用途・consumer |
|---|---|---|
| `--nv-border-width` | `1px` | `code` / `pre` / `kbd` / `hr` / form controls / `button` / table の cell / `.nv-card` / `.nv-badge` / `.nv-notice` / `.nv-nav` / `.nv-pagination` / `.nv-toolbar` / `details` / `dialog` / `[popover]` の境界線 |
| `--nv-radius-sm` | `0.25rem` | `a` / `code` / `kbd` / `mark` の角丸 |
| `--nv-radius-md` | `0.5rem` | `pre` / form controls / `button` / `.nv-notice` / `.nv-nav` / `.nv-pagination` / `.nv-toolbar` / `details` / `[popover]` の角丸 |
| `--nv-radius-lg` | `0.75rem` | `.nv-card` / `dialog` の角丸 |
| `--nv-radius-full` | `999px` | `.nv-badge` / `progress` の角丸 |

### Motion

| トークン | 既定値 | 用途・consumer |
|---|---|---|
| `--nv-duration-fast` | `120ms` | link・button・summary・form controls・popover・dialog の transition と、summary の chevron の回転 |
| `--nv-duration-normal` | `180ms` | `dialog` / `::backdrop` / `[popover]` の enter・exit |
| `--nv-ease-standard` | `cubic-bezier(0.2, 0, 0, 1)` | 上記すべての transition の easing |
| `--nv-ease-emphasized` | `cubic-bezier(0.3, 0, 0.2, 1)` | override-only。Core は消費しない |

`prefers-reduced-motion: reduce` では、`70-motion.css` が `:root` の `--nv-duration-fast` と `--nv-duration-normal` を `0.01ms` に上書きし、ホストの motion を無効化せずに Nativum の transition だけを実質停止する。

### Sizing

| トークン | 既定値 | 用途・consumer |
|---|---|---|
| `--nv-control-height-sm` | `1.75rem` | override-only。Core は消費しない |
| `--nv-control-height` | `2.25rem` | form controls / `button` / `.nv-pagination` の最小高さ |
| `--nv-control-height-lg` | `2.75rem` | override-only。Core は消費しない |

### Layout

| トークン | 既定値 | 用途・consumer |
|---|---|---|
| `--nv-content-width` | `64rem` | `.nv-container` の最大幅 |
| `--nv-narrow-width` | `40rem` | `.nv-container-narrow` の最大幅 |
| `--nv-grid-min` | `16rem` | `.nv-grid` の `minmax` 最小幅 |

### Focus

| トークン | 既定値 | 用途・consumer |
|---|---|---|
| `--nv-focus-ring-width` | `0.125rem` | グローバルの `:focus-visible` の outline 幅 |
| `--nv-focus-ring-offset` | `0.125rem` | グローバルの `:focus-visible` の outline-offset |

### Shadow

| トークン | ライト | ダーク | 用途・consumer |
|---|---|---|---|
| `--nv-shadow-sm` | `0 1px 2px rgb(15 15 20 / 0.06)` | `0 1px 2px rgb(0 0 0 / 0.55), 0 0 0 1px rgb(255 255 255 / 0.08)` | `.nv-card` の影 |
| `--nv-shadow-md` | `0 2px 6px rgb(15 15 20 / 0.08), 0 8px 24px rgb(15 15 20 / 0.08)` | `0 2px 6px rgb(0 0 0 / 0.5), 0 8px 24px rgb(0 0 0 / 0.4), 0 0 0 1px rgb(255 255 255 / 0.08)` | override-only。Core は消費しない |
| `--nv-shadow-lg` | `0 4px 12px rgb(15 15 20 / 0.1), 0 16px 48px rgb(15 15 20 / 0.12)` | `0 4px 12px rgb(0 0 0 / 0.55), 0 16px 48px rgb(0 0 0 / 0.45), 0 0 0 1px rgb(255 255 255 / 0.12)` | `dialog` / `[popover]` の影 |

### Color

| トークン | ライト | ダーク | 用途・consumer |
|---|---|---|---|
| `--nv-color-bg` | `#f7f7f8` | `#101014` | `body` の背景 |
| `--nv-color-surface` | `#ffffff` | `#18181d` | `button` / form controls / `.nv-card` / `.nv-nav` / `.nv-pagination` / `.nv-toolbar` / `details` / `dialog` / `[popover]` の面 |
| `--nv-color-subtle` | `#ededf1` | `#222229` | `code` / `pre` / `kbd` / button の hover / striped table の行 / `.nv-badge` / disabled な control の背景 |
| `--nv-color-text` | `#17171c` | `#ececf1` | `body` と form controls の基本文字色 |
| `--nv-color-text-muted` | `#62626e` | `#9c9ca9` | `small` / `blockquote` / `figcaption` / placeholder / `.nv-field-hint` / `caption` / `thead th` / `.nv-breadcrumb` / `.nv-pagination` / `.nv-text-muted` |
| `--nv-color-border` | `#e2e2e8` | `#2a2a32` | `code` / `pre` / `hr` / `fieldset` / table の cell / table row の hover / button の active |
| `--nv-color-border-strong` | `#c9c9d2` | `#3b3b45` | `kbd` / `blockquote` / form controls / `button` / `thead th` / `.nv-badge` / `.nv-notice` / `.nv-pagination` / `dialog` / `[popover]` の強い境界線 |
| `--nv-color-primary` | `#1d4ed8` | `#7c9fff` | `:focus-visible` の outline / form controls の focus / `.nv-primary` / `.nv-badge-primary` / `.nv-notice-info` / `.nv-nav` の現在地 / `.nv-pagination` の現在地 |
| `--nv-color-primary-hover` | `#1e40af` | `#93adff` | `.nv-primary` の hover |
| `--nv-color-primary-active` | `#1e3a8a` | `#628af2` | `.nv-primary` の active |
| `--nv-color-on-primary` | `#ffffff` | `#0d0d10` | `.nv-primary` / `.nv-badge-primary` / `.nv-nav` の現在地 / `.nv-pagination` の現在地の文字色 |
| `--nv-color-danger` | `#dc2626` | `#f06a6a` | `.nv-field-error` / `:user-invalid` と `[aria-invalid="true"]` の境界線 / `.nv-notice-danger` |
| `--nv-color-danger-hover` | `#b91c1c` | `#f08383` | alias 以外に直接の `var()` consumer は無いが、alias `--nv-color-danger-strong-hover` を介して `.nv-danger` の hover・active に到達する |
| `--nv-color-on-danger` | `#ffffff` | `#2a0a0a` | `.nv-danger` / `.nv-badge-danger` の文字色 |
| `--nv-color-success` | `#15803d` | `#3fb950` | `.nv-notice-success` |
| `--nv-color-success-hover` | `#166534` | `#2ea043` | override-only。alias `--nv-color-success-strong-hover` の base |
| `--nv-color-on-success` | `#ffffff` | `#04140a` | `.nv-badge-success` の文字色 |
| `--nv-color-warning` | `#b45309` | `#d29922` | `.nv-notice-warning` |
| `--nv-color-warning-hover` | `#92400e` | `#bb8009` | override-only。alias `--nv-color-warning-strong-hover` の base |
| `--nv-color-on-warning` | `#ffffff` | `#1c1005` | `.nv-badge-warning` の文字色 |
| `--nv-color-danger-strong` | `var(--nv-color-danger)` | alias | `.nv-danger` / `.nv-badge-danger` の背景 |
| `--nv-color-danger-strong-hover` | `var(--nv-color-danger-hover)` | alias | `.nv-danger` の hover・active の背景 |
| `--nv-color-success-strong` | `var(--nv-color-success)` | alias | `.nv-badge-success` の背景 |
| `--nv-color-success-strong-hover` | `var(--nv-color-success-hover)` | alias | override-only。Core は消費しない |
| `--nv-color-warning-strong` | `var(--nv-color-warning)` | alias | `.nv-badge-warning` の背景 |
| `--nv-color-warning-strong-hover` | `var(--nv-color-warning-hover)` | alias | override-only。Core は消費しない |
| `--nv-color-link` | `var(--nv-color-primary)` | alias | `a` の基本色 |
| `--nv-color-link-hover` | `var(--nv-color-primary-hover)` | alias | `a:hover` の色 |
| `--nv-color-selection` | `rgb(29 78 216 / 0.18)` | `rgb(124 159 255 / 0.28)` | `::selection` と `mark` |

### prefers-contrast

`@media (prefers-contrast: more)` では、form control / button などの強い境界線に使う `--nv-color-border-strong` を `#6b6b78` に上書きする。`--nv-color-border` やすべてのUI境界を変更するものではない。通常時の既定値は light が `#c9c9d2`、dark が `#3b3b45` であり、上書きは `:root` / `:root[data-theme="dark"]` / `:root[data-theme="light"]` の3セレクタで `#6b6b78` を適用する。この上書きはユーザー設定時のみ有効で、`data-theme` の specificity より後に置く。token の追加・削除はない（全72 tokenのまま）。

### Other

色ではないが、テーマごとに値が切り替わるトークン。

| トークン | ライト | ダーク | 用途・consumer |
|---|---|---|---|
| `--nv-select-icon` | stroke が `#62626e` のデータ URI | stroke が `#9c9ca9` のデータ URI | `select:not([multiple]):not([size])` の矢印アイコン |

## Alias の関係

次のトークンは独立した値ではなく、base トークンへの `var()` alias である。

- `--nv-color-danger-strong` は `--nv-color-danger` の alias
- `--nv-color-danger-strong-hover` は `--nv-color-danger-hover` の alias
- `--nv-color-success-strong` は `--nv-color-success` の alias
- `--nv-color-success-strong-hover` は `--nv-color-success-hover` の alias
- `--nv-color-warning-strong` は `--nv-color-warning` の alias
- `--nv-color-warning-strong-hover` は `--nv-color-warning-hover` の alias
- `--nv-color-link` は `--nv-color-primary` の alias
- `--nv-color-link-hover` は `--nv-color-primary-hover` の alias

base トークンを上書きすると、alias を参照するすべての consumer が連動して変わる。たとえば `--nv-color-danger` を変更すると、`.nv-danger` ボタン、`.nv-badge-danger`、`.nv-notice-danger`、form の invalid 表示が同じ新しい色に揃う。`--nv-color-danger-strong-hover` は base の `--nv-color-danger-hover` を参照するため、`.nv-danger` の hover・active も `--nv-color-danger-hover` の上書きに追従する。

`-on-*` は「塗りつぶし背景の上に置く文字・アイコンの色」であり、背景色のトークンではない。`--nv-color-on-primary` / `--nv-color-on-danger` / `--nv-color-on-success` / `--nv-color-on-warning` が該当する。badge や塗りつぶしボタンの背景をホストが差し替える場合は、対応する `-on-*` も同時に調整してコントラストを保つ。ダークテーマの `-on-*` は、ダークテーマで明るくなる status 背景に対して濃色の文字を載せる値であり、白背景・淡背景の双方で WCAG AA を満たすように選ばれている。

## Override-only トークン

次の 10 トークンは Core のどの CSS ルールからも消費されない予約トークンである。ホストアプリは自由に上書き・参照してよい。既定値は公開 API の一部であり、削除や改名はしない。

| カテゴリ | トークン | 既定値 | 状態 |
|---|---|---|---|
| Spacing | `--nv-space-12` | `3rem` | Core 未消費 |
| Spacing | `--nv-space-16` | `4rem` | Core 未消費 |
| Motion | `--nv-ease-emphasized` | `cubic-bezier(0.3, 0, 0.2, 1)` | Core 未消費 |
| Sizing | `--nv-control-height-sm` | `1.75rem` | Core 未消費 |
| Sizing | `--nv-control-height-lg` | `2.75rem` | Core 未消費 |
| Shadow | `--nv-shadow-md` | ライトとダークの 2 値 | Core 未消費 |
| Color | `--nv-color-success-hover` | `#166534` / `#2ea043` | Core 未消費。override-only の alias の base |
| Color | `--nv-color-warning-hover` | `#92400e` / `#bb8009` | Core 未消費。override-only の alias の base |
| Color | `--nv-color-success-strong-hover` | `var(--nv-color-success-hover)` | Core 未消費 |
| Color | `--nv-color-warning-strong-hover` | `var(--nv-color-warning-hover)` | Core 未消費 |

`--nv-color-danger-hover` は alias 以外に直接の `var()` consumer を持たないが、Core の `.nv-danger` に消費される alias `--nv-color-danger-strong-hover` の base であるため、この一覧には含めない。`--nv-color-success-hover` と `--nv-color-warning-hover` は、どちらも Core 未消費の override-only alias にしか到達しない。

## ホストでの上書き例

Nativum のトークンは `@layer nativum.tokens` にあるため、ホストアプリはレイヤー外の `:root` で上書きする。レイヤー外の通常宣言はレイヤー内の宣言より優先されるので、読み込み順に関係なくホストの値が使われる。

```css
/* ホストアプリの CSS。nativum.tokens より優先される */
:root {
  --nv-color-primary: #0f766e;
  --nv-color-primary-hover: #115e59;
  --nv-color-primary-active: #134e4a;
  --nv-radius-md: 0.375rem;
}
```

この例では `--nv-color-primary` の変更が `--nv-color-link` の alias を通じて link にも、`:focus-visible`、`.nv-primary`、`.nv-badge-primary`、`.nv-notice-info`、`.nv-nav` の現在地にも波及する。`--nv-radius-lg` のような scale トークンは card と dialog の両方に効くため、単一の component 専用ではない。select の矢印だけを変えるなら `--nv-select-icon`、narrow container だけを変えるなら `--nv-narrow-width` を上書きする。

テーマごとに異なる値を使いたい場合は、Nativum 自身の 4 か所と同じように `:root` と `:root[data-theme="dark"]` / `:root[data-theme="light"]` の双方で宣言する。片方だけを上書きすると、もう一方のテーマでは Nativum の既定値が残る。

## 注意

- `--nv-anchor` はトークンではない。CSS Anchor Positioning 用のページローカルな dashed ident であり、dropdown ごとに wrapper の inline `style` で `--nv-anchor: --actions-menu` のように設定する。値はページ内で一意にする必要があり、token 層には存在しない。
- `--nv-select-icon` はテーマごとに色を焼き込んだ `data:image/svg+xml` のデータ URI でなければならない。remote URL・相対 URL・外部アイコンフォントに置き換えない。上書きする場合も `data:` URI を維持し、ライトとダークの両方に適した stroke 色を指定する。
