# Base

## Purpose

リセットと基本要素の自動スタイル。Nativumでは **クラスを付けなくても** 文書構造（見出し・段落・リスト・リンク・コード・引用・区切り・図）が成立する。`src/10-reset.css`（`@layer nativum.reset`）と `src/30-base.css`（`@layer nativum.base`）が提供する。

## Native primitive

リセット（`src/10-reset.css`）:

- 全要素（`*::before` / `*::after` を含む）に `box-sizing: border-box`
- 全要素の `margin: 0`（UAマージンの平準化）
- `html` の `text-size-adjust: 100%`、`body` の `min-height: 100vh` と antialiased
- `img` / `picture` / `video` / `canvas` / `svg` の `display: block` / `max-width: 100%` / `height: auto`
- `input` / `button` / `textarea` / `select` の `font: inherit`（UA既定フォントの不一致を防ぐ）

ベーススタイル（`src/30-base.css`）は要素セレクタのみで適用され、クラスを要求しない。

### Typography

| 要素 | 自動スタイル |
|---|---|
| `body` | `--nv-font-sans` / `--nv-font-size-md` / `--nv-line-height-normal` / `--nv-color-text` / `--nv-color-bg` |
| `h1`–`h6` | semibold、`--nv-line-height-tight`、`text-wrap: balance`、下部マージン `--nv-space-4`。サイズは `h1` = `--nv-font-size-4xl` … `h6` = `--nv-font-size-md` まで段階的 |
| `p` | 下部マージン `--nv-space-4`、`text-wrap: pretty` |
| `small` | `--nv-font-size-sm` + `--nv-color-text-muted` |
| `strong` | `--nv-font-weight-semibold` |
| `ul` / `ol` | 下部マージン `--nv-space-4` + `padding-inline-start: var(--nv-space-6)` |
| `li` | 下部マージン `--nv-space-1` |
| `dl` | 下部マージン `--nv-space-4` |
| `dt` | `--nv-font-weight-medium` |
| `dd` | `margin-inline-start: var(--nv-space-4)`。連続する `dd + dt` は上マージン `--nv-space-3` |

### Links / Code / 引用 / 区切り / 図

| 要素 | 自動スタイル |
|---|---|
| `a` | `--nv-color-link`（primary由来）+ 下線（thickness `0.06em`、offset `0.15em`）。`:hover` で `--nv-color-link-hover` |
| `code` | `--nv-font-mono`、`0.9em`、subtle背景 + ボーダー + `--nv-radius-sm` + 小さなpadding |
| `pre` | mono、`--nv-font-size-sm`、subtle背景 + ボーダー + `--nv-radius-md`、`--nv-space-4` のpadding、`overflow-x: auto`。内の `code` は背景・ボーダー・paddingなし |
| `kbd` | mono、`0.85em`、subtle背景 + 強ボーダー + 太い下ボーダー（キーキャップ風） |
| `blockquote` | 開始側ボーダー `0.1875rem solid var(--nv-color-border-strong)` + `--nv-space-4` のinline padding + `--nv-color-text-muted` |
| `hr` | `border-block-start: var(--nv-border-width) solid var(--nv-color-border)`、上下 `--nv-space-8` |
| `mark` | `--nv-color-selection` 背景 + `--nv-radius-sm` + inline padding |
| `figure` | 下部マージン `--nv-space-4` |
| `figcaption` | `--nv-font-size-sm` + `--nv-color-text-muted` + 上マージン `--nv-space-2` |

### Focus / Selection

- `:focus-visible`（全要素グローバル）: `outline: var(--nv-focus-ring-width) solid var(--nv-color-primary)` + `--nv-focus-ring-offset`。`forced-colors: active` では `outline-color: Highlight`
- `::selection`: `--nv-color-selection` 背景

base の適用にクラス付与は不要。個別要素を `div` 等で再実装しない（Anti-patterns参照）。

## Required markup

意味的HTMLを書くだけでよい。

```html
<main class="nv-container">
  <h1>Request management</h1>
  <p>本文の段落。<small>補足は muted 色になる</small></p>
  <p>キー入力は <kbd>Cmd</kbd> + <kbd>S</kbd>、コードは <code>invoice.save()</code> を使う。</p>
  <blockquote>Use the platform. Do not reimplement it.</blockquote>
  <hr>
  <figure>
    <img src="/diagram.svg" alt="リクエスト処理フロー">
    <figcaption>図1: 処理フロー</figcaption>
  </figure>

  <dl>
    <dt>Status</dt>
    <dd>Active</dd>
    <dt>Owner</dt>
    <dd>Hanako Tanaka</dd>
  </dl>
</main>
```

## Optional classes

base / reset 自体はクラスを提供しない。レイアウトが必要な場合は `nv-container` / `nv-stack` / `nv-cluster` などの layout primitive を併用する。要素の見た目を変えるutilityは `nv-visually-hidden` / `nv-text-muted` の2つだけである（`docs/components/utilities.md`）。

## Supported interactions

- base / reset はinteractionを追加しない。リンクのhover色、`:focus-visible` のリング、`::selection` の色のみを扱う
- フォーカス順序・キーボード操作・リンク遷移はブラウザ標準のまま機能する

## Accessibility

- 見出しの階層は文書構造どおり（`h1` → `h2` → …）に保つ。見た目のサイズ合わせで階層を飛ばさない（サイズを変えたい場合はトークン上書きかセマンティックな構造で表現する）
- `:focus-visible` リングは削除しない。ホストアプリが上書きする場合もコントラスト3:1以上の可視フォーカスを提供する
- `a` の下線は初期状態から常に描画される（色だけに依存しない識別）
- `blockquote` の引用元や `figure` の説明は、`cite` / `figcaption` など意味に対応する要素で補う

## Progressive enhancements

- `text-wrap: balance`（見出し）と `text-wrap: pretty`（本文）は非対応環境では単に無視される（改行品質以外は従来動作）
- `forced-colors: active` でフォーカスリングが `Highlight` 色に追従する

## Fallback behavior

- リセットはUA差の平準化のみ。CSSが読み込まれない環境ではUA既定のマージン・フォントに戻るが、コンテンツ・リンク・フォーカス順序はすべて機能する
- `::selection` / `mark` の色は装飾であり、失われても情報量は変わらない

## Examples

見出し・強調・補足・リンクを意味的HTMLだけで組む:

```html
<article>
  <h2>請求書</h2>
  <p>金額は <strong>12,000円</strong> です。<small>税抜</small></p>
  <p><a href="/invoices/42">請求書を開く</a></p>
</article>
```

## Anti-patterns

- `div` + クリックハンドラでリンク・見出しを再実装する（`a` / `h1`–`h6` を使う）
- リセットを打ち消すために `!important` を使う（layer外のホストCSSが自動的に優先するため不要）
- `img` に毎回 `max-width` のインラインスタイルを書く（リセット済み）
- グローバル `:focus-visible` を `outline: none` で消す
- 見出しの見た目だけを変えるために階層を飛ばす（`h2` を `h5` で表現する等）
