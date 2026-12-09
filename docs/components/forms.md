# Forms

## Purpose

ネイティブのform control（input / textarea / select / checkbox / radio / range / progress / meter）にNativum標準スタイルを適用し、ネイティブ検証をそのまま利用する。フォームの状態管理・検証はブラウザとサーバーに任せる。

## Native primitive

- `<form>`（`method="post"` + `action` による通常送信）
- `<label>` + `for` / コントロールの `id`
- `<input>`（text / email / password / url / tel / search / number / date / datetime-local / month / week / time / file / checkbox / radio / range）
- `<textarea>` / `<select>` / `<option>`
- `<fieldset>` / `<legend>`（グループ化と `disabled`）
- `<progress>` / `<meter>` / `<output>`
- `<datalist>` + `<option>`（入力候補。`<select>` の代替ではない）
- `<search>`（検索landmark。Enhancement。fallback は `<form role="search">`）
- 検証属性（`required` / `minlength` / `type="email"` 等）
- `:user-invalid` 疑似クラス / `aria-invalid` 属性
- `disabled` / `placeholder`

## Required markup

ラベルとコントロールを正しく関連付ける。

```html
<div class="nv-field">
  <label for="email">Email</label>
  <input id="email" name="email" type="email" required>
</div>
```

## Optional classes

`src/50-forms.css` に存在するクラスのみを使用する。

- `nv-field` — ラベル + コントロール + メッセージの縦グループ（下端マージン付き）
- `nv-field-hint` — 補助説明（`input` の `aria-describedby` で関連付ける）
- `nv-field-error` — エラーメッセージ（`input` の `aria-invalid="true"` と併用）

レイアウト補助として `nv-stack-sm`（チェックボックス群の縦並び）、`nv-cluster`（送信ボタン群）、`nv-container-narrow` を併用できる。

## Supported interactions

すべてネイティブ動作である。

- 検証は `required` / `type` / `minlength` 等の属性で行われ、送信時にブラウザがブロックする
- `:user-invalid` はユーザーが操作した後にのみ適用されるネイティブ疑似クラス（`src/50-forms.css` が赤いボーダーを付与）
- `[aria-invalid="true"]` はサーバー側で検証済みエラーをレンダリングする場合のスタイル
- `fieldset[disabled]` はグループ全体を非活性化（fieldset の opacity 低下。操作はネイティブの `disabled` で止まる）
- `<select>` は単一選択（`:not([multiple]):not([size])`）のみ `appearance: none` + トークン `--nv-select-icon` のデータURI矢印で描画される。`forced-colors: active` では `appearance: auto` + `background-image: none` に戻し、ネイティブの矢印を使う
- checkbox / radio / range / progress は `accent-color` でテーマ色になる。`meter` は `accent-color` の適用対象外で、low / high / optimum のzone色はブラウザ既定のまま
- file input はネイティブのコントロールを隠さず、`::file-selector-button` だけをNativumのbutton相当の見た目にする。外側のfield境界と内側のbutton境界は意図した入れ子であり、二重のfield borderではない
- `<datalist>` の候補popupはブラウザが描画する。CSSでのstylingは行わない
- `<output>` はサーバーがレンダリングした計算結果・操作結果を表示する。ブラウザはlive regionとして扱うが、Nativumは値の自動更新を行わない。クライアント側で更新する場合はホストアプリのJSが必要で、その場合だけlive regionの更新通知が起こり得る
- `<search>` は検索フォームのlandmark。対応環境では `<search>`、非対応環境では `<form role="search">` を使う

## Accessibility

- すべてのコントロールに `<label for>` またはラッピング `<label>` を付ける。`placeholder` はラベルの代わりにならない
- ヒント・エラーは `aria-describedby` でコントロールに紐付ける（`examples/forms.html` の `server-email-error` パターン）
- エラーは `nv-field-error` のテキストで伝える。色（`--nv-color-danger`）だけに依存しない
- 必須・任意の区別が必要なら `<span class="nv-text-muted">` 等で明示する（`*` のみで表すのは避ける）
- ラジオグループは必ず `<fieldset>` + `<legend>` でグループ化する
- 検証をバイパスするためだけに `novalidate` を付与しない（サーバー側検証との二重化は `aria-invalid` で表現する）
- file input は `<label for>` で関連付ける。ネイティブコントロールを `display: none` にして独自ボタンで置き換えない
- `<datalist>` は候補の補助であり、必須選択には `<select>` を使う。候補popupはzoom・high contrast・スクリーンリーダー対応がブラウザ依存である
- `<output>` は暗黙の `role="status"` を持つ。サーバーが出力した値を短いテキストで表示し、リンクやボタンなどのinteractive要素を中に入れない。range input等と並べても、JSなしでは値は自動更新されない
- `<search>` を使う場合は `<form>` を中に置き、検索結果は `<search>` の外の `main` に置く。`<search>` と `role="search"` を二重に付けない

## Progressive enhancements

- `:user-invalid` の赤ボーダーは、ユーザー操作後にのみ表示されるネイティブ機能（`src/50-forms.css`）
- `:focus-visible` 時のアウトラインが `--nv-color-danger` になる（エラー状態）
- `src/70-motion.css` のトランジションが `prefers-reduced-motion: no-preference` 時のみ有効
- `::file-selector-button` 非対応環境では、内側のボタンだけがネイティブ表示になる。file input本体は動作する
- `forced-colors: active` ではselectのカスタム矢印を外し、ネイティブの矢印とシステム色に戻す
- `prefers-contrast: more` では `--nv-color-border-strong` が `#6b6b78` になり、入力欄・ボタンの境界線を3:1以上にする

## Fallback behavior

- すべて標準HTMLで構成されるため、CSSが読み込まれなくてもフォームは送信できる
- ネイティブ検証に対応しない環境でも `required` 属性はHTMLとして存在し、サーバー側で再検証する
- `--nv-select-icon` データURIは `src/20-tokens.css` に焼き込まれており、外部依存はない
- `<search>` 非対応環境では、`<form role="search">` または通常の `<form>` にフォールバックする。検索フォームの送信自体はどの環境でも動作する
- `<datalist>` 非対応または候補popupが使えない環境でも、inputは通常のテキスト入力として機能する。サーバー側で値を受け取れる
- `<output>` のlive region通知はブラウザ依存である。Nativumは値を自動更新しないため、表示はサーバー再レンダリング時の静的な値である。更新が通知されなくても、出力テキストは通常のコンテンツとして読める
- file inputの内側ボタンのstylingが使えなくても、ネイティブのファイル選択UIで操作できる

## Examples

テキストフィールド + ヒント:

```html
<form action="/settings" method="post">
  <div class="nv-field">
    <label for="name">Name</label>
    <input id="name" name="name" type="text" required aria-describedby="name-hint">
    <span class="nv-field-hint" id="name-hint">公開プロフィールに表示されます。</span>
  </div>

  <div class="nv-field">
    <label for="email">Email</label>
    <input id="email" name="email" type="email" required>
  </div>

  <fieldset>
    <legend>Notification</legend>
    <div class="nv-stack-sm">
      <label><input type="checkbox" name="digest" checked> Email digest</label>
      <label><input type="checkbox" name="weekly"> Weekly report</label>
    </div>
  </fieldset>

  <fieldset>
    <legend>Account type</legend>
    <div class="nv-stack-sm">
      <label><input type="radio" name="type" value="personal" checked> Personal</label>
      <label><input type="radio" name="type" value="business"> Business</label>
    </div>
  </fieldset>

  <div class="nv-cluster">
    <button class="nv-primary" type="submit">Submit</button>
    <button type="reset">Reset</button>
  </div>
</form>
```

サーバー側検証エラー（`examples/forms.html` のパターン）:

```html
<div class="nv-field">
  <label for="server-email">Email</label>
  <input id="server-email" name="email" type="email" value="not-an-email"
         aria-invalid="true" aria-describedby="server-email-error" required>
  <span class="nv-field-error" id="server-email-error">このメールアドレスは既に登録されています。</span>
</div>
```

進捗表示:

```html
<label for="upload">Upload progress</label>
<progress id="upload" max="100" value="65">65%</progress>
<label for="disk">Disk usage</label>
<meter id="disk" min="0" max="100" value="80" low="70" high="90" optimum="20">80%</meter>
```

File input（ネイティブUIを隠さない）:

```html
<form action="/upload" method="post" enctype="multipart/form-data">
  <div class="nv-field">
    <label for="avatar">Avatar</label>
    <input id="avatar" name="avatar" type="file" accept="image/png, image/jpeg">
  </div>
  <button class="nv-primary" type="submit">Upload</button>
</form>
```

検索と入力候補:

```html
<search>
  <form action="/search" method="get">
    <div class="nv-field">
      <label for="q">Search</label>
      <input id="q" name="q" type="search" list="recent-searches">
      <datalist id="recent-searches">
        <option value="nativum"></option>
        <option value="dialog"></option>
        <option value="table"></option>
      </datalist>
    </div>
    <button class="nv-primary" type="submit">Search</button>
  </form>
</search>
```

`<search>` 非対応環境では、外側を `<form role="search" action="/search" method="get">` にする。`<search>` と `role="search"` を同時に付けない。

計算結果の出力:

```html
<label for="total">Total</label>
<output id="total">¥1,200</output>
```

`<output>` はフォーム送信値にならない。`for` 属性で計算に寄与するinputの `id` を列挙できる。サーバーで計算した結果を表示する場合も、更新後のHTMLを再レンダリングする。

## Anti-patterns

- checkbox / radio を状態装置として悪用する「CSS checkbox hack / radio hack」（禁止）
- ネイティブ検証を無効化し、JavaScriptで独自検証する（`required` 等のネイティブ属性を使う）
- `role="button"` 等の div でコントロールを再実装する
- `label` なしでコントロールだけを配置する
- `::placeholder` をラベル代わりにする（`src/50-forms.css` は placeholder を `--nv-color-text-muted` にスタイルするだけで、意味は持たない）
- エラー状態を色のみ（`:user-invalid` の赤ボーダー）で伝える。必ず `nv-field-error` のテキストを併用する
- file inputを `display: none` にして独自のボタン＋labelで置き換える（ネイティブのファイル選択UIとキーボード操作を失う）
- `<datalist>` を必須選択の `<select>` 代わりに使う（候補外の値も入力でき、popupのstyling・AT対応もブラウザ依存）
- `<output>` をtoastやbadgeの代わりに使う（live regionの更新通知は補助であり、持続的な状態表示は `nv-notice` を使う）
- range input等の値が `<output>` に自動反映されると期待する（NativumはJSを持たない。サーバー再レンダリングかホストJSが必要）
- `<search>` の中に検索結果を置く（`<search>` は検索UIのlandmarkであり、結果は `main` に置く）
- custom combobox（text input + 自作popup + JS filtering）をNativum componentとして実装する（Unsupported。`<select>` / `<datalist>` を使う）
