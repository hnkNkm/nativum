# Security Contract — Agent向け

Nativum CoreのSecurity Contract。Agentが生成するHTML/CSSは常に以下を満たすこと。

```text
Nativum Core Security Contract

JavaScript runtime dependencies        0
TypeScript runtime dependencies        0
Third-party runtime dependencies       0
Transitive runtime dependencies        0
Executable install hooks               0
Remote runtime assets                  0
Telemetry                              0

Nativum Core implementation:
HTML + CSS only
```

> **No executable UI runtime and no implicit remote runtime resources.**

これは**Nativum Coreの実行時依存グラフ**についての契約であり、ホストアプリケーションのJavaScript (React / Vue / Svelte等) や開発環境のNix等は禁止対象ではない。

## Nativum Coreの実装に含めてはならないもの

```text
*.js / *.jsx / *.mjs / *.cjs
*.ts / *.tsx / *.mts / *.cts
*.mdx / *.vue / *.svelte / *.astro (JavaScript / TypeScript を埋め込む component 形式)

node_modules/
package-lock.json / pnpm-lock.yaml / yarn.lock / npm-shrinkwrap.json

vite.config.* / webpack.config.* / postcss.config.*
```

package.json自体はnpm配布metadataとして許容される。ただし存在する場合は:

```text
dependencies / optionalDependencies / peerDependencies が空
preinstall / install / postinstall / prepare 等の install hook なし
main / module / exports / bin に runtime JavaScript entry (.js .mjs .cjs .ts .tsx) なし (main は nativum.css)
```

## Remote依存の禁止

以下のようなremote依存をCSS・HTMLに含めてはならない。

```css
@import url("https://...");
```

```css
background-image: url("https://...");
```

- 外部Web Font、外部Icon Font、CDN stylesheetは使用しない
- 標準テーマはOS/system font stackのみを使用する (このSkillの `references/tokens.md` に記載の `--nv-font-sans` / `--nv-font-mono`)
- `--nv-select-icon` は**データURI** (`data:image/svg+xml`) であり外部依存ではない。これは禁止対象に含まれない
- アイコンが必要な場合も同様に、外部Icon FontやCDN画像ではなくデータURIまたはCSS描画で対応する

## Agentが生成するHTML/CSSに含めてはいけないもの

- `<script>` タグ (インライン・外部とも)
- `onclick` / `onload` 等のインラインイベントハンドラ属性
- `<link rel="stylesheet" href="https://...">` 等のCDN参照
- JSフレームワーク・ライブラリをNativum componentの実装として読み込むための要素
- `<div role="button" tabindex="0">` 等のネイティブ要素の再実装
- `<div role="dialog">` 等による自作モーダル

## verify.sh

リポジトリの `./tools/verify.sh` がexecutable supply-chain attack surfaceを機械検査する。Agentが生成したHTML/CSSがNativumプロジェクトに含まれる場合は、必ずこの検査を通過できること。

実行方法:

```sh
./tools/verify.sh
```

検査内容 (静的解析。実行時にネットワークが無いことの証明ではない。`dist/` は書き込まず、最初の違反では止まらず、違反 1 件ごとに `VERIFY FAIL: <message>` を 1 行出して全ての違反を報告し、終了状態 1 で終わる):

1. JS/TS runtime file (`*.js` `*.jsx` `*.ts` `*.tsx` `*.mjs` `*.cjs` `*.mts` `*.cts` と、JavaScript / TypeScript を埋め込む component 形式の `*.mdx` `*.vue` `*.svelte` `*.astro`。拡張子の大小文字は無視。この名前のシンボリックリンクも対象で、リンクは辿らない) が存在しない。`.git` は常に探索から除外し、`.direnv` / `.opencode` はローカルでは除外する (GitHub Actions の厳格モードでは検査する。下記)。それ以外のディレクトリ (git管理外・ignore済みを含む) に置いたヘルパースクリプトも対象になる
2. `node_modules/` ディレクトリと、lockファイル (`package-lock.json` / `pnpm-lock.yaml` / `yarn.lock` / `npm-shrinkwrap.json`) が存在しない
3. Node build config (ルートの `vite.config.*` / `webpack.config.*` / `postcss.config.*`) が存在しない
4. `package.json` がルートに存在する場合、passive artifact metadataであること (`dependencies` / `optionalDependencies` / `peerDependencies` が空、install hookなし、runtime JavaScript entryなし)
5. コミット済みの `dist/nativum.css` と `dist/SHA256SUMS` が、現在のCSSソースを一時ディレクトリへ `build.sh` した結果とバイト一致すること (`cmp`)。`dist/` は書き換えない。不一致なら `./tools/build.sh` で再生成して `dist/` をコミットする
6. CSS (Nativumのソース、`examples/` / `skills/` 配下、およびリポジトリ全体 (`.git` と、ローカルでは `.direnv` / `.opencode` を除く) の全 `*.css`。拡張子の大小文字は無視) に remote `@import` / `url()` / `src()` / `image-set()` / `image()` / `cross-fade()` (`http(s):` および `//host`) が存在しない。`src()` は `url()` の文字列形で、`image-set()` / `image()` / `cross-fade()` は `url()` なしで文字列を URL として読む関数 (関数名を列挙して検査するため、`a:not([href^="https://..."])` のような属性セレクタの文字列は対象外)。判定は `@import` / `url(` / `src(` の直後、`image-set(` / `image(` / `cross-fade(` 内の文字列の先頭のプロトコルだけを見るため、`data:` URI (`--nv-select-icon` の `data:image/svg+xml`) は対象外。CSSのエスケープ (`url(\68ttps://...)` / `@\69mport`)、コメント (`@import/**/"https://..."`)、複数行 (`url(` の改行後に `"https://..."`) も解釈して照合する。`@import` の直後が `data:` の stylesheet も失敗にする。`@import` の対象 (引用符付きの文字列、または `url(` / `src(` の中身) が `.css` で終わらない場合 (`?` / `#` 以降は許容) も失敗にする。さらに `font-family` に `url(` を含む宣言と、`url(` を含む `@font-face` も失敗にする (Web Fontの読み込み禁止)。CSS の生のテキストで `{` の直後が `{` `%` `#` のいずれかのものも `server-side template tag found in CSS` で失敗にする (Jekyll 等は front matter で始まる任意のファイルをテンプレートとして展開し、`url(` の中身を組み立てたり `url(` や `@import` を分けたりできるため。空白なしで書いたネストした id セレクタの圧縮済み CSS も失敗するので、`{` の後ろに空白か改行を入れる)。さらに、関数の外の文字列も対象にする: 引用符 + 任意の空白 + `http(s):` / `//` で始まる文字列 (`--u` に `"https://..."` を入れて `image-set(var(--u) 1x)` で読む形) は `remote URL string found in CSS` で失敗する (引用符の直前、空白を除いて `=` のものは対象外なので、属性セレクタ `a[href^="https://..."]` と `data:image/svg+xml` の `xmlns='http://...'` は通る。コメント・`content`・`@namespace`・`local()` の中の `"https://..."` は失敗する)
7. HTMLの検査対象は、`examples/` と `skills/` 配下の全 `*.html` / `*.htm` / `*.shtml` (拡張子の大小文字は無視。ディレクトリ配下を再帰的に走査する。配下にシンボリックリンクは無い (18)。6 の CSS も同じ) と、リポジトリ全体 (`.git` と、ローカルでは `.direnv` / `.opencode` を除く。リンクは辿らない。厳格モードの全てのリンクとローカルの追跡対象のリンクは先に失敗にするので、ここへ届くリンクは、ローカルの公式ディレクトリの外の未追跡のものだけで、名前が一致するものはリンク先を読む。リンク切れとディレクトリへのリンクは対象外) の同名のファイルの和集合。`examples/` と `skills/` にHTMLが1件も見つからなければ失敗する。markdown (`references/` を含む) は 16 の方法で別に検査する。リポジトリ全体にXMLとして解釈される文書型 (`*.svg` `*.svgz` `*.xhtml` `*.xht` `*.xml` `*.xsl` `*.xslt`) を置くと、中身を検査できないため失敗する (`.html` に埋め込んだインライン `<svg>` は許可し、通常どおり検査する)。タグ・属性名の大小文字は無視し、複数行に分けたタグも検査する (各ファイル全体 (本文も属性値も。URL になるのは属性値) の文字参照 (`&#104;` / `&colon;` 等。ASCII の範囲 (符号位置 1〜126) のみで、`&amp;` `&lt;` `&gt;` `&quot;` `&apos;` と数値でのそれらはデコードしない。名前付き参照は ASCII 記号を表すものだけ) を展開し、改行・タブを空白相当に正規化してから照合する。URLの先頭形・scheme では、ブラウザが削除する URL 中の改行・タブを無視して判定する。生の空白は無視しない)。CSSのエスケープ (`\68ttps` 等) は、CSSとして解釈される文脈 (inline `style` と属性の `url()` / `src()` / `image-set()` / `image()` / `cross-fade()`) の検査だけが、文字参照のあとに解釈したコピーでも照合する。開始タグ内の属性 (下記 8〜10) は 1 つずつ辿って判定するため、引用符あり値の中の `>`、`/` による属性区切り (`<img/src=...>`)、区切りなしで続く属性 (`alt="x"src=...`) も見逃さない。属性値や本文中の文字列は属性として扱わない
8. 同 HTML に `<script` / `<style` / `javascript:` / インラインイベントハンドラが存在しない。handler は任意の `on[a-z]+` 名が対象で、引用符あり (`onclick="..."` / `onclick='...'`) はどこに現れても、引用符なし (`onclick=alert(1)` / `onsecuritypolicyviolation=x` 等) は開始タグの属性位置にあるものを検出する (属性値や本文中の `once=` のような文字列は対象外)。ネストした文書も許可しない: `srcdoc` 属性 (任意の要素) と、`<iframe>` / `<frame>` / `<object>` / `<embed>` の `src` / `data` が `data:` で始まる文書 (`<img src="data:image/svg+xml,...">` や `<link rel=icon href="data:,">` は許可)。`data:` の stylesheet も許可しない: `rel` が `stylesheet` を空白区切りの token として含み (引用符あり・なし、大小文字は無視)、`href` が `data:` で始まる `<link>` (属性の順序は問わない)
9. 同 HTML の全ての開始タグについて、ランタイム資源属性 (`src` / `srcset` / `imagesrcset` / `data` / `poster` / `action` / `formaction` / `background` / `ping` / `href` / `xlink:href`、取得に使われる `codebase` / `classid` / `manifest` / `lowsrc` / `dynsrc` / `attributionsrc` / `archive` / `values`、SMIL で属性値を差し替える `to` / `from` / `by`) の値の先頭に `http:` / `https:` (`//` なしの `https:host` も含む) または スラッシュ・バックスラッシュ 2 文字 (`//` `\\` `/\` `\/`) が存在しない (要素は問わない。`<track src>` / `<a ping>` / `<body background>` / `<object codebase>` / SVG の `<image href>` や `<use xlink:href>` / `<set to>` も対象。値の引用符あり・なしの両方を検査し、引用符内の先頭の空白は無視する。`srcset` / `imagesrcset` は各候補の先頭、`ping` / `attributionsrc` は空白区切りの各 token の先頭、`archive` は空白またはカンマ区切りの各 item の先頭、`values` は `;` 区切りの各 item の先頭が対象。値の途中に現れる URL 文字列 (クエリ文字列や `data:` URI) は対象外。相対パスや `action="#"` は許可)。`<a>` / `<area>` の `href` / `xlink:href` (遷移リンク) は対象外。`<meta>` の `content` 内の remote URL (どの `<meta>` でも対象) と、`http-equiv="refresh"` を持つ `<meta>` の refresh 形式 (`0;url=//host/` / `0;url=https:host` / `0;//host/`) の remote / protocol-relative な遷移先 (`http-equiv` と `content` の順序、引用符の有無は問わない。`content="2024 // roadmap"` のような通常の文章は対象外)、`url()` の remote 参照も引用符の有無を問わず失敗にする。`url()` / `src()` は inline `style` だけでなく任意の属性 (SVG の `fill` / `filter` / `mask` / `clip-path` / `cursor`、`title="url(https://...)"` 等) が対象で、`url(#id)` や相対パスは許可する。`url()` なしで文字列を URL として読む `image-set("https://..." 1x)` / `image("https://...")` / `cross-fade("https://...", ...)` も同じ属性で対象にする (引用符は属性自身とは別の種類。本文中の文字列は対象外)。これらの `url()` / `src()` / `image-set()` / `image()` / `cross-fade()` は CSS のエスケープ (`url(\68ttps://...)`) を解釈した状態でも照合する。引用符は文字参照 (`&quot;` `&apos;` `&#34;` `&#39;` `&#x22;` `&#x27;`) でもよく、`url(&quot;https://...&quot;)` や meta refresh の `url=&quot;//host/&quot;` も失敗する。inline `style` の値の中では、`url()` の外の文字列 (`--u:'https://...'`) も、直前 (空白を除く) が `=` でなければ `remote URL string found in inline style of official examples` で失敗する (`style="content:'https://example.com'"` も。`style` 以外の属性の文字列は対象外)。URL の先頭の前の空白は、生の制御文字 (0x01〜0x08・0x0E〜0x1F) も同じに読み飛ばす (ブラウザは入力の先頭の 0x00〜0x20 を取り除く)。scheme の途中の制御文字は取り除かれないので相対 URL のまま通る
10. 同 HTML に `role="button"` の div / span 再実装が存在しない (`role="button link"` のような空白区切りの token のいずれかが `button` なら失敗。単一・二重引用符、引用符なしを検査する)
11. text field 用の `:where()` selector list が、CSSソース内の重複箇所で同一内容であること (CSS実装の内部整合検査。新しい input type を足すときは全箇所を同一に更新する)
12. 拡張子が HTML / CSS / XML 文書型 / markdown のどれでもないファイル (`.txt` `.php`、拡張子なし等) も、先頭 2048 バイト (NUL と BOM のバイトを除き、先頭の空白 (空白・TAB・LF・CR・FF) は読み飛ばす。ブラウザは最大 1445 バイトの中で先頭の空白を読み飛ばして判定するので、それを超える幅にしてある) が `<!` または `<` + 英字なら HTML として 7〜10 の検査を受け、`<?` (XML 宣言・サーバ側スクリプト) なら中身を検査できないため失敗する。ブラウザや Content-Type を付けないサーバが、先頭が markup のファイルを拡張子に関係なく HTML として解釈するため。`<3` で始まるものや普通の文章、バイナリは無視する。markdown は内容判定せず、16 の検査を受ける。`.html` 等の HTML・CSS・markdown の検査対象が NUL バイトを含む場合 (UTF-16 で保存したファイル等) も失敗する (grep で検査できないため)
13. 同 HTML に server-side include (`<!--#` の直後が英字: `<!--#include` / `<!--#exec` 等。大小文字は無視) が存在しない。`<!-- #region -->` や条件付きコメント `<!--[if IE]>` は許可
14. stylesheet の `<link>` (`rel` が `stylesheet` を空白区切りの token として含み、`href` を持つもの。属性の順序は問わない) の `href` は `.css` で終わる (`?` / `#` 以降と、引用符内の前後の空白は許容)。`href` なしの `<link>` や他の `rel` は対象外。HTML は最初の `href` だけを使うため、`href` が 2 つ以上ある stylesheet の `<link>` も失敗する
15. 同 HTML に server-side template tag が存在しない。正規化コピー上のリテラルの `<?` と `<%` (`<?php … ?>` / `<?= … ?>` / `<% … %>`。コード例は `&lt;?php` のように書けば `<` がデコードされないので無害。`.html` が `<?xml` 宣言で始まる場合も失敗する) と、HTML の検査対象の生のテキストで `{` の直後が `{` `%` `#` のいずれかのもの (Liquid / Jinja / Twig / Nunjucks / Go 等。`#` はコメント構文で、出力から消えるのでタグ名や属性名を途中で分けられる。コード例は `&#123;&#123;` と書く)。markdown にも同じ生のテキストの規則がある (16)
16. markdown (`*.md` / `*.markdown`。`examples/` と `skills/`、およびリポジトリ全体。`references/` を含む) は **raw HTML をコードの外に置けない** (コメントを含む。`<` の直後が ASCII 英字・`/`・`!`・`?` のものは、autolink の `<https://...>` と `<user@example.com>` 以外は `raw HTML found in markdown` で失敗する。生の HTML を通す renderer が `<script>` や `<img src=https://...>` を描画時に生きた markup にし、link の `<a href="...">` の `"` が開いたままの属性値を閉じうるため)。コードと認識できた部分を除いた全体は、7〜10・13・14 の HTML の検査と `<?` / `<%` の検査も受ける。markdown の画像 (`![` を含む段落の `](宛先)` の宛先と、画像のあるファイルの `[ref]: 宛先`) は `<img src>` として検査し、宛先がバックスラッシュを含む `](宛先)` と `[ref]:` はバックスラッシュを除いた `<a href>` としても検査する (`javascript\:` は `javascript:` の href になるため。remote の `<a href>` は許可のまま)。山括弧で囲んだ宛先は、`<` から最初の `>` まで (無ければ行末まで) の全体を検査する (`<` の直後に空白を残す renderer があるため)。さらに、コードの除去とは別に、markdown の生のテキストで `{` の直後が `{` `%` `#` のいずれかの箇所は、コードの中でも `server-side template tag found in markdown` で失敗する (Jekyll / Eleventy / Hugo / Zola / MkDocs 等の静的サイト生成ツールは markdown の変換前にソース全体をテンプレートとして展開するため。`#` は Jinja / Twig / Nunjucks / Go 等のコメント構文で、出力から消える。表示したいときは、コードの外で `&#123;&#123;` と書く)。同じく生のテキストの行が、(i) 左波括弧の直後のコロン (kramdown の IAL 等は全てこれで始まる)、(iii) 1 行の中で左波括弧と右波括弧の間にある等号 (間の左波括弧は無視する。Python-Markdown・markdown-it-attrs・Pandoc の属性)、(M) 左波括弧の後ろに波括弧・引用符・バッククォート・丸括弧・角括弧・セミコロン・小なり以外のバイトだけが続いて等号が来る形 (改行はまたぐが空行はまたがない。閉じの右波括弧は要らない。Pandoc の raw 属性と、Pandoc が複数行にわたって読む属性を含む) のどれかに当たるときも、コードの中でも `attribute list syntax found in markdown` で失敗する (これらの renderer は波括弧の中の key=value を要素の属性にし、引用符なしの on 属性・remote の src・style にもなり、Pandoc の raw 属性はコードの内容をそのまま HTML にするため。波括弧の中に等号を含む CSS・JSON・シェルの 1 行や、波括弧の行の次の行に等号のあるコードも失敗する。表示したいときは、コードの外で左波括弧を `&#123;` と書く)。モデルは CommonMark + GFM で、上に挙げた構文以外の方言 (波括弧を使わない MultiMarkdown 風の属性、他の renderer の独自記法、MDX の中身等) は扱わない。書き方は下記の「markdownに禁止markupを引用する」に従う
17. ファイル名: 木全体の全てのエントリ (ファイル・ディレクトリ・シンボリックリンクの種類を問わず、リンク切れやディレクトリへのリンクも。`examples/` と `skills/` もリポジトリ全体も、リンクは辿らずに列挙する) の名前と、ローカルで git の作業ツリーなら索引の全てのパスのうち、空白・TAB 等の ASCII 制御文字 (改行を含む)・glob 文字 `*` `?` `[`・`"`・`\`・`:` を含むものと、先頭が `-` のものは `unverifiable file name found: <path>` (制御文字は `?` で表す) で失敗する。検査対象の一覧は 1 行 1 パスで未クォートに反復されるため、これらの名前は別のパスや別のファイルに展開される (`x[1].html` は `x1.html` を読む)、黙って落ちる、`git ls-files` の C 形式のクォートや `grep -n` の `パス:行番号:本文` のせいで報告するパスが違う、オプションとして読まれる、のいずれかになるからである。非 ASCII (`日本語.md`) と、`'` `$` `{` `}` `;` `&` `(` `)` `+` `,` `=` `@` `~` `#` `%` は使える。この検査は何かを読む前に最初に行う。ローカルでは先頭が `.` の最上位ディレクトリの未追跡のエントリは対象外で、CI の厳格モードだけが検査する。Skill の例を単独で検査する `check-skill-examples.sh` も、自分が読む 3 つのディレクトリ (Nativum のソースと、Skill の `examples/` と `references/`) の下の全てのエントリに同じ検査をし、`EXAMPLES FAIL: unverifiable file name found: <path>` で失敗する (そのスクリプトは一覧をクォートして 1 行ずつ読むので、実際に扱えないのは改行を含む名前とメッセージに出すパスの制御文字だけである。他の文字まで弾くのは、検査できる名前の定義を `verify.sh` と 1 つにするため)
18. シンボリックリンク: 検査する木にシンボリックリンクを置けない。`examples/` と `skills/` と Nativum のソースのディレクトリ (ルート自身も) の下は、リンク先が何であっても (通常ファイルでも、リポジトリの中のファイルでも) `unverifiable symlink found: <path>` で失敗する (名前の検査 (17) の直後、何かを読む前)。CI の厳格モードは木全体 (`.git` を除く) に同じ規則を適用し、ローカルで git の作業ツリーなら、索引のパス (追跡対象とステージ済み) のうちディスク上でリンクになっているもの (途中のディレクトリがリンクに置き換わっているものも) が失敗する。理由: git が保存するのはリンク先のパスの文字列だけで、リンク先の中身ではなく、リンク先は検査を走らせる環境が決める (`/etc/hosts` のように環境ごとに違うファイル、リポジトリの外のファイル、`.git/` の中、リンク切れ、ディレクトリ) ので、検査した内容がリポジトリの内容と同じだとは言えない。ディレクトリへのリンクが作る探索の循環 (`find -L` は BSD (macOS) では黙って許し GNU (CI) では失敗して、同じツリーの結果が環境で変わる) も、これで起きない。報告するパスはリンク自身のパスである。検査しないもの: ローカルでの公式ディレクトリの外の未追跡のリンク (nix の `result` や `.direnv/` の下のツール状態のリンク等。厳格モードだけが検査する) と、git の作業ツリーの外にある木・索引が空の木の、公式ディレクトリの外のリンク。`check-skill-examples.sh` も単独で、自分が読む 3 つのディレクトリの下に同じ検査をし、`EXAMPLES FAIL: unverifiable symlink found: <path>` で失敗する (名前が `.md` / `.html` / `.css` に合っても通常ファイルでないもの、例えばディレクトリや FIFO は読まずに飛ばす)
19. submodule (18 の直後、何かを読む前。検査した内容と git が配る内容を一致させる規則の 2 つ目): `.gitmodules` という名前のエントリ (大文字小文字は区別しない。種類も、木のどこにあるかも問わない) は `unverifiable submodule found: <path>` で失敗する。ローカルで git の作業ツリーなら、索引のパスのうちディスク上でディレクトリ (リンクではない) のものも gitlink (別のリポジトリのコミット ID) として同じメッセージで失敗する。理由: GitHub Actions の `actions/checkout` は submodule を取得しないので CI は空のディレクトリを検査するだけで、再帰的に clone した利用者は誰も検査していない内容を受け取る。`.gitmodules` の無い gitlink は、厳格モードでは空のディレクトリで何も届けないので対象外。`check-skill-examples.sh` はこの検査を持たない
20. git の属性ファイル (19 の直後、何かを読む前): `.gitattributes` という名前のエントリ (大文字小文字は区別しない。種類も、木のどこにあるかも問わない。中身が空でも `* text=auto` だけでも失敗する。属性の構文は解釈しない) は `unverifiable git attributes file found: <path>` で失敗する。探索は、厳格モードは `.git` だけを除き、ローカルでは先頭が `.` の最上位エントリを除く (最上位の `.gitattributes` 自身は見る) 探索に、git の作業ツリーでは索引のパスを加える (追跡対象の `.github/.gitattributes` はローカルでも失敗する)。理由: 属性は作業ツリーや `git archive` のバイトを、検査した blob と違うものにする。`working-tree-encoding=UTF-7` では blob の `<script>` が checkout では `+ADw-script+AD4-` になり、checkout を読む検査はタグを見ない。`export-subst` は `git archive` の出力で `$Format:%b$` をコミットメッセージの本文に置き換えるので (GitHub の source archive や Nix の `github:` 入力)、コミットメッセージが検査していない markup を注入できる。`filter=lfs` のような filter や `ident` / `eol` / `text` の変換も差を作る。リポジトリの外の属性 (`.git/info/attributes`、グローバル・システムの git 設定) はリポジトリの内容ではないので対象外。`check-skill-examples.sh` はこの検査を持たない

`VERIFY OK` は上記の静的検査を通過したことであり、Security Contract 全体や実行時の非通信を証明しない。失敗した場合は出力される `VERIFY FAIL: ...` の内容に従って修正する。1 回の実行で全ての違反が出る: 違反したファイルは検査ごとに 1 行で、メッセージの末尾にそのファイルのパスが付く (markdown の行の検査は `<path>:<line>`。ファイルごとに最初の 1 件)。1 つの検査の出力は 20 行までで、超えた分は `<message>: (N more not shown)` の 1 行にまとまる。ファイル名の違反と、リンク・submodule・属性ファイルの違反は、その段階の全てを報告してから止まる (読むものが検査の前提と違ってしまうため)。NUL バイトを含むファイルは報告して、内容の検査から外す。検査に使う `grep` / `find` / `sort` / `awk` / `tr` / `dd` / `cmp` / `git` や一時ビルドの `build.sh` 自体がエラーで終了した場合も「違反なし」とはみなさず、違反とは別の `VERIFY FAIL: 内部エラー: ...` として失敗する。それ以外のコマンドの失敗で止まった場合と、`HUP` / `INT` / `TERM` による中断 (中断のあとに `VERIFY OK` は出ない) も、メッセージなしで終わらず同じ形の内部エラーになる。検査は呼び出し元のロケールに依らず `LC_ALL=C` でバイト単位に行う (macOS の BSD `grep` は UTF-8 ロケールで不正なバイト列を含む行を黙って読み飛ばすため)。

環境変数 `GITHUB_ACTIONS=true` (GitHub Actions は常に設定する。`CI` は見ない) のときは厳格モードで動き、全ての探索が `.git` だけを除外して `.direnv` / `.opencode` や先頭が `.` のディレクトリも検査する。ローカルではこれらにツールの実行時ファイルが入るため `.direnv` / `.opencode` は除外し、内容判定 (12) の対象からは先頭が `.` の最上位ディレクトリも外す。markdown (16) は、ローカルでも git の作業ツリーなら、先頭が `.` の最上位エントリ (`.github/` 等) にある追跡対象 (ステージ済みを含む) のファイルを検査する。未追跡のファイル (`.omp/` 等のツール状態) は厳格モードだけが検査する。リポジトリの外 (git が作業ツリーではないと答える場合、または git が失敗するか `git` コマンドが無くても祖先に `.git` が無い場合) は、その旨が 1 行表示されて、この分と索引のファイル名の検査 (17) は省かれる。作業ツリーでも索引にこのツリーのファイルが無い場合 (他のリポジトリの中に置いた未追跡のツリー、最初の `git add` の前等) は、同じ分が省かれるので同じ形の 1 行が表示される。リポジトリの中なのに git が失敗する場合 (「dubious ownership」、壊れた git の設定や `.git` 等) と、リポジトリの中なのに `git` コマンドが無い場合は、検査を黙って省かず内部エラーで失敗する (後者は git をインストールするか、変更を commit した clean な clone を厳格モードで検査する)。表示された git のメッセージに従って直す (「dubious ownership」なら `git config --global --add safe.directory <path>`)。厳格モードの検査をローカルで再現するには、新しい clone で `GITHUB_ACTIONS=true ./tools/verify.sh` を実行する。

## markdownに禁止markupを引用する

コードと認識できた部分だけが検査から外れる。それ以外は失敗するので、文書の側を書き換える。スペースなしの `x<y`、コードの外の `Vec<T>` や `<path>` のような placeholder も raw HTML として失敗するので、コードに入れる。

テンプレート構文は例外で、`{` の直後が `{` `%` `#` のいずれかの並びは、コードの中でも失敗する (静的サイト生成ツールはコードブロックの中も展開するため。`#` はコメント構文)。表示したいときは、`&#123;&#123;` のように文字参照で、コードの外に書く。見出しに波括弧付きの id を付ける書き方も失敗する。

属性リスト構文も同じ扱いで、左波括弧の直後のコロンを含む行、1 行の中の波括弧の組の内側に等号を含む行、左波括弧の後ろに引用符・括弧・波括弧・セミコロン・小なり以外だけが続いて等号が来る行 (次の行をまたぐので、波括弧の行の次の行に代入があるコードやシェル関数も対象。空行でとぎれる) は、コードの中でも失敗する (renderer ごとにコードの扱いが違うため)。CSS の 1 行規則の `filter: alpha(opacity=50)`、JSON の値の等号、シェルのパラメータ展開の既定値代入のようなものも対象なので、複数行に分けて引用符を先に置くか、波括弧を `&#123;` と書く。

波括弧を使わない属性も同じ扱いで、コードの中でも失敗する (MultiMarkdown 6 と Pandoc の `mmd_link_attributes` は、参照定義とインラインのリンク先の destination・title の後ろの `key=value` を要素の属性にし、引用符なしの on 属性や remote の `srcset` も属性になるため)。識別子 (英字・`_`・非 ASCII のバイトで始まり、数字・`-`・`:`・`.` が続いてよい) の直後の等号が、参照定義の行 (行頭の空白・引用記号・箇条書きや番号の印の後ろでもよい。ラベルが `^` で始まる脚注は除く) のラベルより後ろの全体 (destination も含む)、その次の行から次の空行か次の参照定義の行までの継続行 (箇条書き・引用・定義リスト・脚注の中の定義は空行のあとの字下げした行も、destination が空の定義は空行を越えた次の非空行も)、インラインのリンク先 (閉じ角括弧の直後の開き丸括弧から、閉じ丸括弧か空行まで) の全ての語の先頭 (次の行でもよい。属性でない語があってもそこで終わらず、閉じるまで読む。title や `<` `>` の中、destination の中の引用符の後ろも調べる) のどれかにあれば失敗する。renderer の字句解析を真似ず、曖昧な所は両方の読み方を調べる過大側の規則なので、属性の名前と値は見ず、`width=40px` のような無害なものも対象で、title の中の「空白 識別子 等号」、定義の直後 (空行なし) の文章の等号、定義に見えるだけの行も同じ。閉じ角括弧と開き丸括弧の 2 文字 (文章やコードで引用したもの、書きかけのリンク) も、閉じ丸括弧より前に 識別子 等号 の語が同じ段落にあれば失敗するので、`](宛先)` のように閉じ丸括弧まで書くか、2 文字を言葉で書く。等号は `&#61;` と書くか、定義の後ろに空行を置く。

参照定義では、引用符の後ろの等号も、間に何があっても失敗する (destination・title・`<` `>` の中のどれでも。MultiMarkdown は引用符を `src`・`title` の中で閉じずに出すので、`/` や余計な字のあとの名前も属性名として出力に現れる)。CR 1 つ (CRLF でない) は空白・TAB と同じ区切りとして読み、インラインのリンク先も同じ。

- 認識される: fenced code block (行頭 0〜3 個の空白で、バッククォートまたは `~` を 3 個以上並べて開き、同じ文字を開き以上並べた行で閉じる。閉じの字下げも 0〜3 個) と、1 行の中で開いて閉じる inline code span
- 段落の残りで認識されなくなる: 同じ行に閉じのない、または直前にバックスラッシュのあるバッククォート、link の `](` から `)` までの中のバッククォート、bare URL (`://` や `www.` を含む語) の直後のバッククォート、表のセルの中の `|` を越える span
- ファイルの残りで認識されなくなる: block quote や list marker の後ろの fence、TAB や 4 個以上の空白で始まる fence、front matter の中の fence、UTF-8 BOM、行の途中の CR
- 過検出になりうるもの: バックスラッシュで書いたタグ (`\<tag>`)、山括弧で囲んだ link の宛先 (`[x](<my file.md>)`。山括弧なしで書き、空白は `%20` にする)、画像と同じ段落の remote link、`[![a](b.png)](https://...)`、画像のあるファイルの remote の参照定義、次の行へ続く inline code span

## 生成物の確認手順

1. HTMLを書き終えたら `<script>`・イベントハンドラ属性・CDN参照が無いことを確認する
2. `@import` / `url(...)` に `https://` が無いことを確認する
3. 使用したクラス・CSS変数が Nativum Skill の `references/` に実在することを確認する
4. 可能なら `./tools/verify.sh` を実行する
