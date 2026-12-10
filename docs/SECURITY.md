# Security Policy

## 基本方針: Passive Security

Nativumは **Passive Native Web UI System** であり、実行時セキュリティを「監査」ではなく「**含まないこと**」で成立させる。

> **No executable UI runtime and no implicit remote runtime resources.**

## Nativum Core Security Contract

Nativum Coreは以下を保証する。

| 項目 | 保証 |
|---|---|
| JavaScript runtime dependencies | 0 |
| TypeScript runtime dependencies | 0 |
| Third-party runtime dependencies | 0 |
| Transitive runtime dependencies | 0 |
| Executable install hooks | 0 |
| Remote runtime assets | 0 |
| Telemetry | 0 |

```text
Nativum Core implementation:
HTML + CSS only
```

この契約は**Nativum Coreの実行時依存グラフ**についてのものであり、開発環境のNix / nixpkgs / flake-utilsや、ホストアプリケーション自身の技術スタック (React等) を対象に含めない。

「zero-dependency」という表現は、`zero third-party runtime dependencies` や `zero transitive runtime dependencies` のように対象を明確にして使用する。

## CSSも無害ではない

「JavaScriptがないから絶対安全」という表現は誤り。CSSにも外部通信につながる仕組みが存在する。

```text
@import
url()
@font-face
remote resource loading
```

Nativum Coreでは以下を禁止する。

```text
remote @import
remote url()
remote Web Font
remote Icon Font
remote images
remote stylesheets
implicit network resource loading
```

data URIによるNativum自身に埋め込まれた静的asset (例: `<select>` の矢印アイコン) は許容する。

## 配布物への制約

Nativumをnpm等のpackage managerで配布する場合も、中身はpassive artifactのみとする。

- `dependencies` / `optionalDependencies` / `peerDependencies` は空
- install lifecycle script (`preinstall` / `install` / `postinstall` / `prepare` 等) なし
- binary downloader / remote code downloader / native addon / telemetry なし
- runtime JavaScript なし

package managerは配送手段であり、実行時アーキテクチャではない。

## ホストアプリ側での導入時検証 (vendoring)

`./tools/verify.sh` はリポジトリ側 (Coreと公式example) の静的検査であり、ホストアプリが配置した `nativum.css` の同一性は検査しない。Release資産をvendorする場合は、次の整合性検証をデプロイ工程に組み込む。

```sh
# 1. バージョンをタグで固定する (浮動ブランチ・latest URLを使わない)
TAG=v0.3.1   # 導入するReleaseタグ (例)
BASE="https://github.com/hnkNkm/nativum/releases/download/$TAG"

# 2. 同じタグのReleaseから nativum.css と SHA256SUMS を取得する
curl -LO "$BASE/nativum.css"
curl -LO "$BASE/SHA256SUMS"

# 3. vendorディレクトリでデプロイ前に検証する
sha256sum -c SHA256SUMS        # Linux
shasum -a 256 -c SHA256SUMS    # macOS
# 期待される出力: nativum.css: OK

# 4. upgrade時は新しいタグで 1〜3 を再実行する
#    (SHA256SUMSは同一リリース由来のもののみ使用する)
```

`SHA256SUMS` は `tools/build.sh` が `dist/nativum.css` から生成する (`sha256sum` 互換フォーマット、対象は `nativum.css` のみ)。検証が失敗したら配置を中止し、Supply chain改変の可能性があるため公開IssueではなくPrivate Vulnerability Reportingで報告する。

## 自動検査

```sh
./tools/verify.sh
```

は、executable supply-chain attack surfaceの検出を目的とし、以下を機械検査する。

```text
ファイル名 (木全体の全てのエントリ (ファイル・ディレクトリ・リンクの種類を問わない。リンク切れも) の名前と、ローカルで git の作業ツリーなら索引の全ての名前。何かを読む前に最初に検査する):
  空白・TAB 等の ASCII 制御文字 (改行を含む)・* ? [ の glob 文字・" ・\ ・: を含む名前と、先頭が - のパスは
  unverifiable file name found: <path> で失敗する (制御文字は ? で表す。理由は「ファイル名」の段落)
シンボリックリンク (木にシンボリックリンクを置かせない。リンクは辿らずに列挙する。名前の検査の直後、何かを読む前):
  公式ディレクトリ src/ examples/ skills/ の下 (ルート自身も) に 1 つでもあれば、リンク先が何であっても unverifiable symlink found: <path> で失敗する。
  厳格モードは木全体 (.git を除く)、ローカルの git 作業ツリーは索引のパスのうちディスク上でリンクのものを、同じ規則で検査する (理由は「git が配る内容と検査した内容を一致させる」の段落)
submodule (シンボリックリンクの検査の直後、何かを読む前):
  .gitmodules という名前のエントリ (大文字小文字は区別しない。種類も場所も問わない) と、ローカルの git 作業ツリーでは索引のパスのうちディスク上でディレクトリのもの (gitlink) は
  unverifiable submodule found: <path> で失敗する (理由は同じ段落)
git の属性ファイル (submodule の検査の直後、何かを読む前):
  .gitattributes という名前のエントリ (大文字小文字は区別しない。種類も場所も問わない。中身は見ない。ローカルの git 作業ツリーでは索引のパスも) は
  unverifiable git attributes file found: <path> で失敗する (理由は同じ段落)
JS/TS runtime files (*.js *.jsx *.ts *.tsx *.mjs *.cjs *.mts *.cts と、JavaScript / TypeScript を埋め込む component 形式 *.mdx *.vue *.svelte *.astro。-iname, -type f と、この名前の
  シンボリックリンク (辿らない);  .git を prune。.direnv / .opencode はローカルでは prune し、GitHub Actions の厳格モードでは検査する)
<script> / <style> in official HTML (examples/ と skills/ に加え、リポジトリ全体の全 *.html / *.htm / *.shtml。
  タグ・属性名の大小文字は無視し、複数行に分けたタグも検査する。ファイル全体 (本文も属性値も) の
  文字参照 (&#104; / &colon; 等。URL になるのは属性値) は検査前にデコードする)
onclick / onload / onerror 等のインラインイベントハンドラ (任意の on[a-z]+ 名。
  引用符ありの値 (on[a-z]+=" / on[a-z]+=' ) はどこでも、引用符なしの値 (onclick=alert(1) や
  onsecuritypolicyviolation=x 等) は開始タグの属性位置にあるものを検出する。属性値や本文中の文字列は対象外)
javascript: URL (&#115; や &colon; の文字参照、URL 中の改行・タブを使った形を含む)
remote form action / button formaction (http(s): および protocol-relative //host)
remote resource attributes (任意の開始タグの src/srcset/imagesrcset/data/poster/action/formaction/
  background/ping/href/xlink:href と、取得に使われる codebase/classid/manifest/lowsrc/dynsrc/
  attributionsrc/archive/values、SMIL で属性値を差し替える to/from/by。値の先頭が
  http: / https: (// なしの https:evil も含む) または スラッシュ・バックスラッシュ 2 文字
  (// \\ /\ \/ のどれでも)。値の引用符あり・なしの両方を検査し、
  引用符内の先頭の空白は無視する。srcset / imagesrcset は各候補の先頭、ping / attributionsrc は空白区切りの
  各 token の先頭、archive は空白またはカンマ区切りの各 item の先頭、values は ; 区切りの各 item の先頭が
  対象で、値の途中の URL 文字列 (クエリ文字列・data: URI) は対象外。属性は開始タグ内で
  1 つずつ辿って判定するため、引用符あり値の中の >、/ による属性区切り、
  区切りなしで続く属性 (alt="x"src=...) も見逃さない)。
  <a> / <area> の href / xlink:href (遷移リンク) はランタイム資源とみなさない
meta の content の remote URL (http(s)://。引用符あり・なし。どの meta でも対象) と、
  http-equiv="refresh" を持つ meta (http-equiv と content の順序は問わない。引用符あり・なし。url= の後の引用符は &quot; 等の文字参照でも同じ) の
  refresh 形式 (0;url=//host/ や 0;url=https:host、0;//host/) の remote / protocol-relative な遷移先
url() / src() / image-set() / image() / cross-fade() による http: / https: / // / \\ 参照 (inline style は引用符あり・なし。
  style 以外の任意の属性 (SVG の fill / filter / mask / clip-path / cursor、SMIL の to 等) も対象。
  title="url(https://…)" のような属性も検出する。url(#id) や相対パスは対象外。src() は url() の文字列形。
  url() なしで文字列を URL として読む image-set("https://…" 1x) / image("https://…") /
  cross-fade("https://…", …) も、属性自身とは別の種類の引用符で始まる文字列を検査する。
  引用符は文字参照でもよい (&quot; &apos; &#34; &#39; &#x22; &#x27;。; なしの &quot や、先頭に 0 を足した形も):
  ブラウザは属性値をデコードしてから CSS として読むので、url(&quot;https://…&quot;) や image-set(&apos;//…&apos; 1x) は remote を読み込む。
  関数名を列挙して検査するため、本文中の文字列や a:not([href^="https://…"]) のような属性セレクタは対象外。
  CSS として解釈される文脈なので、CSS エスケープ (url(\68ttps://…) 等) を解釈した状態でも検査する)
inline style の値の中の、http(s): または // で始まる文字列 ('https://…'、&quot;//…&quot;。関数の外でも検査する:
  --u:'https://…' と image-set(var(--u) 1x) の組が画像を読み込むため)。文字列の直前 (空白を除く) の文字が = のものと、
  style 以外の属性の文字列 (title="'https://…'") は対象外。style="content:'https://example.com'" のような読み込みに使われない文字列も検出する
srcdoc 属性 (任意の要素) と、iframe / frame / object / embed の src / data が data: で始まる文書
  (ネストした文書は中身を確実に検査できないため official example では許可しない。
  img や link の data: URI は許可する)
<link> の data: stylesheet (rel が stylesheet を空白区切りの token として含み、href が data: で始まる。
  属性の順序は問わない。<link rel=icon href="data:,"> 等は許可)
<link> の stylesheet の href が .css で終わること (rel が stylesheet を空白区切りの token として含み、href を持つ
  <link>。? / # 以降と引用符内の前後の空白は許容。属性の順序は問わない。href なしや他の rel は許可。
  HTML は最初の href だけを使うため、href が 2 つ以上ある stylesheet の <link> も失敗)
server-side include (<!--# の直後が英字: <!--#include / <!--#exec 等。<!-- #region --> や <!--[if IE]> は許可)
server-side template tag (HTML の正規化コピー上のリテラルの <? と <%: <?php … ?> / <?= … ?> / <% … %>。コード例の &lt;?php は
  < がデコードされないので許可。.html が <?xml 宣言で始まる場合も失敗する) と、HTML の検査対象の生のテキストで左波括弧の直後が左波括弧・%・# のいずれかのもの
  (Liquid / Jinja / Twig / Nunjucks / Go 等のテンプレート。# はコメント構文で、出力から消えるのでタグ名や属性名を途中で分けられる。&#123;&#123; は許可)
markdown の生のテキスト (コードの中も含む) で左波括弧の直後が左波括弧・%・# のいずれかのもの (server-side template tag found in markdown。
  Jekyll / Eleventy / Hugo / Zola / MkDocs 等は markdown の変換前にソースをテンプレートとして展開するため、コードブロックの
  中も対象。コードの外で &#123;&#123; と書けば許可。見出しに波括弧付きの id を付ける書き方も失敗する)
markdown の生のテキスト (コードの中も含む) の行が次のどれかに当たるもの (attribute list syntax found in markdown。ファイルごとに最小の行番号を示す)。
  (i) 左波括弧の直後のコロン (kramdown の IAL・ALD・拡張)。(iii) 1 行の中で、左波括弧の後ろに右波括弧以外のバイト・等号・右波括弧以外のバイト・右波括弧の順に並ぶ (値の中の左波括弧では止まらない)。
  (M) 左波括弧の後ろに、波括弧・引用符・バッククォート・丸括弧・角括弧・セミコロン・小なり以外のバイトだけが続いて等号が来る (改行はまたぐが空行はまたがない。閉じの右波括弧は要らず、
  左波括弧の直後の等号 (Pandoc の raw 属性) も含む。Pandoc の属性が複数行にわたる形を拾う)。kramdown / Python-Markdown (attr_list) / markdown-it-attrs / Pandoc は波括弧の中の key=value を
  要素の属性にし、Pandoc はコードの直後の raw 属性で内容を HTML として出力する。cmark-gfm は本文のままだが、renderer は文書ごとに違う。コードの外で &#123; と書けば許可。
  波括弧の行の次の行に等号を持つ CSS / JSON / シェルのコードも、コードの中でも失敗する
  (R) 波括弧を使わない属性。MultiMarkdown 6 と Pandoc (mmd_link_attributes) は、参照定義とインラインのリンク先の destination・title の後ろの key=value を要素の属性にする
  (引用符なしの on 属性・remote の srcset・style も属性になる)。識別子 (英字・下線・非 ASCII のバイトで始まり、数字・ハイフン・コロン・ピリオドが続いてよい) の直後の等号が、
  (Ra) 参照定義の行 (行頭の空白・引用記号・箇条書きや番号の印の後ろの、角括弧のラベルとコロン。ラベルが ^ で始まる脚注は除く) の、ラベルより後ろの全体 (destination も含む。Pandoc は最初の語が 名前=値 なら属性として読む) と、
  その次の行から次の空行か次の参照定義の行までの継続行 (箇条書き・引用・定義リスト・脚注の中の定義は空行のあとの字下げした行も、destination が空の定義は空行を越えた次の非空行も) にあるか、
  (Rb) インラインのリンク先 (閉じ角括弧の直後の開き丸括弧から、閉じ丸括弧か空行まで) の全ての語の先頭 (次の行でもよい。属性でない語があってもそこで終わらず、閉じるまで読む。引用符・括弧の title、< > の中、destination の中の引用符の後ろも調べる) にあるもの。
  renderer の字句解析を真似るのではなく、曖昧な所は両方の読み方を調べて過大側に倒してある (MultiMarkdown 6.8.0 と Pandoc 3.11 の HTML 出力に対する差分 fuzz と、別言語で書いた参照実装との照合で、出力に属性が現れる入力が必ず当たることを確かめた。他の版は保証しない)。
  属性の名前と値は見ないので、width=40px のような無害なものも失敗する。title の中の「空白 識別子 等号」、定義の直後 (空行なし) の文章の等号、定義に見えるだけの行、閉じ丸括弧より前に 識別子 等号 の語がある閉じない閉じ角括弧と開き丸括弧の 2 文字 (文章やコードで引用したもの、書きかけのリンク) も失敗する
  (等号は文字参照 &#61; で書くか、定義の後ろに空行を置く。2 文字は閉じ丸括弧まで書くか、言葉で書く)
  参照定義では、引用符の後ろの等号も、間に何があっても失敗する (destination・title・< > の中のどれでも。MultiMarkdown は引用符を src・title の中で閉じずに出すので、/ や余計な字のあとの名前も属性名として出力に現れる)。CR 1 つ (CRLF でない) は空白・TAB と同じ区切りとして読む (インラインのリンク先も同じ)
拡張子が HTML / CSS / XML 文書型 / markdown 以外のファイル (.txt .php 拡張子なし等) の先頭が markup のとき
  (先頭の BOM・空白を除き、<! または < + 英字なら HTML として上の検査を受け、<? なら検査できない文書型として失敗)
NUL バイトを含む HTML / CSS / markdown (UTF-16 等で保存されたファイルは grep では検査できない)
markdown (*.md *.markdown。examples/ skills/ とリポジトリ全体): コードの外の raw HTML (コメント・<? ・</ を含む) は
  autolink (<https://…> と <user@example.com>) を除いて失敗する (raw HTML found in markdown)。コードと認識できた部分
  (fenced code block と、同じ行で開いて閉じる inline code span) を除いた全体が、上の HTML の検査 (画像と destination
  の合成行 <img src> / <a href> を含む) と <? / <% の検査を受ける (生の HTML を通す renderer が <script> や
  <img src=https://…> を描画時に生きた markup にし、link の <a href="…"> の " が開いたままの属性値を閉じるため)
  ローカルでは、git の作業ツリーなら先頭が . の最上位エントリ (.github/ 等) にある追跡対象 (ステージ済みを含む) の
  markdown も対象 (未追跡のファイルは対象外。GitHub Actions の厳格モードは全て検査する)
XML として解釈される文書型 (examples/ と skills/ に加え、リポジトリ全体の *.svg *.svgz *.xhtml *.xht *.xml *.xsl *.xslt と、
  拡張子を問わず先頭が <? のファイル。名前空間の接頭辞・実体・処理命令・サーバ側スクリプトを grep では確実に
  検査できないため置けない。.html に埋め込んだ inline <svg> は許可し、通常どおり検査する)
remote CSS @import / url() / src() / image-set() / image() / cross-fade() (http(s): および //。大小文字無視。
  data: URI は対象外。src/ は url( と @import だけ行単位でも検査し、さらに src/ examples/ skills/ とリポジトリ全体の全 *.css (拡張子の大小文字は無視) を
  CSS エスケープの解釈・複数行の 1 行化・コメント許容のうえで検査する。url(改行"https://…")、
  @import/**/"https://…"、url(\68ttps://…)、@\69mport も検出する。関数の外の文字列も、引用符 + 任意の空白 +
  http(s): または // で始まるものを検出する (--u に "https://…" を入れて image-set(var(--u) 1x) で読む形)。
  引用符の直前 (空白を除く) の文字が = のものは対象外: 属性選択子 a[href^="https://…"] と、url("data:image/svg+xml,…xmlns='http://www.w3.org/2000/svg'…") の中の属性値。
  過検出: コメント・content・@namespace・local() の中の "https://…" も失敗する)
@import 直後の data: URL stylesheet、font-family に url( を含む宣言、url( を含む @font-face
CSS @import の対象が .css で終わること (文字列、url( / src( の中身。? / # 以降は許容)
CSS ファイルの生のテキストで左波括弧の直後が左波括弧・%・# のいずれかのもの (server-side template tag found in CSS。Jekyll は front matter で始まる任意のファイルに Liquid を走らせ、
  url( の中身や url( 自体をテンプレートで組み立てられる。空白なしで書いたネストした id セレクタの圧縮済み CSS も失敗する)
node_modules / package manager lock files
install hooks / third-party dependencies (package.json がある場合)
div/span + role=button (role="button link" のような空白区切りの token のいずれか。
  単一・二重引用符、引用符なし) によるネイティブ要素の再実装
コミット済み dist/nativum.css と src/ の整合性 (一時ディレクトリへ build して cmp。
  dist/ は上書きしない)
dist/SHA256SUMS の整合性
```

相対パスおよび同一文書の form action (`action="#"` / `action="/login"`) は許可する。

検査対象の HTML (`*.html` / `*.htm` / `*.shtml`)・CSS (`*.css`)・XML として解釈される文書型のファイルは、公式ディレクトリ（HTML と文書型は `examples/` / `skills/`、CSS は `src/` / `examples/` / `skills/`。配下にシンボリックリンクは無い）と、リポジトリ全体（`.git` を除く。ローカルでは `.direnv` / `.opencode` も除く。リンクは辿らない。厳格モードの全てのリンクとローカルの追跡対象のリンクは先に失敗にするので、ここへ届くリンクは、ローカルの公式ディレクトリの外の未追跡のものだけで、名前が一致するものはリンク先を読む。リンク切れとディレクトリへのリンクは対象外）の和集合である。`docs/` や、`examples/` のページが参照する別ディレクトリの HTML / CSS / SVG も含む。公式ディレクトリに HTML が 1 件も無ければ失敗する。

拡張子がこれら以外 (かつ markdown でない) のファイルも、先頭 2048 バイト (NUL と BOM のバイトを除き、先頭の空白 (空白・TAB・LF・CR・FF) は読み飛ばす。ブラウザの MIME sniffing は最大 1445 バイトの resource header の中で先頭の空白を読み飛ばすので、それを超える 2048 バイトにする) が `<!` または `<` + ASCII 英字なら HTML として、`<?` なら検査できない文書型として扱う。ブラウザや Content-Type を付けないサーバは、拡張子に関係なく先頭が markup のファイルを HTML として解釈するため。`<3` で始まるものや普通の文章、バイナリは無視する。対象は公式ディレクトリ (`src/` / `examples/` / `skills/`。リンクは無い) とリポジトリ全体 (リンクは辿らない) の和集合で、リポジトリ全体の走査はローカルでは先頭が `.` の最上位エントリ (`.omp/` や `.playwright-mcp/` 等のツール状態) を除く。markdown (`*.md` / `*.markdown`) は内容判定の対象外で、次の方法で別に検査する。

**markdown**: CommonMark の renderer は生の HTML をそのまま通し、link が出力する `<a href="...">` の `"` は、生の HTML が開いたまま残した属性値を閉じうる。そこで markdown には **raw HTML (コメントを含む) をコードの外に置かせない**。対象は公式ディレクトリ (`examples/` / `skills/`。リンクは無い) とリポジトリ全体 (リンクは辿らない。除外は内容判定と同じで、ローカルでは先頭が `.` の最上位エントリ、厳格モードでは `.git` だけ。ただしローカルでも git の作業ツリーなら、先頭が `.` の最上位エントリにある追跡対象 (ステージ済みを含む) の markdown は `git ls-files` で探して加える。`.github/release-notes/` 等で、未追跡のファイルは対象外) の和集合である。モデルは CommonMark + GFM (表と bare autolink) で、kramdown や MDX 等の方言は扱わない。文書は禁止 markup をコードとして引用するので、**コードと認識できた部分を空白に置き換えたコピー**を検査する。認識は一方向で、生きた markup でありうるテキストは除去しない。コードと認識できない引用は失敗するので、文書の側を書き換える。

- raw HTML の検査: 空白にした後の各行 (fence として空白にした行を除く) で、`<` の直後が ASCII 英字・`/`・`!`・`?` のものは、autolink (`<https://...>` や `<user@example.com>`) でなければ `raw HTML found in markdown` で失敗する。`x<y`、`Vec<T>`、`<path>` もコードの外にあれば失敗する (コードに入れる)
- テンプレート構文: コードの除去とは別に、markdown の生のテキストで `{` の直後が `{` `%` `#` のいずれかの箇所は、コードの中でも `server-side template tag found in markdown` で失敗する (ファイルごとに最初の 1 件のパスと行番号を示す)。静的サイト生成ツール (Jekyll / Eleventy / Hugo / Zola / MkDocs 等) は markdown の変換前にソース全体をテンプレートとして展開するため。`#` は Jinja / Twig / Nunjucks / Go 等のコメント構文で、出力から消えるので、タグ名や属性名を途中で分けられる。表示したいときは、コードの外で `&#123;&#123;` のように文字参照で書く
- 属性リスト構文: 同じく、markdown の生のテキストの行が、(i) 左波括弧の直後のコロン (kramdown の IAL・ALD・拡張は全てこれで始まる)、(iii) 1 行の中の左波括弧と右波括弧の間 (間にある左波括弧は無視する) の等号 (Python-Markdown・markdown-it-attrs・Pandoc の属性)、(M) 左波括弧の後ろに波括弧・引用符・バッククォート・丸括弧・角括弧・セミコロン・小なり以外のバイトだけが続いて等号が来る形 (改行はまたぐが空行はまたがない。閉じの右波括弧は要らない。左波括弧の直後の等号である Pandoc の raw 属性と、Pandoc が複数行にわたって読む属性を含む)、(R) 波括弧を使わない属性 (MultiMarkdown 6 と Pandoc の mmd_link_attributes): (Ra) 参照定義の行 (行頭の空白・引用記号・箇条書きや番号の印の後ろでもよい。ラベルが ^ で始まる脚注は除く) のラベルより後ろの全体 (destination も含む) と、その次の行から次の空行か次の参照定義の行までの継続行 (箇条書き・引用・定義リスト・脚注の中の定義は空行のあとの字下げした行も、destination が空の定義は空行を越えた次の非空行も) の、識別子の直後の等号、(Rb) インラインのリンク先 (閉じ角括弧の直後の開き丸括弧から、閉じ丸括弧か空行まで) の全ての語の先頭の、識別子の直後の等号 (次の行でもよい。属性でない語があってもそこで終わらず、閉じるまで読む。title や < > の中、destination の中の引用符の後ろも調べる) のどれかを含むとき、コードの中でも `attribute list syntax found in markdown` で失敗する (ファイルごとに最小の行番号を示す)。これらの renderer は波括弧の中、または参照定義とインラインのリンク先の後ろの key=value を要素の属性にし (引用符なしの on 属性・remote の src や srcset・style も)、Pandoc の raw 属性はコードの内容をそのまま HTML にする。コードの扱いも renderer ごとに違うので、コードの除去はしない。波括弧の中に等号を含む CSS・JSON・シェルの 1 行や、波括弧の行の次の行に等号のあるコードも失敗する (書き換えるか、波括弧を文字参照 `&#123;` で書く)。(R) は renderer の字句解析を真似ず、曖昧な所は両方の読み方を調べる過大側の規則で (MultiMarkdown 6.8.0 と Pandoc 3.11 の HTML 出力に対する差分 fuzz と、別言語の参照実装との照合で確認。他の版は保証しない)、属性の名前と値を見ないので width=40px のような無害なものと、title の中の「空白 識別子 等号」、定義の直後 (空行なし) の文章の等号、定義に見えるだけの行、閉じ丸括弧より前に 識別子 等号 の語がある閉じない閉じ角括弧と開き丸括弧の 2 文字も失敗する (等号は `&#61;` で書くか、定義の後ろに空行を置く。2 文字は閉じ丸括弧まで書くか、言葉で書く)
- コードとして認識する: fenced code block (行頭 0〜3 個の空白で、バッククォートまたは `~` を 3 個以上並べて開く。閉じは、同じ文字を開き以上並べた行で、字下げは 0〜3 個、開きの字下げが 2〜3 個ならそれ以上) と、同じ行で開いて閉じる inline code span (n 個の連続するバッククォートで開き、同じ行の次の、ちょうど n 個の連続で閉じる)
- 段落の残りで認識をやめる: 同じ行に閉じのない、または直前にバックスラッシュのあるバッククォート、link の destination / label (`](` から `)`、`][` から `]`) の中のバッククォート、bare URL (`://` や `www.` を含む語) の直後のバッククォート、表 (`-` `:` `|` と空白だけの行がある段落) でエスケープされていない `|` を越える span
- ファイルの残りで認識をやめる: block quote や list marker の後ろの fence、TAB や 4 個以上の空白で始まる fence、info string にバッククォートのある fence、front matter の中の fence、別の字下げにある閉じに見える行、字下げ 2〜3 個の fence の内側で字下げが浅い行、UTF-8 BOM、行の途中の CR (raw HTML の検査と画像は止まらない)
- 画像と destination: markdown の画像 (`![` を含む段落の `](` の宛先と、画像のあるファイルの `[ref]: 宛先`) を `<img src>` として検査する。宛先がバックスラッシュを含む `](` と `[ref]:` は、バックスラッシュを除いた `<a href>` としても検査する (CommonMark は宛先のバックスラッシュを外すので、`javascript\:` は `javascript:` の href になる。remote の `<a href>` は許可のまま)。山括弧で囲んだ宛先は、`<` から最初の `>` まで (無ければ行末まで) の全体を検査する (先頭の空白・制御文字は URL の先頭の検査が読み飛ばす。renderer によって `<` の直後の空白が残るため)
- 過検出になりうるもの: スペースなしの `x<y`、バックスラッシュで書いたタグ (`\<tag>`)、コードの外のジェネリクス (`Vec<T>`) や `<placeholder>`、山括弧で囲んだ link の宛先 (`[x](<my file.md>)`。山括弧なしで書き、空白は `%20` にする)、画像と同じ段落の remote link、`[![a](b.png)](https://...)`、画像のあるファイルの remote の参照定義、次の行へ続く inline code span

**厳格モード**: 環境変数 `GITHUB_ACTIONS` が `true` のとき (GitHub Actions は常に設定する。`CI` は見ない: エージェントのシェル等も `CI=true` を export するため、`CI=true` だけでは厳格モードにならない)、`verify.sh` は全ての探索で `.git` だけを除外し、`.direnv` / `.opencode` や先頭が `.` のディレクトリも検査する (`.git/` 以下のパスは git が保存できず、リポジトリ経由では内容が届かないため常に除外する)。GitHub Actions の checkout は追跡対象のファイルだけなので、これらのディレクトリにもリポジトリの内容しかない。ローカルでは `.direnv` / `.opencode` にツールの実行時ファイル (`package-lock.json`、`node_modules/`、nix-direnv のリンク) が入るため除外する。厳格モードの検査をローカルで再現するには、新しい clone で `GITHUB_ACTIONS=true ./tools/verify.sh` を実行する (作業ツリーに ignore 済みのツールファイルがあると失敗しうる)。

ローカルの markdown と git: ローカルでは、`verify.sh` は git の状態を最初に 1 回だけ決める。git の作業ツリー (`git rev-parse --is-inside-work-tree` が `true`) なら、先頭が `.` の最上位エントリにある追跡対象 (`git ls-files`。ステージ済みを含み、未追跡のファイルは含まない) の markdown も検査する (`.github/release-notes/` 等)。`.omp/` のような未追跡のツール状態は検査しない。リポジトリの外 (git が作業ツリーではないと答える場合、または git が失敗するか `git` コマンドが無くても、作業ディレクトリから `/` までのどこにも `.git` が無く `GIT_DIR` も無い場合) は、その旨を 1 行表示して、先頭が `.` の最上位ディレクトリにある追跡対象の markdown と索引のファイル名の検査だけを省く。作業ツリーでも索引にこのツリーのファイルが無い場合 (他のリポジトリの中に置いた未追跡のツリー、最初の `git add` の前の `git init` 直後等) は、先頭が `.` の最上位ディレクトリのファイルが全て未追跡になって同じ分が省かれるので、同じ形の 1 行を表示する (状態は作業ツリーのまま)。リポジトリの中なのに git が答えられない場合 (`.git` が祖先にある、または `GIT_DIR` が設定されているのに `git rev-parse` が失敗する。「dubious ownership」、壊れた git の設定・`.git`・`HEAD` 等) は、「作業ツリーではない」と区別できず検査を黙って省くことになるため、内部エラーとして失敗し、git 自身のエラーメッセージを表示する。「dubious ownership」なら、表示されたとおり `git config --global --add safe.directory <path>` で直す。リポジトリの中なのに `git` コマンドが無い場合 (`.git` が祖先にある、または `GIT_DIR` が設定されている) も同じ理由で内部エラーで失敗し、メッセージは対処を 2 つ示す: git をインストールするか、変更を commit した clean な clone を厳格モード (`GITHUB_ACTIONS=true ./tools/verify.sh`) で検査する。作業ツリーで `git ls-files` が失敗したときも内部エラーである。厳格モードは git を呼ばず (git が無くてもよい)、全てを検査する。

**ファイル名**: 検査対象のファイルの一覧は 1 行 1 パスのファイルとして作られ、未クォートで反復される (単語分割と glob 展開が起きる)。そのため、次の名前は正しく扱えず、`unverifiable file name found: <path>` (制御文字は `?` で表すので 1 行になる) で失敗する。空白・TAB・CR 等の ASCII 制御文字 (改行を含む)、glob 文字 `*` `?` `[`、`"`、`\`、`:` を含む名前と、先頭が `-` のパスである。空白や glob 文字は別のパスや別のファイルに展開され (`x[1].html` は `x1.html` だけを読み、`a b.html` は `a` と `b.html` に割れる)、改行は一覧の行を割って黙って落ち、`"` と `\` は `git ls-files` が C 形式 (`"…"` で囲み `\t` 等にする) で出力して行頭の `"` が先頭が `.` のパスの絞り込みから落ちる原因になり、`:` は markdown のテンプレート構文の検査が `grep -n` の `パス:行番号:本文` からパスと行番号を取り違える原因になり、先頭の `-` は `grep` や `cmp` にオプションとして読まれる。非 ASCII の名前 (`日本語.md`) と、`'` `$` `{` `}` `;` `&` `(` `)` `+` `,` `=` `@` `~` `#` `%` は使える。検査は何かを読む前に最初に、木全体の全てのエントリに対して行う。種類は問わず (ファイル・ディレクトリ・シンボリックリンク。リンク切れやディレクトリへのリンクも)、公式ディレクトリ (`src/` `examples/` `skills/`) と、リポジトリ全体 (ローカルでは先頭が `.` の最上位エントリを除き、厳格モードは `.git` だけを除く) を、どちらもリンクを辿らずに `find` で全て列挙して名前を検査する (改行を含む名前は、同じ探索に `-path` を足して `find` 自身に見つけさせる)。一覧に入らないエントリ (リンク切れ・ディレクトリ等) の名前も、一覧に入るファイルと同じ規則で、ローカルでも CI でも同じに扱われる (下記の対象外を除く)。ローカルで git の作業ツリーなら、索引の全てのパス (先頭が `.` の最上位ディレクトリにある markdown 以外のファイル、例えば `.github/my file.yml` も) も検査する。ローカルでは先頭が `.` の最上位ディレクトリの未追跡のエントリは対象外で、厳格モードだけが検査する。`tools/check-skill-examples.sh` は単独でも実行できるため、同じ名前の集合と同じ形のメッセージ (`EXAMPLES FAIL: unverifiable file name found: <path>`) で、自分が読む `src/` と `skills/nativum-ui/examples/` と `references/` の下の全てのエントリを検査する。そのスクリプトは一覧をクォートして 1 行ずつ読むので、実際に扱えないのは改行を含む名前とメッセージに出すパスの制御文字だけである。他の文字まで弾くのは、検査できる名前の定義を 2 つのスクリプトで 1 つにするためである。

**git が配る内容と検査した内容を一致させる**: ゲートが読むバイトは、git が利用者へ配るバイトと同じでなければならない。次の 3 つはそれを崩すので、木に置かせない。報告の順は、シンボリックリンク、submodule、属性ファイルである (3 つとも該当する全てを報告してから止まる)。**(1) シンボリックリンク**: 検査する木にシンボリックリンクを置かせない。公式ディレクトリ (`src/` `examples/` `skills/`。ルート自身がリンクの場合も同じ) の下は、リンク先が何であっても (通常ファイルでも、リポジトリの中のファイルでも) `unverifiable symlink found: <path>` で失敗する。厳格モードは木全体 (`.git` だけを除く) を同じ規則で検査する。ローカルモードで git の作業ツリーなら、索引のパス (追跡対象とステージ済み) のうち、ディスク上でリンクになっているもの (途中のディレクトリがリンクに置き換わっているものも) が同じメッセージで失敗する。ディスクから消した追跡対象のパスは対象外で、追跡対象の通常ファイルがリンクに置き換わっていれば失敗する。検査はリンクを辿らずに列挙して行い、ファイル名の検査の直後、何かを読む前に走る。理由: git が保存するのはリンク先のパスの文字列だけで、リンク先の中身ではない。リンク先はゲートを走らせる環境が決めるので (`/etc/hosts` のように環境ごとに違うファイル、リポジトリの外のファイル、`.git/` の中、リンク切れ、ディレクトリ)、検査した内容がリポジトリの内容と同じだとは言えない。ディレクトリへのリンクだけが探索の循環を作れ、`find -L` は循環を BSD (macOS) では黙って許し、GNU (CI) では失敗するため同じツリーの結果が環境によって変わる、という問題も、リンクを置かせないことで起きない (`find` のメッセージは解釈しない)。報告するパスはリンク自身のパスで、どの探索で見つかったリンクも全て、`LC_ALL=C` の整列順に 1 行ずつ (重複なしで) 報告する。名前の検査が先なので、検査できない名前のリンクは名前の違反として報告される。ローカルモードで git の作業ツリーの外にある木や索引が空の木は、公式ディレクトリの下だけを検査する (情報行は従来どおり)。`tools/check-skill-examples.sh` は単独でも、自分が読む `src/` と `skills/nativum-ui/examples/` と `references/` の下に同じ規則を適用し、`EXAMPLES FAIL: unverifiable symlink found: <path>` で報告する (名前が `.md` / `.html` / `.css` に合っても通常ファイルでないもの、例えばディレクトリや FIFO は読まずに飛ばす)。**(2) submodule**: `.gitmodules` という名前のエントリ (大文字小文字は区別しない。種類も、木のどこにあるかも問わない) は `unverifiable submodule found: <path>` で失敗する。ローカルモードで git の作業ツリーなら、索引のパスのうちディスク上でディレクトリ (リンクではない) のものも gitlink (別のリポジトリのコミット ID) として同じメッセージで失敗する。理由: `actions/checkout` は submodule を取得しないので CI は空のディレクトリを検査するだけで、再帰的に clone した利用者は誰も検査していない内容を受け取る (再帰なしで clone した木では submodule のディレクトリは空で、元の木では中のページが普通のファイルとして走査される)。`.gitmodules` の無い gitlink は、厳格モードでは空のディレクトリで何も届けないので対象外である。**(3) `.gitattributes`**: `.gitattributes` という名前のエントリ (大文字小文字は区別しない: 大文字小文字を区別しないファイルシステムは `.GITATTRIBUTES` も開く。種類も、木のどこにあるかも問わない) は `unverifiable git attributes file found: <path>` で失敗する。属性の構文・パターン・クォート・マクロは解釈せず、中身が空でも `* text=auto` だけでも失敗する。探索は、厳格モードは `.git` だけを除き、ローカルモードは名前の検査と同じ探索 (先頭が `.` の最上位エントリは対象外。ただし最上位の `.gitattributes` 自身は見る) に、git の作業ツリーでは索引のパスを加える (追跡対象の `.github/.gitattributes` はローカルでも失敗し、ディスクから消した追跡対象も、コミットには入るので失敗する)。理由: 属性は作業ツリーのバイトを blob と違うものにする (`working-tree-encoding=UTF-7` では blob の `<script>` が checkout では `+ADw-script+AD4-` になり、CI の checkout を読むゲートはタグを見ないが、raw 表示や archive は blob を配る)。`export-subst` は `git archive` の出力で `$Format:%b$` をコミットメッセージの本文に置き換える (GitHub の source archive や Nix の `github:` 入力がそうで、コミットメッセージが、ゲートが見ていない markup を注入できる)。`filter=lfs` のような filter は CI にポインタのテキストを、filter を入れた利用者に別の内容を与え、`ident` と `eol` / `text` の変換も差を作る。`tools/check-skill-examples.sh` は (2) と (3) の検査を持たない。

HTML の URL 検査は、ブラウザが URL を解釈するときの正規化に合わせる。ファイル全体 (本文も属性値も。ブラウザが URL にするのは属性値) の文字参照 (`href="&#104;ttps://..."` 等) は検査前にデコードし (ASCII の範囲のみ。`&amp;` `&lt;` `&gt;` `&quot;` `&apos;` と、数値でのそれらはデコードしないので、コード例の `&lt;script src="https://..."&gt;` は文字列のまま無害)、URL の先頭形・scheme では URL 中の改行・タブ (ブラウザが削除する) を無視する。生の空白 (`href="h ttps://..."`) は無視しない。引用符なし値は生の改行・タブで終わるが検査は許容するため、`<img src=ht<改行>tps://x>` のような書き方は過検出になりうる。デコードされずに残る引用符の文字参照は、引用符を許す箇所 (`url(` / `src(` の中、`image-set(` 等の文字列、meta refresh の `url=` の後、inline `style` の文字列) で引用符として受け取る (`&quot;` `&quot` `&apos;` `&#34;` `&#39;` `&#x22;` `&#x27;`、先頭の 0 は任意個、`;` は省略可、`&QUOT;` も。`url(&quot;https://...&quot;)` は remote を読み込む)。属性値を囲む引用符では受け取らない (`src=&quot;https://...&quot;` は引用符 1 文字で始まる相対 URL)。過検出になりうるもの: `;` なしの `&quot` の直後に英数字が続く形 (ブラウザは属性値の中ではデコードしない)、大小文字の違う `&Quot;`。URL の先頭の前の空白は、制御文字も同じに読み飛ばす (URL パーサは入力の先頭と末尾の 0x00〜0x20 を取り除く)。文字参照と CSS エスケープで書いた制御文字は TAB と同じマーカーになり、生の 0x01〜0x08 と 0x0E〜0x1F は URL の先頭の前でだけ許容する。scheme の途中の生の制御文字 (`ht` + 0x01 + `tps://`) はブラウザも取り除かないので、相対 URL のまま通る。過検出になりうるもの: 引用符なしの `url(` + 制御文字 + `https://...` (CSS では bad-url で何も読み込まない)。

CSS のエスケープ (`url(\68ttps://...)`、`@\69mport`、`\75rl(`) は、CSS ファイルと、HTML のうち CSS として解釈される文脈 (inline `style` と属性の `url()` / `src()` / `image-set()` / `image()` / `cross-fade()`) の検査で、文字参照のあとに解釈する。HTML のそれ以外の検査では解釈しない (`src="\\host\x"` は元のまま)。`" ' < > &` を表すエスケープは展開しない。過検出になりうるもの: `title="C:\75rl(https://x)"` のような文字列、CSS のコメントや文字列の中の `url(https://...)` / `src("https://...")` / `image-set("https://...")` / `image("https://...")`、`data:` の font を持つ `@font-face`。

CSS の文字列 (`--u` に `"https://..."` を入れ、`image-set(var(--u) 1x)` で読む形) は、上の関数の外でも、CSS ファイルの全体と HTML の inline `style` の値の中で検査する。引用符 (HTML では属性が使っていない種類か、上の文字参照) + 任意の空白 + `http:` / `https:` / `//` で始まる文字列は、CSS では `remote URL string found in CSS`、inline `style` では `remote URL string found in inline style of official examples` で失敗する (CSS エスケープも解釈する)。引用符の直前 (空白を除く) の文字が `=` のものは対象外で、属性選択子 (`a[href^="https://"]`) と、`url("data:image/svg+xml,...xmlns='http://www.w3.org/2000/svg'...")` の中の属性値が通る。CSS では他の CSS の検査とテンプレート構文の検査より後に報告するので、それらのメッセージは変わらない。過検出になりうるもの: コメント・`content`・`@namespace`・`local()` の中の `"https://..."`、`style="content:'https://example.com'"`。style 以外の HTML 属性の文字列 (`title="'https://example.com'"`) は対象外である。

過検出になりうるもの: `<b>` 等で始まる `.txt` は HTML として扱われ (`<script` を含めば失敗する)、別のコメントの中に引用した `<!--#include` や、空の `href=""` を持つ stylesheet の `<link>`、値の末尾が `/` の引用符なし `href=x.css/` も失敗する。

**違反の報告**: `verify.sh` と `check-skill-examples.sh` は最初の違反で止まらず、1 回の実行で全ての違反を報告する (違反 1 件につき標準エラーへ 1 行の `VERIFY FAIL: <message>` / `EXAMPLES FAIL: <message>`。違反が 1 件でもあれば終了状態 1 で終わり、`VERIFY OK` / `EXAMPLES OK` は出ない)。単位は (検査, ファイル) で、違反したファイルは検査ごとに 1 回、検査の順に、検査の中ではファイル一覧 (`LC_ALL=C` の整列順) の順に報告する。メッセージに場所を持たない検査には、末尾に `: <path>` を足す (HTML の検査は markdown と先頭が markup のファイルも含めて、そのファイル自身のパス。CSS の検査も同じ。JS/TS・`node_modules`・lockfile・build config・文書型・ファイル名・リンク・submodule・属性ファイルは 1 パスごとに 1 行)。markdown の行の規則 (`raw HTML found in markdown` / `server-side template tag found in markdown` / `attribute list syntax found in markdown`) は `<path>:<line>` の形で、ファイルごとに最初の 1 件である。ファイルを持たない検査 (dist の不一致・`SHA256SUMS`・`:where()` のリスト・`package.json`・公式ディレクトリに HTML が無いこと) のメッセージは変わらない。1 つの検査の報告は 20 行までで、超えた分は `<message>: (N more not shown)` の 1 行にまとめる。同じメッセージ行を 2 度出すことはない。次の段階は、その段階の違反を全て報告してから止まる (続けると、読むものが検査の前提と、または git の配る内容と違ってしまうため): ファイル名 (木の探索・ローカルでは索引・一覧に載った後の探索で見つかった名前)、次にシンボリックリンク・submodule・`.gitattributes` (この順)。NUL バイトを含むファイルは報告して、内容の検査から外す (他のファイルの検査は続ける)。内部エラーは従来どおり直ちに止まり、それまでに出した違反の行はそのまま残る。

検査に使う `grep` / `find` / `sort` / `awk` / `tr` / `dd` / `cmp` / `git` と、一時ビルドの `tools/build.sh` 自体がエラーで終了した場合は、「違反なし」とはみなさず、違反とは別の内部エラー (`VERIFY FAIL: 内部エラー: ...`) として失敗する (`build.sh` の失敗は、どの段階が何の終了状態で失敗したかを示す)。それ以外のコマンド (`cp` / `cat` / `mktemp` / リダイレクト等) が `set -e` でスクリプトを止めた場合も、メッセージなしで終わらず、終了状態を示す同じ形の内部エラーで失敗する。`HUP` / `INT` / `TERM` を受けたときは以降の検査を続けず、中断されたことを示す内部エラーで直ちに失敗し (終了状態 129 / 130 / 143)、中断のあとに `VERIFY OK` が出ることはない。一時ディレクトリはどの終わり方でも消える。`verify.sh` と `check-skill-examples.sh` は、呼び出し元のロケールに依らないよう冒頭で `LC_ALL=C` に固定して、全ての検査をバイト単位で行う (macOS の BSD `grep` は UTF-8 ロケールで不正な UTF-8 のバイト列を含む行を黙って読み飛ばして違反を見逃し、`tr` は `Illegal byte sequence` で失敗するため)。文字参照と CSS エスケープのデコード、先頭の内容判定、markdown のコード除去は、実行時に固定の入力で自己テストし、使用中の `awk` で期待どおりに動かなければ同様に失敗する。

**制約の正直な範囲**: このスクリプトはNativum Coreと公式exampleの静的解析であり、「実行時に全く通信しない」ことの証明ではない。検査は、公式ディレクトリとリポジトリ全体 (`.git` を除く。ローカルでは `.direnv` / `.opencode` も除く) の CSS (`*.css`)・HTML (`*.html` / `*.htm` / `*.shtml`)・XML として解釈される文書型・markdown (コードと認識できた部分を除く。テンプレート構文と属性リスト構文はコードも含めて検査する) と、先頭が markup のファイル (拡張子は問わない。ローカルでは先頭が `.` の最上位ディレクトリは対象外) に対するもの (公式ディレクトリ配下にシンボリックリンクは無い。リポジトリ全体の走査はリンクを辿らない) で、次は対象外である: `.git/` 配下、ローカルモードでの `.direnv` / `.opencode` と、先頭が `.` の最上位ディレクトリ (GitHub Actions の厳格モードは検査する。markdown だけは、ローカルでも git の作業ツリーなら追跡対象のファイルを検査し、未追跡のファイルは厳格モードだけが検査する。リポジトリの外、索引にこのツリーのファイルが無い場合は追跡対象の markdown も省かれ、その旨が 1 行表示される。ファイル名の検査も同じ範囲で、未追跡のエントリの名前は厳格モードだけが検査する)、CommonMark + GFM 以外の markdown の方言のうち、次に挙げたもの以外 (検査するのは、テンプレートエンジンのコメント構文 (CSS ファイルも含む)、kramdown・Python-Markdown・markdown-it-attrs・Pandoc の属性リストと Pandoc の raw 属性として読まれうる書き方、MultiMarkdown 6 と Pandoc の波括弧を使わない属性 (参照定義とインラインのリンク先の後ろの key=value)、拡張子が `.mdx` `.vue` `.svelte` `.astro` の component 形式 (名前だけで失敗する) まで。上に挙げた renderer 以外の拡張の独自記法と、挙げた renderer の上記以外の記法、MDX の中身は検査しない)、先頭が markup でない HTML / CSS を置いたファイル (散文のあとに `<script>` が続く `.txt`、`<` で始まらない UTF-16 の文書、先頭の空白が 2048 バイトを超えるファイル等。先頭の 2048 バイトだけで判定するため)、`/vendor/x.css` のようなサーバ絶対パスで参照されるリポジトリ外のファイル、`url()` / `src()` / `image-set()` / `image()` / `cross-fade()` / `@import` 以外で文字列の URL を取る CSS 関数 (CSS ファイルと inline `style` の値の中では、`http(s):` / `//` で始まる文字列そのものを関数の外でも検査するので、`var()` 経由で渡す形は止まる。検査しないのは、`=` の直後の文字列と、`style` 以外の HTML 属性の中の文字列のうち上の関数が読まないもの)、`tools/verify.sh` 自体の実行環境（POSIX shell等）の健全性。ファイル名の検査は、木全体のエントリ (リンク切れのリンク・ディレクトリへのリンク・ディレクトリを含む) と (ローカルの作業ツリーでは) 索引のパスが対象で、`tools/check-skill-examples.sh` の同じ検査は自分が読む 3 つのディレクトリ (`src/` と skill の `examples/` `references/`) の下だけが対象である。シンボリックリンクの検査は、公式ディレクトリの下 (単独実行の `tools/check-skill-examples.sh` は同じ 3 つのディレクトリ) を常に、厳格モードは木全体 (`.git` を除く) を、ローカルの git 作業ツリーでは索引のパス (追跡対象とステージ済み) を対象にする。検査しないのは、ローカルモードの公式ディレクトリの外の未追跡のリンク (nix の `result` や `.direnv/` の下のツール状態のリンク等。厳格モードだけが検査する。名前が検査対象に合うリンクはリンク先を読むので、その内容はリポジトリの内容とは限らない) と、ローカルモードで git の作業ツリーの外にある木や索引が空の木の、公式ディレクトリの外のリンクである。`.gitmodules` と `.gitattributes` の名前の検査も同じ範囲で、ローカルモードの未追跡の、先頭が `.` の最上位ディレクトリの下のエントリは厳格モードだけが検査する。そのほか検査しないのは、`.gitmodules` の無い gitlink (厳格モードでは空のディレクトリで、何も届けない)、リポジトリの外の属性と設定 (`.git/info/attributes`、グローバル・システムの git 設定。リポジトリの内容ではない)、ハードリンクなど、シンボリックリンク以外のファイルシステム上のリダイレクト (bind mount 等)、検査と読み取りの間にツリーが書き換えられる場合 (time-of-check と time-of-use の差) である。`VERIFY OK` は上記の静的検査を通過したことであり、Security Contract 全体の実行時証明ではない。

CIでは以下を実行する:

```sh
./tools/build.sh
git diff --exit-code -- dist/
./tools/verify.sh
./tools/check-skill-examples.sh
```

## 脆弱性報告

**Security vulnerabilities must not be reported through public issues.**

脆弱性はGitHubの **Private Vulnerability Reporting** (Security Advisories) を通じて報告してください。

1. リポジトリの **Security** タブ → **Report a vulnerability**
2. 影響を受けるバージョンを明記
3. 問題の再現方法を記載
4. 推奨される対処 (あれば)

報告から対応までの時間の保証は1.0未満のプレリリース段階では定めないが、対応後はSecurity Advisoryとして公開する。
