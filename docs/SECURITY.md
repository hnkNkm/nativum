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
JS/TS runtime files (*.js *.jsx *.ts *.tsx *.mjs *.cjs *.mts *.cts, -iname, -type f;
  .git / .direnv / .opencode を prune)
<script> / <style> in official HTML (examples/ と skills/ の全HTML。docs/ は対象外。
  タグ・属性名の大小文字は無視し、複数行に分けたタグも検査する)
onclick / onload / onerror 等のインラインイベントハンドラ (任意の on[a-z]+ 名。
  引用符ありの値 (on[a-z]+=" / on[a-z]+=' ) はどこでも、引用符なしの値 (onclick=alert(1) や
  onsecuritypolicyviolation=x 等) は開始タグの属性位置にあるものを検出する。属性値や本文中の文字列は対象外)
javascript: URL
remote form action / button formaction (https?:// および protocol-relative //host)
remote resource attributes (任意の開始タグの src/srcset/imagesrcset/data/poster/action/formaction/
  background/ping/href/xlink:href の http(s):// と //host。値の引用符あり・なしの両方を検査し、
  引用符内の先頭の空白は無視する。srcset / imagesrcset は各候補の先頭、ping は空白区切りの各 token の
  先頭が対象で、値の途中の URL 文字列 (クエリ文字列・data: URI) は対象外。属性は開始タグ内で
  1 つずつ辿って判定するため、引用符あり値の中の >、/ による属性区切り、
  区切りなしで続く属性 (alt="x"src=...) も見逃さない)。
  <a> / <area> の href / xlink:href (遷移リンク) はランタイム資源とみなさない
meta の content の remote URL (http(s)://。引用符あり・なし。どの meta でも対象) と、
  http-equiv="refresh" を持つ meta (http-equiv と content の順序は問わない。引用符あり・なし) の
  refresh 形式 (0;url=//host/ や 0;//host/) の protocol-relative な遷移先
inline style の url() による http(s):// および // 参照 (引用符あり・なし)
remote CSS @import / url() (http(s):// および //。大小文字無視。data: URI は対象外)
node_modules / package manager lock files
install hooks / third-party dependencies (package.json がある場合)
div/span + role=button (role="button link" のような空白区切りの token のいずれか。
  単一・二重引用符、引用符なし) によるネイティブ要素の再実装
コミット済み dist/nativum.css と src/ の整合性 (一時ディレクトリへ build して cmp。
  dist/ は上書きしない)
dist/SHA256SUMS の整合性
```

相対パスおよび同一文書の form action (`action="#"` / `action="/login"`) は許可する。

検査に使う `grep` / `find` 自体がエラーで終了した場合は、「違反なし」とはみなさず、違反とは別の内部エラー (`VERIFY FAIL: 内部エラー: ...`) として失敗する。

**制約の正直な範囲**: このスクリプトはNativum Coreと公式exampleの静的解析であり、「実行時に全く通信しない」ことの証明ではない。検査は `src/` の CSS と `examples/` / `skills/` の HTML に対するもので、`docs/` の markdown や `tools/verify.sh` 自体の実行環境（POSIX shell等）の健全性は対象外である。`VERIFY OK` は上記の静的検査を通過したことであり、Security Contract 全体の実行時証明ではない。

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
