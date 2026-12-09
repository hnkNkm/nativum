# Table

## 目的

データテーブルに標準スタイルを適用する。ストライプ表示、横スクロールラッパー、opt-inのsticky headerを提供する。テーブルはセマンティックな `<table>` 構造で書く。

## ネイティブprimitive

- `<table>` / `<caption>` / `<thead>` / `<tbody>` / `<tr>` / `<th>` / `<td>`
- `<th scope="col">` / `<th scope="row">` (見出しとデータの関連付け)

## Required markup

```html
<table>
  <caption>Component status</caption>
  <thead>
    <tr>
      <th scope="col">Component</th>
      <th scope="col">Status</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <th scope="row">Dialog</th>
      <td>Ready</td>
    </tr>
  </tbody>
</table>
```

`scope` は列見出し・行見出しに必須。`caption` でテーブルの説明を与える。

## Nativum classes

このSkillの references/ に記載されたもののみ:

- `nv-table-striped` — 奇数行の背景色 (ゼブラ表示)
- `nv-table-scroll` — 横スクロールラッパー (`overflow-x: auto`。幅制限内でテーブルがはみ出す場合に使用)
- `nv-table-sticky` — `nv-table-scroll` と併用する修飾クラス。wrapperを `max-height: 70vh` + `overflow-y: auto` にし、`thead` の1行目（`thead tr:first-child th`）を `position: sticky` で固定する。長いtableの列見出しを保つ

```html
<div class="nv-table-scroll nv-table-sticky"
     tabindex="0" role="region" aria-label="Team members">
  <table class="nv-table-striped">
    <caption>Team members</caption>
    ...
  </table>
</div>
```

カード内に置く場合は `nv-card` を併用できる。`nv-table-sticky` は `nv-table-scroll` がbase classであり、単独では使わない。複数行の `thead` は1行目のみ固定し、2行目以降は通常配置になる。複数行すべてを同時に固定する機能は提供しない。

## 動作 (ネイティブのinteraction)

- テーブル自体に独自のインタラクションはない。行のhoverハイライトのみ
- 横スクロールは `nv-table-scroll` のネイティブスクロール
- `nv-table-sticky` はwrapper内の縦スクロールに追従して `thead` の1行目を固定する。`scroll-padding-block-start` により、Tab移動した行がheaderの下に隠れない
- セル内にリンク・ボタン・バッジ (`nv-badge` 等) をネイティブ要素のまま置ける

## アクセシビリティ

- `caption` はtableの最初の子に置く
- `nv-table-scroll` / `nv-table-sticky` が実際にスクロールし、内部にfocus可能要素がない場合は、wrapperに `tabindex="0"` を付ける。必要なら `role="region"` と `aria-label` (またはcaptionのidを参照する `aria-labelledby`) で名前を与える
- 内部にリンクやボタンがあれば、それらがfocus可能なのでwrapperの `tabindex` は必須ではない

## フォールバック

- 標準HTMLのみで構成されるため、CSSなしでもデータは読める
- スクロール非対応環境でもテーブルは表示され、はみ出しはページスクロールで対処できる
- `position: sticky` 非対応環境ではheaderは通常どおりtableと一緒にスクロールする
- 印刷時は `nativum.print` 層が `overflow: visible` / `max-height: none` / `position: static` に戻す

## Anti-patterns

- `<table>` をレイアウト (カラム分割等) に使う
- `<th>` に `scope` を付けない
- `caption` を省略する
- `display: block` と `td::before { content: attr(data-label) }` でtableをカード状に変形する (table semanticsとheader関連を壊し得る。横スクロールを使う)
- 狭い画面で列を `display: none` にして隠す
- `nv-table-sticky` を `nv-table-scroll` なしで使う
- ソート・並べ替え機能を実装する (NativumでUnsupported。クライアントJSが必要)

## 詳細

この Skill 内の該当 section が正本。
