# Browser Capability Policy — Agent向け

Nativumの3段階分類。機能を「必須」「任意」「実験的」に分けて、各primitiveの利用可否を判断するためのガイドライン。

**このファイルは agent 向けの自己完結した分類表であり、リポジトリの browser policy と同じ分類を維持する。** vendor 後もこの Skill 単体で判断できる。

## 3段階分類

### Core — その機能なしではcomponentが成立しないprimitive

Nativumのcomponent API / native interactionの土台として扱うprimitive。未対応環境では各component referenceに記載されたフォールバックへ縮退し、別のJS UI runtimeでNativum component自体を再実装しない。

代表例:

- `<button>` / `<input>` / `<select>` / `<textarea>` / `<label>`
- `<form>` とネイティブ検証属性 (`required` / `minlength` / `type="email"` 等)
- `:user-invalid` と `[aria-invalid="true"]` による検証状態表現
- `<details>` / `<summary>` + `open` 属性 + `name` 属性によるネイティブ排他グループ
- `<dialog>` / `<dialog open>` / `::backdrop`
- Popover API (`[popover]` / `popovertarget` / `popovertargetaction` / `:popover-open`)
- `<table>` / `<caption>` / `<th scope>`
- `<nav>` / `<ol>` / `<ul>` / `<a>` / `aria-current="page"`
- `<output>` (implicit `role="status"`) / `<datalist>` + `list`
- `color-scheme`
- `:focus-visible`
- CSS Grid / Flexbox (`nv-shell` を含む)、CSS Custom Properties、Cascade Layers

**ブラウザbaseline:** Core CSS は2022年以降の evergreen browser を baseline とする。Core のうち `:user-invalid` (Chrome 119 / Safari 16.5) と `<details name>` の排他アコーディオン (Chrome 120 / Safari 17.2) は baseline より後に実装されたが、各component reference のフォールバック (赤ボーダーなしでも検証は機能する / 各 `<details>` は独立 disclosure として開閉できる) により劣化なく動作するため Core のまま扱う。`command` / `commandfor` (Invoker Commands) は Baseline Newly Available (2025-12-12、Chrome 135 / Firefox 144 / Safari 26.2) であり、Core CSS baseline より新しいため Enhancement とする。それ以外の Core CSS primitive は2022年以降の全モダンブラウザで利用可能。

### Enhancement — 利用可能ならUI・positioning・motionを改善するが、なくても利用可能

利用すると外観・positioning・motion等が改善されるが、無くても基本操作とコンテンツが成立する機能。必須動作として独自再実装しない。

代表例:

- `command` / `commandfor` (`show-modal` / `close` / `request-close`) — Dialog の宣言的開閉。未対応では `<dialog open>` + ページ内フォーム
- CSS Anchor Positioning (`anchor-name` / `position-anchor` / `anchor()`)
- CSS Transitions — hover / chevron などの外観改善。`prefers-reduced-motion: no-preference` 時のみ有効
- `@starting-style` — Dialog / Popover の enter アニメーション。未対応では即時表示 (表示と操作は維持される)
- `allow-discrete` transition (`display` / `overlay`) — トップレイヤー要素の enter / exit。未対応プロパティを除いて縮退する
- `accent-color` — checkbox / radio / range / progress。`meter` は対象外
- `light-dark()` (カラートークン。`@supports (color: light-dark(#000, #fff))` ガード内で使用し、ガード外に静的なライト値フォールバックを宣言。未対応環境ではライト配色へフォールバック。ただしサーバーが `<html data-theme="dark">` を強制した場合は `:root[data-theme="dark"]` の静的ダーク値が `light-dark()` の有無に関わらず適用される)
- `text-wrap: balance` / `text-wrap: pretty`
- `dvh`
- `appearance: none` によるselectのカスタム表示
- `::file-selector-button` — file inputの内側ボタン。未対応ではネイティブ表示
- `position: sticky` — table header。未対応では通常スクロール
- `forced-colors` — selectのネイティブ矢印復帰、button / card / dialog / `[aria-current="page"]` の下線
- `prefers-contrast: more` — `--nv-color-border-strong: #6b6b78`
- `<search>` — 2023 baseline。未対応では `<form role="search">`
- Container Queries (v0.3.1 の実装では未使用。将来導入時も Enhancement)

利用方針:

- Core構造の上へ後付けする
- 必要な機能検出は `@supports` 等を使う
- 未対応環境のフォールバックを先に確認する
- Enhancementを成立条件にしない

### Experimental — 仕様または実装が十分成熟していない機能。明示的opt-inのみ

既定では使用しない。ホストアプリケーションが明示的にopt-inし、無くても基本動作が変わらないことを確認する。

代表例:

- declarative cross-document View Transitions (`@view-transition { navigation: auto; }` — Nativum Coreは既定で宣言しない)

## 利用可否の判断ガイドライン

1. 該当component referenceを読む
2. primitiveを Core / Enhancement / Experimental に分類する
3. Coreが未対応の場合はdocumented fallbackを使い、Nativum componentをCSS/JS hackで再実装しない
4. Enhancementは無くても内容・基本操作が維持されることを確認する
5. Experimentalはhost側の明示opt-in以外で有効化しない

## 判定例

| コンポーネント | Core | Enhancement | Fallback |
|---|---|---|---|
| Button | `<button>` + `:focus-visible` | transition | UA既定ボタン |
| Forms | ネイティブ form control + `:user-invalid` / `[aria-invalid="true"]` | `accent-color` / `::file-selector-button` 等 | サーバー側再検証、UA既定表示 |
| Details / Accordion | `<details>` / `<summary>` / `open` / `name` | chevron transition | `details[name]` 非対応の古い環境でも独立disclosureとして操作可能 |
| Dialog | `<dialog>` / `<dialog open>` | `command` / `commandfor`、`@starting-style` / `allow-discrete` による enter/exit transition、`::backdrop` フェード | `<dialog open>` + ページ内フォーム (`examples/dialog.html` フォールバック節) |
| Popover | Popover API | `:popover-open` transition | フロー内コンテンツとして表示 |
| Dropdown | Popover API + 通常リンク/ボタン | CSS Anchor Positioning | popoverのデフォルト配置 |
| Navigation | `nav` / `a` / `ol` / `ul`、`aria-current="page"` | hover の背景変化 transition | 通常のリンクリスト |
| Table | `table` / `thead` / `th` / `td` | `nv-table-striped` / row hover / `nv-table-sticky` | 通常のテーブル。sticky header非対応時は通常スクロール |

## Popover accessibility note

`popovertarget` を持つネイティブinvokerは、対象popoverとの暗黙のアクセシビリティ関係とexpanded stateをブラウザが提供する。独自 `aria-expanded` stateを手動同期しない。

Nativumの標準dropdownは通常のリンク / ボタンの集合でありARIA `menu` widgetではないため、role-lessなリンクリストpopupへ `aria-haspopup="true"` を付けない (`true` は `menu` と同義)。
