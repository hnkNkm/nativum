# Utilities

## 目的

どのコンポーネントにも属さない単機能のクラスを2つだけ提供する。視覚的に隠すがアクセシビリティツリーには残すテキスト、補助テキストの色。この2つで完結しており、Nativumはutility frameworkではない。

## ネイティブprimitive

- 専用のHTML要素・属性はない。既存の要素に付与する表示クラス
- `<span>` (`nv-visually-hidden` の典型的な付与先)
- 誰からも隠す場合のネイティブ手段は `hidden` 属性 (`nv-visually-hidden` では代替できない)

## Required markup

```html
<button commandfor="settings" command="close">
  <span aria-hidden="true">×</span>
  <span class="nv-visually-hidden">設定ダイアログを閉じる</span>
</button>

<p class="nv-text-muted">補助的な説明テキスト</p>
```

## Nativum classes

このSkillの references/ に記載されたもののみ:

- `nv-visually-hidden` — 視覚的に隠す (clip + 1px四方 + `overflow: hidden`)。`display: none` ではないためアクセシビリティツリーには残る
- `nv-text-muted` — 文字色を `var(--nv-color-text-muted)` にする (light / dark はトークンが切り替える)

これらのクラスはNativumのcascade layerの最後 (`nativum.utilities`) に置かれ、他のすべてのNativumレイヤーより優先される。Nativumはレイヤー外のCSSを持たないため、ホストアプリのレイヤー外CSSはこれらに優先する。

```html
<a href="#top">
  上へ戻る
  <span class="nv-visually-hidden">(ページ先頭へ移動します)</span>
</a>
```

## 動作 (ネイティブのinteraction)

- utility自体にinteractionはない。付与先の要素のネイティブ動作がそのまま機能する
- `nv-visually-hidden` は要素を消さない。フォーカス可能な要素に付与するとフォーカスだけが見えない状態になる
- `nv-visually-hidden` のテキストでアイコンのみのコントロールに名前を付ける場合は、装飾のグリフ (「×」など) に `aria-hidden="true"` を付け、名前の一部として読み上げられないようにする

## フォールバック

- 静的なCSS宣言のみ。CSSなしでは `nv-visually-hidden` のテキストも通常のテキストとして表示される
- `nv-text-muted` は `light-dark()` 非対応環境でも静的なlight値のトークンが使われる

## Anti-patterns

- 2つ以外のutilityクラスを発明する (spacing / margin / padding / 配置 / 幅のクラスは存在しない。`nv-text-center` も `nv-sr-only` も存在しない。スクリーンリーダー専用テキストは `nv-visually-hidden`)
- 誰にも見せない内容を `nv-visually-hidden` で隠す (ネイティブの `hidden` 属性を使うか、出力しない)
- `nv-visually-hidden` の中に `<a>` / `<button>` / 入力などフォーカス可能な要素を置く (フォーカス時に表示するskip link用スタイルはない)
- `nv-visually-hidden` の代わりに `display: none` / `visibility: hidden` で「スクリーンリーダー用テキスト」を作る (アクセシビリティツリーから消える)
- クラスがあるのにインラインstyleで文字色を再実装する (`nv-text-muted` を使う)
- `nv-text-muted` だけで状態 (エラー・無効など) を伝える (可視テキストとネイティブ属性を使う)
- utilityクラスの組み合わせでレイアウトを組む (`nv-stack` / `nv-cluster` / `nv-grid` を使う)

## 詳細

この Skill 内の該当 section が正本。
