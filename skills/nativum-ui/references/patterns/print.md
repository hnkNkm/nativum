# Print

## シナリオ

画面用のHTMLを、そのまま読みやすい印刷物・PDFにする。`nativum.css` の `nativum.print` 層が `@media print` を提供する。ライト配色への固定、反復UIの非表示、カード・表・noticeの改ページ制御をCSSだけで行い、HTMLの内容と読み上げ順は変えない。

## 必要component

- `base` — `:root` の全color token（status / `on-*` / selection / select iconを含む）と基本typography
- `layout` — `.nv-shell` を1列blockにし、sidebarの `nav` を隠す
- `forms` — selectをネイティブUIに戻す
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
  .nv-pagination { display: none; }

  /* app shellのセクションnavは印刷しない。asideは内容を保持する */
  .nv-shell { display: block; }
  .nv-shell > nav { display: none; }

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
- `nv-container` は印刷ページの幅に合わせてレイアウトされるが、任意の内容が紙面に収まる保証はない
- `.nv-table-scroll` の `overflow: visible` はスクロールを外すだけで、ページ幅を超えるtableを縮小しない。列数の多いtableは印刷で切れ得る
- `.nv-shell` は印刷時に1列のblockになり、直接の子の `nav` は隠れる。`aside` は内容を保持する
- `select` はカスタム矢印を外してネイティブUIに戻す
- ステータス色・`on-*`・selection・select iconもライト値に戻す。ただし印刷ではsolid variantを白背景・黒文字に固定する

## Nativum外の実装境界

- 用紙サイズ・余白・ヘッダー/フッターはブラウザの印刷設定、またはホストアプリの `@page` に委ねる
- 列数の多いtableは、`@page` のlandscape、印刷専用の要約table、列の取捨選択などホスト側で対応する。実機の印刷プレビューで確認する
- app shellの `aside` を印刷したくない場合は、ホストのprint CSSで隠す
- 印刷物へURLを併記したい場合は、query token等の漏えいに注意し、ホストアプリが明示的に実装する
- PDF生成サービス・サーバー側PDF変換はNativumの範囲外
