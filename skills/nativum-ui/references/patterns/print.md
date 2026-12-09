# Print

## シナリオ

画面用のHTMLを、そのまま読みやすい印刷物・PDFにする。`nativum.css` の `nativum.print` 層が `@media print` を提供する。ライト配色への固定、反復UIの非表示、カード・表・noticeの改ページ制御をCSSだけで行い、HTMLの内容と読み上げ順は変えない。

## 必要component

- `base` — `:root` の色トークンと基本typography
- `table` — `.nv-table-scroll` / `.nv-table-sticky` の印刷時リセット
- `card` / `notice` / `details` — 改ページ制御
- `button` / `badge` — solid variantの印刷用配色

新しいクラス・トークンは不要。HTML側は通常のページと同じでよい。

## 構造の要点

印刷時は `nativum.print` 層が最後に適用される。`!important` は使わない。

```css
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
  .nv-pagination { display: none; }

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
  details { break-inside: avoid; }

  h1,
  h2,
  h3 { break-after: avoid; }

  .nv-table-scroll,
  .nv-table-sticky {
    overflow: visible;
    max-height: none;
  }

  .nv-table-sticky thead th { position: static; }

  a { text-decoration: underline; }
}
```

要点:

- `data-theme="dark"` でも印刷時は白背景・黒文字にする。背景印刷オフ時に明色文字が白紙へ出るのを防ぐ
- `.nv-primary` / `.nv-danger` / `.nv-badge-*` は背景を白、文字と境界線を黒にして、背景印刷オフでも読めるようにする
- `.nv-table-scroll` / `.nv-table-sticky` は `overflow: visible` と `max-height: none` にし、sticky headerを通常配置に戻す
- 見出し・カード・表の行・notice・detailsの分割を避ける
- リンクは下線を維持する。URLの自動展開はしない

## Nativum外の実装境界

- 用紙サイズ・余白・ヘッダー/フッターはブラウザの印刷設定、またはホストアプリの `@page` に委ねる
- 印刷物へURLを併記したい場合は、query token等の漏えいに注意し、ホストアプリが明示的に実装する
- PDF生成サービス・サーバー側PDF変換はNativumの範囲外
