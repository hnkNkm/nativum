# App Shell

## Purpose

管理画面・ダッシュボードの「sidebar + main」を、CSS Gridの `.nv-shell` で組む。desktopでは2列、narrowでは1列に積む。off-canvasの開閉やfocus trapは行わず、DOM順・tab順を視覚順と一致させる。

`nv-shell` は `src/40-layout.css` の `nativum.layout` 層にあるlayout primitiveである。sidebarの開閉状態は持たない。サイドバーを折りたたむUIが必要なら、`<details>` などのネイティブdisclosureを検討するか、ホストアプリの責務にする。`examples/dashboard.html` はこのshellを使うreference implementationである。

## 構成要素

| 要素 | 役割 |
|---|---|
| `<div class="nv-container nv-shell">` | 2列のshell。最大幅と左右paddingは `nv-container` が担当 |
| `nav` または `aside`（直接の子） | sidebar。`nav` には `aria-label` を付ける |
| `main`（直接の子） | 本文。`id="main"` をskip linkの移動先にする |
| skip link | 最初のfocusable link。`#main` へ移動する。`nv-visually-hidden` はfocusable要素を含められないため、可視リンクかホストCSSで隠す |
| `nv-stack-sm` / `nv-stack-lg` | sidebar内・main内の縦方向の間隔 |

`nv-shell` は直接の子の `nav` / `aside` を1列目、`main` を2列目に置く。sidebarを `<div>` で包まない（包む場合はホスト側のgrid指定が必要）。

## 完成例

```html
<body>
  <a href="#main">本文へスキップ</a>

  <header class="nv-container" style="padding-block: var(--nv-space-4)">
    <nav class="nv-nav" aria-label="Examples">
      <strong>Acme Admin</strong>
      <a href="dashboard.html" aria-current="page">Dashboard</a>
      <a href="settings.html">Settings</a>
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

`src/40-layout.css` の骨格:

```css
.nv-shell {
  display: grid;
  grid-template-columns: minmax(12rem, 16rem) minmax(0, 1fr);
  gap: var(--nv-space-6);
  align-items: start;
}

.nv-shell > nav,
.nv-shell > aside {
  grid-column: 1;
}

.nv-shell > main {
  grid-column: 2;
  min-width: 0;
}

@media (max-width: 48rem) {
  .nv-shell {
    grid-template-columns: 1fr;
    gap: var(--nv-space-4);
  }

  .nv-shell > main {
    grid-column: 1;
  }
}
```

`minmax(0, 1fr)` は、main内の長いtableやcodeがgrid列を押し広げないようにするために必要である。

## フォールバック

- CSS Grid非対応では、`nav` → `main` の通常ブロックフローで縦に並ぶ。内容・リンク・フォームはすべて動作する。
- narrowでは1列になり、sidebarがmainの上に来る。`order` による視覚順の変更はしないため、DOM順とtab順は一致したままである。
- 印刷時は `.nv-shell` が1列のblockになり、直接の子の `nav` は非表示になる。`aside` は内容を保持する。印刷したくない `aside` はホストのprint CSSで隠す。
- JavaScriptは不要。off-canvasの開閉、focus trap、`aria-expanded` の手動同期はNativumの範囲外とする。

## アンチパターン

- `position: fixed` のoff-canvas sidebarと背景overlayを、JSなしのCSS state hackで再現する。
- `order` や `grid-row` で視覚順だけを入れ替え、tab順と一致させない。
- sidebarを `nav` / `aside` ではなく `div` にして、`role="navigation"` などのfake roleを付ける（`nav` を使う）。
- 複数の `nav` に `aria-label` を付けない（landmarkを識別できない）。
- `main` を複数置く、またはskip linkの移動先 `id` を用意しない。
- sidebarの開閉をcheckbox / radioの `:checked` で再現する（CSS checkbox hack）。
