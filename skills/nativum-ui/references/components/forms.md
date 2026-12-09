# Forms

## 目的

ネイティブのform control (input / textarea / select / checkbox / radio / range / progress / meter) に標準スタイルを適用し、ネイティブ検証をそのまま使う。状態管理・検証はブラウザとサーバーに任せる。

## ネイティブprimitive

- `<form method="post" action="...">` (通常送信)
- `<label for>` + コントロールの `id`
- `<input>` (text / email / password / url / tel / search / number / date / datetime-local / month / week / time / file / checkbox / radio / range)
- `<textarea>` / `<select>` / `<option>` / `<fieldset>` / `<legend>`
- `<progress>` / `<meter>` / `<output>`
- `<datalist>` + `<option>` (入力候補。`<select>` の代替ではない)
- `<search>` (検索landmark。Enhancement。fallbackは `<form role="search">`)
- 検証属性 (`required` / `minlength` / `type="email"` 等)
- `:user-invalid` / `aria-invalid` / `disabled` / `placeholder`

## Required markup

ラベルとコントロールを必ず関連付ける。

```html
<div class="nv-field">
  <label for="email">Email</label>
  <input id="email" name="email" type="email" required>
</div>

<div class="nv-field">
  <label for="avatar">Avatar</label>
  <input id="avatar" name="avatar" type="file" accept="image/png, image/jpeg">
</div>

<search>
  <form action="/search" method="get">
    <div class="nv-field">
      <label for="q">Search</label>
      <input id="q" name="q" type="search" list="recent-searches">
      <datalist id="recent-searches">
        <option value="nativum"></option>
        <option value="dialog"></option>
      </datalist>
    </div>
    <button class="nv-primary" type="submit">Search</button>
  </form>
</search>

<label for="total">Total</label>
<output id="total">¥1,200</output>
```

## Nativum classes

このSkillの references/ に記載されたもののみ:

- `nv-field` — ラベル + コントロール + メッセージの縦グループ
- `nv-field-hint` — 補助説明 (`aria-describedby` で関連付ける)
- `nv-field-error` — エラーメッセージ (`aria-invalid="true"` と併用)

レイアウト補助: `nv-stack-sm` (チェックボックス群の縦並び), `nv-cluster` (ボタン群), `nv-container-narrow`。

## 動作 (ネイティブのinteraction)

- `required` / `type` / `minlength` 等で送信時にブラウザが検証しブロック
- `:user-invalid` はユーザー操作後にのみ適用されるネイティブ疑似クラス (赤ボーダー)
- `[aria-invalid="true"]` はサーバー側検証済みエラーの表示に使う
- `fieldset[disabled]` でグループ全体を非活性化
- select は `appearance: none` + `--nv-select-icon` データURI矢印。`forced-colors: active` では `appearance: auto` + `background-image: none` に戻る
- checkbox / radio / range / progress は `accent-color` でテーマ色になる。`meter` は `accent-color` の対象外で、zone色はブラウザ既定
- file input はネイティブのコントロールを隠さず、`::file-selector-button` だけをbutton相当の見た目にする。外側のfield境界と内側のbutton境界は意図した入れ子であり、二重のfield borderではない
- `<datalist>` の候補popupはブラウザが描画し、CSSでのstylingはしない
- `<output>` はサーバーがレンダリングした値を表示する。暗黙の `role="status"` を持つが、Nativumは値を自動更新しない。クライアント側で更新する場合はホストJSが必要
- `<search>` は検索フォームのlandmark。対応環境では `<search>`、非対応環境では `<form role="search">` を使う

## フォールバック

- すべて標準HTMLなので、CSSなしでも送信できる
- ネイティブ検証未対応環境でも `required` 等はHTMLとして存在し、サーバー側で再検証する
- select の矢印はデータURIのため外部依存なし
- `<search>` 非対応環境では `<form role="search">` または通常のformにフォールバックする
- `<datalist>` の候補popupが使えなくても、inputは通常のテキスト入力として機能する
- `<output>` のlive region通知はブラウザ依存。Nativumは値を自動更新しないため、表示はサーバー再レンダリング時の静的な値である。通知されなくても出力テキストは読める
- file inputの内側ボタンのstylingが使えなくても、ネイティブのファイル選択UIで操作できる

## Anti-patterns

- checkbox / radio を状態装置にする「CSS checkbox hack / radio hack」
- `novalidate` でネイティブ検証を無効化しJSで独自検証
- `placeholder` をラベル代わりにする
- エラーを色のみで伝える (`nv-field-error` のテキストを併用)
- file inputを `display: none` にして独自ボタン+labelで置き換える
- `<datalist>` を必須選択の `<select>` 代わりに使う
- `<output>` をtoast / badgeの代わりに使う (持続的な状態は `nv-notice`)
- range input等の値が `<output>` に自動反映されると期待する (NativumはJSを持たない。サーバー再レンダリングかホストJSが必要)
- `<search>` の中に検索結果を置く (結果は `main` に置く)
- custom combobox (text input + 自作popup + JS filtering) をNativum componentとして実装する

## 詳細

この Skill 内の該当 section が正本。
