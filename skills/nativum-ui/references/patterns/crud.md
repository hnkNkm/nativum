# CRUD

## シナリオ

一覧・作成・編集・削除・結果表示を、通常のHTMLフォーム送信とページ遷移で組む。状態変更はサーバーへの `method="post"` 送信をbaselineとし、成功時はリダイレクト、失敗時はエラーを焼き込んだHTMLを再レンダリングする。

`<dialog>` + `commandfor` はEnhancementである。作成・編集・削除の唯一の経路をdialogにしない。通常のリンク／ページを必ず用意する。

## 必要component

- `table` — `<caption>` / `th scope` / `.nv-table-scroll`
- `navigation` — `.nv-pagination` / `aria-current="page"`
- `forms` — `.nv-field` / `.nv-field-hint` / `.nv-field-error` / `aria-invalid`
- `button` — `.nv-primary` / `.nv-danger`
- `dialog` — 削除確認のEnhancement（通常の確認ページをfallbackに持つ）
- 内容 — `.nv-notice` / `.nv-badge` / `.nv-text-muted`
- レイアウト — `.nv-stack` / `.nv-stack-sm` / `.nv-cluster` / `.nv-container` / `.nv-container-narrow`

## 構造の要点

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

サーバー側検証エラーの再レンダリング:

```html
<div class="nv-field">
  <label for="name">Project name</label>
  <input id="name" name="name" type="text" value="nativum" required
         aria-invalid="true" aria-describedby="name-error">
  <span class="nv-field-error" id="name-error">この名前は既に使われています。</span>
</div>
```

削除確認は通常の確認ページをbaselineにできる。dialogを使う場合も、一覧の `Delete` リンクから通常の確認ページへ遷移できるようにする。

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

## Nativum外の実装境界

- データの保存・検証・認可・CSRF対策・PRGリダイレクトはサーバー側の責務
- 成功時はサーバーが成功noticeを焼き込んだ一覧を返す。クライアント状態のtoastは使わない
- `<dialog>` + `commandfor` 非対応環境でも操作できるよう、通常のリンク／確認ページを用意する
- 一覧のソート・フィルタはサーバー側で行い、クエリ付きリンクで再レンダリングする。クライアント側のsortable gridは対象外
