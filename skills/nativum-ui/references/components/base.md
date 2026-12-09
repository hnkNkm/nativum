# Base

## 目的

リセットと基本要素の自動スタイル。クラスを付けなくても文書構造 (見出し・段落・リスト・リンク・コード・引用・区切り・図) が成立する。`nativum.css` の `nativum.reset` / `nativum.base` 層が提供する。

## ネイティブprimitive

リセット (`nativum.reset` 層):

- 全要素 (`*::before` / `*::after` を含む) に `box-sizing: border-box`
- 全要素の `margin: 0`
- `html` の `text-size-adjust: 100%`、`body` の `min-height: 100vh` と antialiased
- `img` / `picture` / `video` / `canvas` / `svg` の `display: block` / `max-width: 100%` / `height: auto`
- `input` / `button` / `textarea` / `select` の `font: inherit`

ベーススタイル (`nativum.base` 層) は要素セレクタのみで適用され、クラスを要求しない。

## Required markup

意味的HTMLを書くだけでよい (`nv-*` クラスはレイアウト目的でのみ併用する)。

```html
<main class="nv-container">
  <h1>Request management</h1>
  <p>本文の段落。<small>補足は muted 色になる</small></p>
  <p>キー入力は <kbd>Cmd</kbd> + <kbd>S</kbd>、コードは <code>invoice.save()</code>。</p>
  <blockquote>Use the platform. Do not reimplement it.</blockquote>
  <dl>
    <dt>Status</dt>
    <dd>Active</dd>
    <dt>Owner</dt>
    <dd>Hanako Tanaka</dd>
  </dl>
</main>
```

## Nativum classes

base / reset はクラスを提供しない。以下は要素セレクタによる自動スタイルである。

| 要素 | 自動スタイル |
|---|---|
| `body` | `--nv-font-sans` / `--nv-font-size-md` / `--nv-line-height-normal` / `--nv-color-text` / `--nv-color-bg` |
| `h1`–`h6` | semibold + `--nv-line-height-tight` + `text-wrap: balance` + 下部マージン `--nv-space-4`。サイズは `--nv-font-size-4xl` (h1) … `--nv-font-size-md` (h6) |
| `p` | `text-wrap: pretty` + 下部マージン `--nv-space-4` |
| `small` | `--nv-font-size-sm` + muted色 |
| `strong` | `--nv-font-weight-semibold` |
| `ul` / `ol` | 下部マージン + `padding-inline-start: var(--nv-space-6)` |
| `li` | 下部マージン `--nv-space-1` |
| `dl` | 下部マージン `--nv-space-4` |
| `dt` | `--nv-font-weight-medium` |
| `dd` | `margin-inline-start: var(--nv-space-4)`。連続する `dd + dt` は上マージン `--nv-space-3` |
| `a` | `--nv-color-link` + 下線 (hoverで `--nv-color-link-hover`) |
| `code` / `pre` / `kbd` | mono + subtle背景 + 角丸 (`pre code` は装飾解除) |
| `blockquote` | 開始側ボーダー + muted色 |
| `hr` | 細ボーダー + 上下 `--nv-space-8` |
| `mark` | `--nv-color-selection` 背景 |
| `figure` / `figcaption` | 下部マージン / muted小テキスト |
| `:focus-visible` (全要素) | `outline: var(--nv-focus-ring-width) solid var(--nv-color-primary)` |
| `::selection` | `--nv-color-selection` 背景 |

## 動作 (ネイティブのinteraction)

- リンクはhoverで `--nv-color-link-hover` に変わり、常に下線を持つ
- `:focus-visible` のリングはキーボード操作時に表示される
- フォーカス順序・キーボード操作・リンク遷移はブラウザ標準のまま機能する

## Accessibility

- 見出し階層を飛ばさない (サイズ目的で `h2` を `h5` にしない)
- グローバル `:focus-visible` リングを `outline: none` で消さない
- `a` は常に下線付き (色のみに依存しない識別)

## フォールバック

- CSSなしではUA既定のマージン・フォントに戻るが、コンテンツ・リンク・フォーカス順序は全て機能する
- `text-wrap: balance` / `pretty` 非対応環境では単に無視される

## Anti-patterns

- `div` + クリックハンドラでリンク・見出しを再実装する
- リセット打ち消しに `!important` を使う (layer外CSSが自動優先するため不要)
- `img` へ `max-width` のインライン指定を繰り返す (リセット済み)
- グローバル `:focus-visible` を `outline: none` で消す

## 詳細

この Skill 内の該当 section が正本。
