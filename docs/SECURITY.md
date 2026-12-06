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

## 自動検査

```sh
./tools/verify.sh
```

は、executable supply-chain attack surfaceの検出を目的とし、以下を機械検査する。

```text
JS/TS runtime files (*.js *.jsx *.ts *.tsx *.mjs *.cjs *.mts *.cts, -iname, -type f と、この名前の
  シンボリックリンク (辿らない);  .git / .direnv / .opencode を prune)
<script> / <style> in official HTML (examples/ と skills/ の全 *.html / *.htm。docs/ は対象外。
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
  http-equiv="refresh" を持つ meta (http-equiv と content の順序は問わない。引用符あり・なし) の
  refresh 形式 (0;url=//host/ や 0;url=https:host、0;//host/) の remote / protocol-relative な遷移先
url() / image-set() による http: / https: / // / \\ 参照 (inline style は引用符あり・なし。style 以外の任意の属性
  (SVG の fill / filter / mask / clip-path / cursor、SMIL の to 等) も対象。title="url(https://…)" のような
  属性も検出する。url(#id) や相対パスは対象外。url() なしで文字列を URL として読む
  image-set("https://…" 1x) も、属性自身とは別の種類の引用符で始まる文字列を検査する。
  CSS として解釈される文脈なので、CSS エスケープ (url(\68ttps://…) 等) を解釈した状態でも検査する)
srcdoc 属性 (任意の要素) と、iframe / frame / object / embed の src / data が data: で始まる文書
  (ネストした文書は中身を確実に検査できないため official example では許可しない。
  img や link の data: URI は許可する)
<link> の data: stylesheet (rel が stylesheet を空白区切りの token として含み、href が data: で始まる。
  属性の順序は問わない。<link rel=icon href="data:,"> 等は許可)
XML として解釈される文書型 (examples/ と skills/ 配下の *.svg *.svgz *.xhtml *.xht *.xml *.xsl *.xslt。
  名前空間の接頭辞・実体・処理命令を grep では確実に検査できないため置けない。
  .html に埋め込んだ inline <svg> は許可し、通常どおり検査する)
remote CSS @import / url() / image-set() (http(s): および //。大小文字無視。data: URI は対象外。
  src/ は行単位でも検査し、さらに src/ examples/ skills/ 配下の全 *.css (拡張子の大小文字は無視) を
  CSS エスケープの解釈・複数行の 1 行化・コメント許容のうえで検査する。url(改行"https://…")、
  @import/**/"https://…"、url(\68ttps://…)、@\69mport も検出する)
@import 直後の data: URL stylesheet、font-family に url( を含む宣言、url( を含む @font-face
node_modules / package manager lock files
install hooks / third-party dependencies (package.json がある場合)
div/span + role=button (role="button link" のような空白区切りの token のいずれか。
  単一・二重引用符、引用符なし) によるネイティブ要素の再実装
コミット済み dist/nativum.css と src/ の整合性 (一時ディレクトリへ build して cmp。
  dist/ は上書きしない)
dist/SHA256SUMS の整合性
```

相対パスおよび同一文書の form action (`action="#"` / `action="/login"`) は許可する。

HTML の URL 検査は、ブラウザが URL を解釈するときの正規化に合わせる。ファイル全体 (本文も属性値も。ブラウザが URL にするのは属性値) の文字参照 (`href="&#104;ttps://..."` 等) は検査前にデコードし (ASCII の範囲のみ。`&amp;` `&lt;` `&gt;` `&quot;` `&apos;` と、数値でのそれらはデコードしないので、コード例の `&lt;script src="https://..."&gt;` は文字列のまま無害)、URL の先頭形・scheme では URL 中の改行・タブ (ブラウザが削除する) を無視する。生の空白 (`href="h ttps://..."`) は無視しない。引用符なし値は生の改行・タブで終わるが検査は許容するため、`<img src=ht<改行>tps://x>` のような書き方は過検出になりうる。

CSS のエスケープ (`url(\68ttps://...)`、`@\69mport`、`\75rl(`) は、CSS ファイルと、HTML のうち CSS として解釈される文脈 (inline `style` と属性の `url()` / `image-set()`) の検査で、文字参照のあとに解釈する。HTML のそれ以外の検査では解釈しない (`src="\\host\x"` は元のまま)。`" ' < > &` を表すエスケープは展開しない。過検出になりうるもの: `title="C:\75rl(https://x)"` のような文字列、CSS のコメントや文字列の中の `url(https://...)` / `image-set("https://...")`、`data:` の font を持つ `@font-face`。

検査に使う `grep` / `find` / `awk` / `tr` 自体がエラーで終了した場合は、「違反なし」とはみなさず、違反とは別の内部エラー (`VERIFY FAIL: 内部エラー: ...`) として失敗する。文字参照と CSS エスケープのデコードは実行時に固定の入力で自己テストし、使用中の `awk` で期待どおりに動かなければ同様に失敗する。

**制約の正直な範囲**: このスクリプトはNativum Coreと公式exampleの静的解析であり、「実行時に全く通信しない」ことの証明ではない。検査は `src/` / `examples/` / `skills/` の CSS (`*.css`) と、`examples/` / `skills/` の HTML (`*.html` / `*.htm`) に対するもので (これらの配下のシンボリックリンクは辿る)、これらの外 (`docs/` 等) に置いた HTML / CSS / SVG、`docs/` の markdown、`url()` / `image-set()` / `@import` 以外で文字列の URL を取る CSS 関数 (`image()` / `cross-fade()`)、`tools/verify.sh` 自体の実行環境（POSIX shell等）の健全性は対象外である。`VERIFY OK` は上記の静的検査を通過したことであり、Security Contract 全体の実行時証明ではない。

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

報告から対応までの時間の保証はv0.1のプレリリース段階では定めないが、対応後はSecurity Advisoryとして公開する。
