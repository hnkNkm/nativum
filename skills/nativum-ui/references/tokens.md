# Design Tokens — Agent向け

Nativum 0.3.1 の design token の正本。**このファイルに無い `--nv-*` token は存在しない。** token 名を推測して生成しない。

token の既定値は `@layer nativum.tokens` の `:root` で宣言される公開 API である。例外は `prefers-reduced-motion: reduce` 時の `--nv-duration-fast` と `--nv-duration-normal` で、motion 層が `0.01ms` に上書きする (後述)。ホストアプリはレイヤー外の `:root` で上書きでき、Nativum はレイヤー外の CSS を持たないため、ホストの通常宣言は常に token 層より優先される。

## テーマモデル

色 token のうち 21 の実値は次の 4 か所で宣言される。8 つの alias (danger / success / warning の `-strong` と `-strong-hover`、`link` と `link-hover`) は `:root` だけで宣言され、テーマブロックには現れない。色以外の token は `:root` を基本とし、影と `--nv-select-icon` はテーマ別に、motion の duration 2 token は reduced-motion 時に上書きされる (後述)。

| 宣言箇所 | セレクタ | 役割 |
|---|---|---|
| 静的ライト | `:root` | `light-dark()` 非対応環境を含む全環境のフォールバック |
| 自動テーマ | `@supports (color: light-dark(#000, #fff))` 内の `:root` | 色 token を `light-dark()` にし、`data-theme` が無い場合に OS 設定へ追従 |
| 強制ダーク | `:root[data-theme="dark"]` | `color-scheme: dark` と静的ダーク値。色は OS 設定より優先され、影とアイコンは OS ダーク時と同じ値 |
| 強制ライト | `:root[data-theme="light"]` | `color-scheme: light` と静的ライト値。色は OS 設定より優先され、影とアイコンは OS ダーク用 media block の対象外 |

`light-dark()` は `<color>` 専用である。影の token と select の矢印 (`--nv-select-icon`) は `light-dark()` で表現できないため、2 つの `data-theme` ブロックと `@media (prefers-color-scheme: dark)` の `:root:not([data-theme="light"])` で明示的に再宣言される。色は `data-theme` が specificity により OS 設定と `light-dark()` の自動値より優先される。影と `--nv-select-icon` は、OS ダーク用の `:root:not([data-theme="light"])` が `:root[data-theme="dark"]` と同じ specificity で同じダーク値を持つため、`data-theme` の有無で見た目は変わらない。`data-theme="light"` は OS ダーク用の media block から除外される。

## Token 一覧

以下が全 72 token である。`override-only` は Core が `var()` で直接消費しない予約 token を意味する。

### Typography

| トークン | 既定値 | 用途 |
|---|---|---|
| `--nv-font-sans` | `system-ui` を先頭とする system font stack | `body` |
| `--nv-font-mono` | `ui-monospace` を先頭とする monospace stack | `code` / `pre` / `kbd` |
| `--nv-font-size-xs` | `0.75rem` | field hint / field error / badge / table header |
| `--nv-font-size-sm` | `0.875rem` | small text / label / form controls / button / table / notice / nav / breadcrumb / pagination / summary |
| `--nv-font-size-md` | `1rem` | `body` / `h6` |
| `--nv-font-size-lg` | `1.125rem` | `h5` |
| `--nv-font-size-xl` | `1.25rem` | `h4` |
| `--nv-font-size-2xl` | `1.5rem` | `h3` |
| `--nv-font-size-3xl` | `1.875rem` | `h2` |
| `--nv-font-size-4xl` | `2.25rem` | `h1` |
| `--nv-line-height-tight` | `1.25` | 見出し |
| `--nv-line-height-normal` | `1.6` | 本文 |
| `--nv-font-weight-medium` | `500` | label / button / nav / breadcrumb の現在地 / pagination の現在地 / summary / field error |
| `--nv-font-weight-semibold` | `600` | 見出し / `strong` / `legend` / table header / badge |

### Spacing

| トークン | 既定値 | 用途 |
|---|---|---|
| `--nv-space-1` | `0.25rem` | list item の間隔 / badge / nav / pagination の gap |
| `--nv-space-2` | `0.5rem` | `.nv-stack-sm` / `.nv-cluster` の gap / label と control の間隔 / button の横 padding |
| `--nv-space-3` | `0.75rem` | table cell / notice / nav link / summary の padding |
| `--nv-space-4` | `1rem` | 見出し・段落・リストの余白 / stack・cluster・grid の gap / container の横 padding / fieldset・field・button・table・notice・breadcrumb・toolbar・dialog の padding |
| `--nv-space-6` | `1.5rem` | リストの余白 / `.nv-stack-lg` の gap / card と dialog の padding |
| `--nv-space-8` | `2rem` | `hr` の上下 margin |
| `--nv-space-12` | `3rem` | override-only |
| `--nv-space-16` | `4rem` | override-only |

### Border / Radius

| トークン | 既定値 | 用途 |
|---|---|---|
| `--nv-border-width` | `1px` | code・form control・button・table cell・card・badge・notice・nav・pagination・toolbar・details・dialog・popover の境界線 |
| `--nv-radius-sm` | `0.25rem` | link / inline code / kbd / mark |
| `--nv-radius-md` | `0.5rem` | pre / form control / button / notice / nav / pagination / toolbar / details / popover |
| `--nv-radius-lg` | `0.75rem` | card / dialog |
| `--nv-radius-full` | `999px` | badge / progress |

### Motion

| トークン | 既定値 | 用途 |
|---|---|---|
| `--nv-duration-fast` | `120ms` | 通常の transition と summary の chevron |
| `--nv-duration-normal` | `180ms` | dialog / backdrop / popover の enter・exit |
| `--nv-ease-standard` | `cubic-bezier(0.2, 0, 0, 1)` | 全 transition の easing |
| `--nv-ease-emphasized` | `cubic-bezier(0.3, 0, 0.2, 1)` | override-only |

`prefers-reduced-motion: reduce` では motion 層が `:root` の `--nv-duration-fast` と `--nv-duration-normal` を `0.01ms` に上書きする。ホストの motion は無効化しない。

### Sizing

| トークン | 既定値 | 用途 |
|---|---|---|
| `--nv-control-height-sm` | `1.75rem` | override-only |
| `--nv-control-height` | `2.25rem` | form control / button / pagination の最小高さ |
| `--nv-control-height-lg` | `2.75rem` | override-only |

### Layout

| トークン | 既定値 | 用途 |
|---|---|---|
| `--nv-content-width` | `64rem` | `.nv-container` の最大幅 |
| `--nv-narrow-width` | `40rem` | `.nv-container-narrow` の最大幅 |
| `--nv-grid-min` | `16rem` | `.nv-grid` の最小列幅 |

### Focus

| トークン | 既定値 | 用途 |
|---|---|---|
| `--nv-focus-ring-width` | `0.125rem` | `:focus-visible` の outline 幅 |
| `--nv-focus-ring-offset` | `0.125rem` | `:focus-visible` の outline-offset |

### Shadow

| トークン | ライト | ダーク | 用途 |
|---|---|---|---|
| `--nv-shadow-sm` | `0 1px 2px rgb(15 15 20 / 0.06)` | `0 1px 2px rgb(0 0 0 / 0.55), 0 0 0 1px rgb(255 255 255 / 0.08)` | card |
| `--nv-shadow-md` | `0 2px 6px rgb(15 15 20 / 0.08), 0 8px 24px rgb(15 15 20 / 0.08)` | `0 2px 6px rgb(0 0 0 / 0.5), 0 8px 24px rgb(0 0 0 / 0.4), 0 0 0 1px rgb(255 255 255 / 0.08)` | override-only |
| `--nv-shadow-lg` | `0 4px 12px rgb(15 15 20 / 0.1), 0 16px 48px rgb(15 15 20 / 0.12)` | `0 4px 12px rgb(0 0 0 / 0.55), 0 16px 48px rgb(0 0 0 / 0.45), 0 0 0 1px rgb(255 255 255 / 0.12)` | dialog / popover |

### Color

| トークン | ライト | ダーク | 用途 |
|---|---|---|---|
| `--nv-color-bg` | `#f7f7f8` | `#101014` | ページ背景 |
| `--nv-color-surface` | `#ffffff` | `#18181d` | button / form control / card / nav / pagination / toolbar / details / dialog / popover の面 |
| `--nv-color-subtle` | `#ededf1` | `#222229` | inline code / button hover / striped row / badge / disabled control |
| `--nv-color-text` | `#17171c` | `#ececf1` | 基本文字色 |
| `--nv-color-text-muted` | `#62626e` | `#9c9ca9` | 補助テキスト / placeholder / field hint / caption / table header / breadcrumb / pagination |
| `--nv-color-border` | `#e2e2e8` | `#2a2a32` | code・hr・fieldset・table cell・table row hover・button active の境界線 |
| `--nv-color-border-strong` | `#c9c9d2` | `#3b3b45` | kbd / blockquote / form control / button / table header / badge / notice / pagination / dialog / popover の強い境界線 |
| `--nv-color-primary` | `#1d4ed8` | `#7c9fff` | focus ring / form focus / primary button / badge-primary / notice-info / nav と pagination の現在地 |
| `--nv-color-primary-hover` | `#1e40af` | `#93adff` | primary button の hover |
| `--nv-color-primary-active` | `#1e3a8a` | `#628af2` | primary button の active |
| `--nv-color-on-primary` | `#ffffff` | `#0d0d10` | primary button / badge-primary / nav と pagination の現在地の文字色 |
| `--nv-color-danger` | `#dc2626` | `#f06a6a` | field error / invalid border / notice-danger |
| `--nv-color-danger-hover` | `#b91c1c` | `#f08383` | alias 以外に直接の consumer は無いが、alias `--nv-color-danger-strong-hover` 経由で danger button の hover・active に到達 |
| `--nv-color-on-danger` | `#ffffff` | `#2a0a0a` | danger button / badge-danger の文字色 |
| `--nv-color-success` | `#15803d` | `#3fb950` | notice-success |
| `--nv-color-success-hover` | `#166534` | `#2ea043` | override-only。override-only alias の base |
| `--nv-color-on-success` | `#ffffff` | `#04140a` | badge-success の文字色 |
| `--nv-color-warning` | `#b45309` | `#d29922` | notice-warning |
| `--nv-color-warning-hover` | `#92400e` | `#bb8009` | override-only。override-only alias の base |
| `--nv-color-on-warning` | `#ffffff` | `#1c1005` | badge-warning の文字色 |
| `--nv-color-danger-strong` | `var(--nv-color-danger)` | alias | danger button / badge-danger の背景 |
| `--nv-color-danger-strong-hover` | `var(--nv-color-danger-hover)` | alias | danger button の hover・active の背景 |
| `--nv-color-success-strong` | `var(--nv-color-success)` | alias | badge-success の背景 |
| `--nv-color-success-strong-hover` | `var(--nv-color-success-hover)` | alias | override-only |
| `--nv-color-warning-strong` | `var(--nv-color-warning)` | alias | badge-warning の背景 |
| `--nv-color-warning-strong-hover` | `var(--nv-color-warning-hover)` | alias | override-only |
| `--nv-color-link` | `var(--nv-color-primary)` | alias | link |
| `--nv-color-link-hover` | `var(--nv-color-primary-hover)` | alias | link hover |
| `--nv-color-selection` | `rgb(29 78 216 / 0.18)` | `rgb(124 159 255 / 0.28)` | `::selection` / `mark` |

### prefers-contrast

`@media (prefers-contrast: more)` では、form control / button などの強い境界線に使う `--nv-color-border-strong` を `#6b6b78` に上書きする。`--nv-color-border` やすべてのUI境界を変更するものではない。通常時の既定値は light が `#c9c9d2`、dark が `#3b3b45` であり、上書きは `:root` / `:root[data-theme="dark"]` / `:root[data-theme="light"]` の3セレクタで `#6b6b78` を適用する。この上書きはユーザー設定時のみ有効で、`data-theme` の specificity より後に置く。token の追加・削除はない (全72 tokenのまま)。

### Other

色ではないが、テーマで切り替わる token。

| トークン | ライト | ダーク | 用途 |
|---|---|---|---|
| `--nv-select-icon` | stroke が `#62626e` のデータ URI | stroke が `#9c9ca9` のデータ URI | select の矢印 |

## Alias

- `--nv-color-danger-strong` / `--nv-color-danger-strong-hover` は `--nv-color-danger` / `--nv-color-danger-hover` の alias
- `--nv-color-success-strong` / `--nv-color-success-strong-hover` は `--nv-color-success` / `--nv-color-success-hover` の alias
- `--nv-color-warning-strong` / `--nv-color-warning-strong-hover` は `--nv-color-warning` / `--nv-color-warning-hover` の alias
- `--nv-color-link` / `--nv-color-link-hover` は `--nv-color-primary` / `--nv-color-primary-hover` の alias

base の status token を上書きすると、alias を通じて danger button・badge・notice・invalid border などすべての consumer が連動する。`-on-*` は塗りつぶし背景の上の文字色であり、背景 token ではない。背景を差し替えるときは対応する `-on-*` も調整する。ダークテーマの `-on-*` は明るい status 背景に濃色文字を載せる値である。

## Override-only

次の 10 token は Core のどの CSS ルールからも消費されない。ホストは上書き・参照してよい。

- `--nv-space-12` / `--nv-space-16`
- `--nv-ease-emphasized`
- `--nv-control-height-sm` / `--nv-control-height-lg`
- `--nv-shadow-md`
- `--nv-color-success-hover` / `--nv-color-warning-hover`
- `--nv-color-success-strong-hover` / `--nv-color-warning-strong-hover`

`--nv-color-danger-hover` は alias 以外に直接の consumer を持たないが、Core が消費する alias `--nv-color-danger-strong-hover` の base であるため、この一覧には含めない。`--nv-color-success-hover` と `--nv-color-warning-hover` は Core 未消費の override-only alias にしか到達しない。

## Host override

レイヤー外の `:root` で上書きする。Nativum の token はレイヤー内にあるため、読み込み順に関係なくホストの通常宣言が優先される。

```css
:root {
  --nv-color-primary: #0f766e;
  --nv-color-primary-hover: #115e59;
  --nv-radius-md: 0.375rem;
}
```

primary の上書きは alias を通じて link・focus ring・primary button・badge-primary・notice-info・nav の現在地に波及する。`--nv-radius-md` のような scale token は複数の component に効く。単一の対象を変えるなら `--nv-select-icon` (select の矢印) や `--nv-narrow-width` (narrow container) を使う。テーマ別に変える値は `:root` と `:root[data-theme="dark"]` / `:root[data-theme="light"]` の両方で宣言する。

## Anti-patterns

- このファイルに無い `--nv-*` 名を発明する (実在しない token を `var()` で参照する)。token 名は推測しない
- `--nv-anchor` を token として扱う。これは page-local な dashed ident であり、dropdown ごとに inline `style` で設定する非 token である
- `--nv-select-icon` を remote URL・相対 URL・外部 icon font に置き換える。`data:image/svg+xml` のデータ URI を維持する
- base の status token を上書きして `-on-*` を調整しない (コントラストが崩れる)
- `-strong` を base と独立した色として扱う。alias であることを忘れて両方を別々に上書きしない
- テーマ別に変わる値を `:root` だけで上書きし、`data-theme` 側を放置する

## 詳細

このファイルが token の正本。ここに無い token は存在しない。
