# App Shell

## シナリオ

管理画面・ダッシュボードの「sidebar + main」を、CSS Gridの `.nv-shell` で組む。desktopでは2列、narrowでは1列に積む。off-canvasの開閉やfocus trapは持たない。

## 必要component

- `layout` — `nv-shell` / `nv-container` / `nv-stack-sm` / `nv-stack-lg`
- `navigation` — `nav aria-label` / `.nv-nav` / `aria-current="page"`
- 内容 — `nv-card` / `.nv-table-scroll` / `nv-badge` など
- skip link — 最初のfocusable link。`#main` へ移動する

## 構造の要点

`nv-shell` は直接の子の `nav` / `aside` をsidebar列、`main` を本文列に置く。sidebarを `div` で包まない。

```html
<body>
  <a href="#main">本文へスキップ</a>

  <header class="nv-container" style="padding-block: var(--nv-space-4)">
    <nav class="nv-nav" aria-label="Examples">
      <strong>Acme Admin</strong>
      <a href="/dashboard" aria-current="page">Dashboard</a>
      <a href="/settings">Settings</a>
    </nav>
  </header>

  <div class="nv-container nv-shell" style="padding-block: var(--nv-space-4) var(--nv-space-8)">
    <nav aria-label="Dashboard sections">
      <div class="nv-stack-sm">
        <a href="#metrics">Metrics</a>
        <a href="#team">Team</a>
        <a href="#settings">Workspace settings</a>
      </div>
    </nav>

    <main id="main" class="nv-stack-lg">
      <section id="metrics" aria-label="Metrics">...</section>
      <section id="team" aria-label="Team">...</section>
      <section id="settings" aria-label="Workspace settings">...</section>
    </main>
  </div>
</body>
```

CSSの骨格:

```css
.nv-shell {
  display: grid;
  grid-template-columns: minmax(12rem, 16rem) minmax(0, 1fr);
  gap: var(--nv-space-6);
  align-items: start;
}

.nv-shell > nav,
.nv-shell > aside { grid-column: 1; }

.nv-shell > main {
  grid-column: 2;
  min-width: 0;
}

@media (max-width: 48rem) {
  .nv-shell {
    grid-template-columns: 1fr;
    gap: var(--nv-space-4);
  }

  .nv-shell > main { grid-column: 1; }
}
```

要点:

- `nav` には `aria-label` を付ける。sidebar内に複数の `nav` がある場合は `aside` でまとめてもよい
- `main` は1ページに1つ。skip linkの移動先 `id` を用意する
- `minmax(0, 1fr)` で、main内の長いtableやcodeがgrid列を押し広げないようにする
- narrowではsidebarがmainの上に来る。`order` で視覚順を変えない
- off-canvasの開閉、focus trap、`aria-expanded` の手動同期は行わない
- 印刷時は `.nv-shell` が1列のblockになり、直接の子の `nav` は非表示になる。`aside` は内容を保持する

## Nativum外の実装境界

- sidebarの折りたたみ・永続化・レスポンシブな開閉状態はホストアプリの責務。必要なら `<details>` などのネイティブdisclosureを使う
- skip linkを視覚的に隠すCSSはホストアプリが用意する。`nv-visually-hidden` はfocusable要素を含められない
- 認証後のルーティング、現在ページの決定、ナビゲーション項目の生成はサーバー側の責務
