# Print

## Purpose

画面用のHTMLを、そのまま読みやすい印刷物・PDFにする。`@media print` でライト配色に固定し、反復するナビゲーションや操作UIを隠し、カード・表・noticeのページ分割を制御する。JavaScriptは使わず、HTMLの内容と読み上げ順は変えない。

`src/90-print.css` の `nativum.print` 層が担当する。この層は `nativum.utilities` より後ろに置かれ、`!important` を使わずに印刷時だけ上書きする。

## 構成要素

| 要素 | 役割 |
|---|---|
| `nativum.print` 層 | 印刷時だけ適用する最後のcascade layer |
| `:root` のトークン上書き | `data-theme="dark"` でも白背景・黒文字・濃い境界線にする |
| `.nv-nav` / `.nv-toolbar` / `.nv-pagination` | 印刷では隠す反復UI |
| `.nv-primary` / `.nv-danger` / `.nv-badge-*` | 背景印刷オフでも白文字が消えないよう白背景・黒文字・黒境界線にする |
| `break-inside` / `break-after` | 図・notice・表の行・detailsの分割を避け、見出し直後の改ページを避ける |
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
      --nv-color-link: #000000;
      --nv-color-link-hover: #000000;
    }

    .nv-nav,
    .nv-toolbar,
    .nv-pagination {
      display: none;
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

HTML側は通常のページと同じでよい。印刷時は `nv-container` の幅・余白がそのまま紙面に収まる範囲で使われる。

## フォールバック

- `@media print` はすべての対象ブラウザで利用できる。`break-inside` / `break-after` 非対応でも、改ページ位置が変わるだけで内容は失われない。
- 印刷時にCSSが読み込まれない場合は、ブラウザ既定の印刷（背景色は印刷されないことが多い）になる。ダークテーマの白文字問題は、`nativum.print` がある場合に解消される。
- `color-scheme: light` により、印刷時のフォームコントロールもライト配色になる。
- 背景色の印刷が有効な環境でも、solid variantは白背景・黒文字に固定されるため、インク消費を抑えつつ可読性を保つ。

## アンチパターン

- 印刷時にナビゲーションを隠すために `!important` を使う（`nativum.print` 層が最後なので不要）。
- `a[href]::after { content: " (" attr(href) ")" }` でURLを自動展開する（query tokenや長いURLが印刷物に残る。必要ならホストアプリの明示的なCSSにする）。
- `main` や本文、tableの `thead` を `display: none` にする（内容と表の見出しを失う）。
- すべての `nav` を `display: none` にする（目次やパンくずなど、印刷に必要なナビゲーションまで消える）。Nativumは `.nv-nav` / `.nv-toolbar` / `.nv-pagination` に限定する。
- ページ分割を避けるために巨大な `.nv-card` 全体へ `break-inside: avoid` を付ける（大きなカードが次ページへ丸ごと送られ、余白が増える）。表の行・図・notice・detailsなど小さい単位に限定する。
- 背景印刷を前提にしてsolid badge/buttonの白文字を残す（背景グラフィックを印刷しない設定で文字が消える）。
