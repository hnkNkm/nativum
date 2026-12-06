# Utilities

## Purpose

どのコンポーネントにも属さない、ごく小さな単機能のクラスを2つだけ提供する。視覚的に隠すがアクセシビリティツリーには残すテキスト（`nv-visually-hidden`）と、補助テキストの色（`nv-text-muted`）である。この2つで完結しており、Nativumは任意のスタイルを `nv-*` クラスで組み立てる「utility framework」ではない。

## Native primitive

専用のHTML要素や属性は存在しない。utilityは既存の要素に付与する純粋な表示クラスである。

- `<span>`（`nv-visually-hidden` の典型的な付与先。ボタンやリンクの中の補足テキスト）
- `<p>` / `<span>` / `<small>` などのテキスト要素（`nv-text-muted`）
- 視覚・支援技術の両方から隠したい場合のネイティブ手段は `hidden` 属性である（`nv-visually-hidden` では代替できない）

## Required markup

対象の要素にクラスを付与するだけでよい。ボタンやリンクの意味は変えず、補足テキストのみを追加する。

```html
<button commandfor="settings" command="close">
  <span aria-hidden="true">×</span>
  <span class="nv-visually-hidden">設定ダイアログを閉じる</span>
</button>

<p class="nv-text-muted">補助的な説明テキスト</p>
```

## Optional classes

`src/60-components.css` の `@layer nativum.utilities` に存在するクラスのみを使用する。

- `nv-visually-hidden` — 視覚的に隠す（`position: absolute` / `width: 1px` / `height: 1px` / `padding: 0` / `margin: -1px` / `overflow: hidden` / `clip: rect(0 0 0 0)` / `clip-path: inset(50%)` / `white-space: nowrap` / `border: 0`）。`display: none` や `visibility: hidden` は使わないため、アクセシビリティツリーには残る
- `nv-text-muted` — 文字色を `var(--nv-color-text-muted)` にする。light / dark の切り替えはトークン側（`src/20-tokens.css`）が行う

`@layer nativum.utilities` は `src/00-layer.css` で宣言されたレイヤー順の最後であり、これらのクラスは他のすべてのNativumレイヤー（reset / tokens / base / layout / forms / components / motion）より優先される。Nativumはレイヤー外のCSSを持たないため、ホストアプリのレイヤー外CSSは引き続きこれらに優先する。

```html
<span class="nv-visually-hidden">補足テキスト</span>
<p class="nv-text-muted">補助テキスト</p>
```

## Supported interactions

- utility自体にinteractionはない。付与先の要素のネイティブ動作（クリック・フォーカス・キーボード操作）がそのまま機能する
- `nv-visually-hidden` を付与しても要素は消えない。フォーカス可能な要素に付与するとフォーカスだけが見えない状態になる（後述）

## Accessibility

- `nv-visually-hidden` の内容はアクセシビリティツリーに残り、スクリーンリーダーに読み上げられる。アイコンのみのボタンのアクセシブルネームのような、補足テキストに使う
- `nv-visually-hidden` のテキストでアイコンのみのコントロールに名前を付ける場合は、装飾のグリフ（「×」など）に `aria-hidden="true"` を付け、名前の一部として読み上げられないようにする
- 誰からも隠したい内容にはネイティブの `hidden` 属性を使う。`nv-visually-hidden` は「見えないが存在する」ためのクラスである
- `nv-visually-hidden` の内部にフォーカス可能なコントロール（`<a>` / `<button>` / 入力など）を置かない。Nativumはフォーカス時に表示される「skip link」用のスタイルを提供しないため、フォーカスしても何も見えないコントロールになる
- `nv-text-muted` は補助的なテキスト用である。状態（エラー・必須・無効など）を伝える唯一の手段にしない。状態は可視テキストや `aria-invalid` などのネイティブ属性で伝える
- `nv-text-muted` は意味を持たない見た目のクラスである。重要な情報や操作ラベルには使わない

## Progressive enhancements

- 2つのクラスはいずれも静的なCSS宣言のみで、追加のprogressive enhancementは持たない
- `nv-text-muted` の色は `--nv-color-text-muted` トークンを参照し、`light-dark()` に対応した環境ではdark modeでも自動的に切り替わる（`src/20-tokens.css`）

## Fallback behavior

- `nv-visually-hidden` は標準的なCSSプロパティのみで、フォールバックを要しない
- `nv-text-muted` は `light-dark()` 非対応の環境でも、`:root` に定義された静的なlight値の `--nv-color-text-muted` が使われる
- CSSが読み込まれない環境では、`nv-visually-hidden` のテキストはそのまま表示され、通常のテキストとして読める

## Examples

アイコンのみのダイアログ閉じるボタン。装飾の「×」は `aria-hidden="true"` で支援技術から隠し、非表示テキストがアクセシブルネームになる。`commandfor` は `<dialog id="settings">` を指す:

```html
<button commandfor="settings" command="close">
  <span aria-hidden="true">×</span>
  <span class="nv-visually-hidden">設定ダイアログを閉じる</span>
</button>
```

リンクに補足の文脈を加える:

```html
<a href="#top">
  上へ戻る
  <span class="nv-visually-hidden">（ページ先頭へ移動します）</span>
</a>
```

見出しの下の補助テキスト:

```html
<section class="nv-stack-sm">
  <h1>Settings</h1>
  <p class="nv-text-muted">設定の説明</p>
</section>
```

誰からも隠す場合はネイティブの `hidden` 属性を使う:

```html
<p hidden>この文は誰にも表示されない</p>
```

## Anti-patterns

- 上記2つ以外のutilityクラスを発明する（spacing / margin / padding / 配置 / 幅などの `nv-*` クラスは存在しない。`nv-text-center` も `nv-sr-only` も存在しない。スクリーンリーダー専用テキストには `nv-visually-hidden` を使う）
- 誰にも見せるべきでない内容を `nv-visually-hidden` で隠す（誰にも見せない内容は `hidden` 属性を使うか、そもそも出力しない）
- `nv-visually-hidden` の中にリンク・ボタン・入力などのフォーカス可能な要素を置く
- `nv-visually-hidden` の代わりに `display: none` / `visibility: hidden` を使って「スクリーンリーダー用テキスト」を作る（アクセシビリティツリーから消える）
- クラスが存在するのに同等のインラインstyleで再実装する（`style="color: …"` ではなく `nv-text-muted`）
- `nv-text-muted` だけで状態を伝える（エラー・無効などは可視テキストとネイティブ属性で伝える）
- Nativumをutility frameworkとして扱い、レイアウトや見た目をutilityクラスの組み合わせで構成する（レイアウトは `nv-stack` / `nv-cluster` / `nv-grid` などのprimitiveを使う）
