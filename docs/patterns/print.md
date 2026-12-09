# Print

## Purpose

画面用のHTMLを、そのまま読みやすい印刷物・PDFにする。`@media print` でライト配色に固定し、反復するナビゲーションや操作UIを隠し、カード・表・noticeのページ分割を制御する。JavaScriptは使わず、HTMLの内容と読み上げ順は変えない。

`src/90-print.css` の `nativum.print` 層が担当する。この層は `nativum.utilities` より後ろに置かれ、`!important` を使わずに印刷時だけ上書きする。

## 構成要素

| 要素 | 役割 |
|---|---|
| `nativum.print` 層 | 印刷時だけ適用する最後のcascade layer |
| `:root` のトークン上書き | `data-theme="dark"` でもライトの全color token（status / `on-*` / selection / select iconを含む）にする |
| `.nv-nav` / `.nv-toolbar` / `.nv-pagination` | 印刷では隠す反復UI |
| `.nv-shell` / `.nv-shell > nav` | shellを1列のblockにし、sidebarのセクションnavを隠す。`aside` は内容を保持 |
| `select` | カスタム矢印を外し、ネイティブのselect UIに戻す |
| `.nv-primary` / `.nv-danger` / `.nv-badge-*` | 背景印刷オフでも白文字が消えないよう白背景・黒文字・黒境界線にする |
| `break-inside` / `break-after` | カード・図・notice・表の行・detailsの分割を避け、見出し直後の改ページを避ける |
| `.nv-table-scroll` / `.nv-table-sticky` | 印刷では `overflow: visible`、`max-height: none`、sticky解除 |
| `a` | 下線を維持する。URLの自動展開はしない |

新規のHTML要素・クラス・トークンは不要である。

## 完成例

`src/90-print.css` の要点:

```css
@layer nativum.print {
  @media print {
    :root,
    :root[data-theme="dark"],
    :root[data-theme="light"] {
      color-scheme: light;
      --nv-color-bg: #ffffff;
      --nv-color-surface: #ffffff;
      --nv-color-subtle: #f2f2f3;
      --nv-color-text: #000000;
      --nv-color-text-muted: #333333;
      --nv-color-border: #999999;
      --nv-color-border-strong: #666666;
      --nv-color-primary: #1d4ed8;
      --nv-color-primary-hover: #1e40af;
      --nv-color-primary-active: #1e3a8a;
      --nv-color-on-primary: #ffffff;
      --nv-color-danger: #dc2626;
      --nv-color-danger-hover: #b91c1c;
      --nv-color-on-danger: #ffffff;
      --nv-color-success: #15803d;
      --nv-color-success-hover: #166534;
      --nv-color-on-success: #ffffff;
      --nv-color-warning: #b45309;
      --nv-color-warning-hover: #92400e;
      --nv-color-on-warning: #ffffff;
      --nv-color-selection: rgb(29 78 216 / 0.18);
      --nv-color-link: #000000;
      --nv-color-link-hover: #000000;
      --nv-select-icon: none;
    }

    .nv-nav,
    .nv-toolbar,
    .nv-pagination {
      display: none;
    }

    /* app shellのセクションnavは印刷しない。asideは内容を保持する */
    .nv-shell {
      display: block;
    }

    .nv-shell > nav {
      display: none;
    }

    select:not([multiple]):not([size]) {
      appearance: auto;
      background-image: none;
      padding-inline-end: var(--nv-space-3);
    }

    .nv-primary,
    .nv-danger,
    .nv-badge-primary,
    .nv-badge-success,
    .nv-badge-warning,
    .nv-badge-danger {
      color: #000000;
      background-color: #ffffff;
      border-color: #000000;
    }

    .nv-card,
    figure,
    .nv-notice,
    tr,
    details {
      break-inside: avoid;
    }

    h1,
    h2,
    h3 {
      break-after: avoid;
    }

    .nv-table-scroll,
    .nv-table-sticky {
      overflow: visible;
      max-height: none;
    }

    .nv-table-sticky thead th {
      position: static;
    }

    a {
      text-decoration: underline;
    }
  }
}
```

HTML側は通常のページと同じでよい。`nv-container` は印刷ページの幅に合わせてレイアウトされるが、Nativumは任意の内容が紙面に収まることを保証しない。特に列数の多いtableはホスト側の対応が必要である（下記「印刷時の制約」）。

## 印刷時の制約

- `.nv-table-scroll` の `overflow: visible` はスクロールを解除するだけで、ページ幅を超えるtableを縮小しない。列数の多いtableは用紙からはみ出し得る。ホストアプリが `@page` のサイズ/向き（landscape）、印刷専用の要約table、または列の取捨選択で対応する。実機の印刷プレビューで確認する。
- `nv-card` の `break-inside: avoid` は、1ページを超える巨大なカードを次ページへ丸ごと送る。カードを小さな単位に分割する。
- app shellの `.nv-shell` は印刷時に `display: block`、直接の子の `nav` は非表示になる。`aside` は内容を保持するため、印刷したくない場合はホストのprint CSSで隠す。
- sticky headerは印刷時に `position: static` に戻る。

## フォールバック

- `@media print` はすべての対象ブラウザで利用できる。`break-inside` / `break-after` 非対応でも、改ページ位置が変わるだけで内容は失われない。
- 印刷時にCSSが読み込まれない場合は、ブラウザ既定の印刷（背景色は印刷されないことが多い）になる。ダークテーマの白文字問題は、`nativum.print` がある場合に解消される。
- `color-scheme: light` により、印刷時のフォームコントロールもライト配色になる。
- 背景色の印刷が有効な環境でも、solid variantは白背景・黒文字に固定されるため、インク消費を抑えつつ可読性を保つ。

## アンチパターン

- 印刷時にナビゲーションを隠すために `!important` を使う（`nativum.print` 層が最後なので不要）。
- `a[href]::after { content: " (" attr(href) ")" }` でURLを自動展開する（query tokenや長いURLが印刷物に残る。必要ならホストアプリの明示的なCSSにする）。
- `main` や本文、tableの `thead` を `display: none` にする（内容と表の見出しを失う）。
- すべての `nav` を `display: none` にする（目次やパンくずなど、印刷に必要なナビゲーションまで消える）。Nativumは `.nv-nav` / `.nv-shell > nav` / `.nv-toolbar` / `.nv-pagination` に限定する。
- ページ全体を1枚の巨大な `.nv-card` で包む（`break-inside: avoid` により、そのカードが次ページへ丸ごと送られて余白が増える）。カードは小さな単位に分ける。
- 背景印刷を前提にしてsolid badge/buttonの白文字を残す（背景グラフィックを印刷しない設定で文字が消える）。
