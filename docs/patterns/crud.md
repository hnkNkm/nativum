# CRUD

## Purpose

一覧・作成・編集・削除・結果表示を、通常のHTMLフォーム送信とページ遷移で組む。Nativumはデータ層を持たないため、状態変更はサーバーへの `method="post"` 送信をbaselineとし、成功時はリダイレクト、失敗時はエラーを焼き込んだHTMLを再レンダリングする。

`<dialog>` + `commandfor` はEnhancementである。作成・編集・削除の唯一の経路をdialogにしない。通常のリンク／ページを必ず用意し、dialogは補助的な近道として使う。

## 構成要素

| 要素 | 使用するAPI / クラス |
|---|---|
| 一覧 | `<table>` + `<caption>` + `th scope` + `.nv-table-scroll` |
| 一覧の状態 | `.nv-badge` / `.nv-badge-*` |
| ページ送り | `<nav aria-label="Pagination">` + `.nv-pagination`（現在ページは `<span aria-current="page">`） |
| ツールバー | `.nv-toolbar` + 通常のリンク（`New` 等） |
| 作成・編集 | `<form method="post" action="...">` + `.nv-field` + ネイティブ検証 |
| 削除確認 | 通常の確認ページ、または `<dialog>` + `hidden` の `method="post"` フォーム |
| エラー | `aria-invalid="true"` + `aria-describedby` + `.nv-field-error` |
| 成功・空状態 | `.nv-notice role="status"` / `.nv-text-muted` + 次の操作へのリンク |
| レイアウト | `.nv-stack` / `.nv-stack-sm` / `.nv-cluster` / `.nv-container` / `.nv-container-narrow` |

新しいクラス・トークンは不要である。

## 完成例

一覧ページ:

```html
<main class="nv-container nv-stack-lg">
  <div class="nv-cluster nv-cluster-between">
    <h1>Projects</h1>
    <a href="/projects/new">New project</a>
  </div>

  <div class="nv-notice nv-notice-success" role="status">
    Project "nativum" was created.
  </div>

  <div class="nv-table-scroll">
    <table>
      <caption>Projects</caption>
      <thead>
        <tr>
          <th scope="col">Name</th>
          <th scope="col">Status</th>
          <th scope="col">Actions</th>
        </tr>
      </thead>
      <tbody>
        <tr>
          <th scope="row">nativum</th>
          <td><span class="nv-badge nv-badge-success">Active</span></td>
          <td>
            <a href="/projects/42">Open</a>
            <a href="/projects/42/edit">Edit</a>
            <a href="/projects/42/delete">Delete</a>
          </td>
        </tr>
      </tbody>
    </table>
  </div>

  <nav aria-label="Pagination">
    <ul class="nv-pagination">
      <li><a href="/projects?page=1">Prev</a></li>
      <li><span aria-current="page">2</span></li>
      <li><a href="/projects?page=3">Next</a></li>
    </ul>
  </nav>
</main>
```

作成ページ（baseline）:

```html
<main class="nv-container-narrow nv-stack-lg">
  <h1>New project</h1>

  <form action="/projects" method="post">
    <div class="nv-field">
      <label for="name">Project name</label>
      <input id="name" name="name" type="text" required
             aria-describedby="name-hint">
      <span class="nv-field-hint" id="name-hint">Workspace内で一意にします。</span>
    </div>

    <div class="nv-cluster">
      <a href="/projects">Cancel</a>
      <button class="nv-primary" type="submit">Create</button>
    </div>
  </form>
</main>
```

エラー時の再レンダリング:

```html
<div class="nv-field">
  <label for="name">Project name</label>
  <input id="name" name="name" type="text" value="nativum" required
         aria-invalid="true" aria-describedby="name-error">
  <span class="nv-field-error" id="name-error">この名前は既に使われています。</span>
</div>
```

削除確認は、通常の確認ページをbaselineにできる。dialogを使う場合も、一覧の `Delete` リンクは通常の確認ページへ遷移できるようにする。

```html
<button class="nv-danger" commandfor="delete-project" command="show-modal">
  Delete
</button>

<dialog id="delete-project">
  <header><h2>Delete project?</h2></header>
  <p>この操作は取り消せません。</p>
  <footer>
    <button commandfor="delete-project" command="close">Cancel</button>
    <button class="nv-danger" type="submit" form="delete-project-form"
            name="action" value="delete">Delete</button>
  </footer>
</dialog>
<form id="delete-project-form" method="post" action="/projects/42/delete" hidden></form>
```

## フォールバック

- `commandfor` 非対応環境では、一覧の `Delete` リンクから通常の確認ページへ遷移できる。dialogは補助経路であり、唯一の経路にしない。
- 作成・編集・削除はすべて通常の `method="post"` フォームで送信できる。JavaScriptが無くても、CSSが無くても成立する。
- 成功時はサーバーがPRG（Post/Redirect/Get）で一覧へリダイレクトし、成功noticeを焼き込む。失敗時は同じフォームをエラー付きで再レンダリングし、入力値を `value` に戻す。
- 空状態は「データがない」テキストと `New` リンクで表現する。空状態を装飾だけで隠さない。

## アンチパターン

- 一覧・作成・編集・削除を `fetch()` / XMLHttpRequest / WebSocket で行い、JSONを返す（通常のフォーム送信とページ遷移を使う）。
- `<dialog>` + `commandfor` を唯一の作成・編集経路にする（非対応環境で操作不能になる）。
- `<form method="dialog">` をサーバー送信の代わりに使う（状態変更は `method="post"`）。
- 削除確認をクライアント状態のdialogだけで済ませる（通常の確認ページ／POSTを用意する）。
- 成功・失敗をクライアント状態のtoastで表示する（サーバー再レンダリングの `nv-notice` を使う）。
- 行の操作を `role="menu"` の独自dropdownにする（通常のリンク／ボタン、またはNativumの `nv-dropdown` のリンクリストを使う）。
- 一覧のtableを `display: block` でカード状に変形する（table semanticsとheader関連を壊す。`nv-table-scroll` を使う）。
