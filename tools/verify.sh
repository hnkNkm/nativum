#!/usr/bin/env sh
# Nativum verify — executable supply-chain attack surface の検査
#
# 検査目的は package manager の存在検出ではなく、
# Nativum Core に第三者の実行可能な依存グラフが存在しないことの検証。
#
# 注意: このスクリプトは dist/ を再ビルドしない (書き込まない)。
# コミット済み dist/ と src/ の整合は「一時ディレクトリへビルドして cmp」で検査する
# (CI では ./tools/build.sh && git diff --exit-code -- dist/ && ./tools/verify.sh)。
#
# JS 探索は .git / .direnv / .opencode を prune する (.opencode は agent 実行環境)。
# HTML (*.html *.htm *.shtml)・CSS (*.css)・XML として解釈される文書型 (svg 等) の検査は、公式ルート
# (HTML・XML は examples/ skills/、CSS は src/ examples/ skills/。リンクを辿る) と、リポジトリ全体
# (JS 探索と同じ prune。リンクは辿らない) の和集合を対象にする (下記 scan_set)。markdown は対象外。
#
# POSIX shell + 標準Unix toolのみ。正規表現は POSIX ERE (\b や \s は使わない)。
#
# 検査に使う grep / find 自体のエラー (不正な正規表現・読めないファイル等) は
# 「違反なし」とみなさず、違反とは別の内部エラーメッセージで fail にする (fail closed)。
set -eu

cd "$(dirname "$0")/.."

fail() {
  echo "VERIFY FAIL: $1" >&2
  exit 1
}

# 一時ディレクトリ (dist drift の一時ビルド先、HTML 正規化コピー、検査ツールの stderr 置き場)。
TMPDIR_CHECK="$(mktemp -d)"
trap 'rm -r "$TMPDIR_CHECK"' EXIT HUP INT TERM

# 検査ツール自体の失敗は「違反なし」と区別する。
#   grep の終了状態: 0 = 一致あり、1 = 一致なし、2 以上 = エラー。エラーを一致なしと同一視すると
#   検査が黙って無効になるため、エラーは常に違反メッセージとは別の内部エラーとして fail にする。
#   POSIX sh には pipefail が無いので、パイプの前段は中間ファイル ($TMPDIR_CHECK) へ出力して
#   終了状態を個別に見る。fail は exit するため、gr / find_run / find_any はパイプや $( ) の中では使わない。
tool_error() { # $1 = 検査名, $2 = ツール名, $3 = 終了状態, $4 = ツールの stderr を保存したファイル
  fail "内部エラー: 検査「$1」の $2 が終了状態 $3 で失敗しました (違反の有無を判定できません): $(head -n 3 "$4" | tr '\n' ' ')"
}

# gr <検査名> <grep の引数...>: 一致あり = 0、一致なし = 1、grep のエラーはその場で fail。
# 標準出力は呼び出し側のリダイレクトに従う。
gr() {
  _gr_name="$1"
  shift
  _gr_st=0
  grep "$@" 2> "$TMPDIR_CHECK/tool.err" || _gr_st=$?
  if [ "$_gr_st" -gt 1 ]; then
    tool_error "$_gr_name" grep "$_gr_st" "$TMPDIR_CHECK/tool.err"
  fi
  return "$_gr_st"
}

# find_run <検査名> <find の引数...>: find を実行して出力を $FIND_OUT へ保存する。
# find 自体の失敗 (読めないディレクトリ等) は走査漏れになるため fail。
FIND_OUT="$TMPDIR_CHECK/find.out"
find_run() {
  _fr_name="$1"
  shift
  _fr_st=0
  find "$@" > "$FIND_OUT" 2> "$TMPDIR_CHECK/tool.err" || _fr_st=$?
  if [ "$_fr_st" -ne 0 ]; then
    tool_error "$_fr_name" find "$_fr_st" "$TMPDIR_CHECK/tool.err"
  fi
}

# find_any <検査名> <find の引数...>: find が 1 件でも出力すれば 0、無ければ 1。
# (出力は find_run と同じ $FIND_OUT。次の find_run / find_any で上書きされる)
find_any() {
  find_run "$@"
  [ -s "$FIND_OUT" ]
}

# scan_set <検査名> <公式ルート (空白区切り)> <find の名前条件...>: 検査対象ファイルの一覧を作る。
#   (A) 公式ルート: find -L (ツリー内のシンボリックリンクのファイル・ディレクトリを辿る。git はリンクを保存し、
#       ブラウザはリンク先がどこにあってもそのまま配信できるため)。結果は $SCAN_OFFICIAL。
#   (B) リポジトリ全体: JS/TS 検査と同じ prune (.git / .direnv / .opencode) でリンクは辿らず、名前に合う
#       ファイルとリンクのうち [ -f ] が真のものだけを ./ なしで $SCAN_REPO へ出す。-f はリンクを 1 回だけ辿るので、
#       名前が .html のリンクはリンク先を読み、リンク切れ・ディレクトリへのリンクは落ちる。ルート直下に
#       /nix/store 等へのリンクがあっても、その先は走査しない。
#   和集合 (LC_ALL=C sort -u) は $SCAN_LIST。呼び出しごとに 3 つとも上書きされる。
SCAN_OFFICIAL="$TMPDIR_CHECK/scan-official.txt"
SCAN_REPO="$TMPDIR_CHECK/scan-repo.txt"
SCAN_LIST="$TMPDIR_CHECK/scan-list.txt"
scan_set() {
  _ss_name="$1"
  _ss_roots="$2"
  shift 2
  find_run "$_ss_name (公式ルート)" -L $_ss_roots -type f \( "$@" \)
  cp "$FIND_OUT" "$SCAN_OFFICIAL"
  find_run "$_ss_name (リポジトリ全体)" . \( -path ./.git -o -path ./.direnv -o -path ./.opencode \) -prune -o \
    \( -type f -o -type l \) \( "$@" \) -print
  : > "$SCAN_REPO"
  while IFS= read -r _ss_p; do
    if [ -f "$_ss_p" ]; then
      printf '%s\n' "${_ss_p#./}" >> "$SCAN_REPO"
    fi
  done < "$FIND_OUT"
  _ss_st=0
  LC_ALL=C sort -u "$SCAN_OFFICIAL" "$SCAN_REPO" > "$SCAN_LIST" 2> "$TMPDIR_CHECK/tool.err" || _ss_st=$?
  if [ "$_ss_st" -ne 0 ]; then
    tool_error "$_ss_name" sort "$_ss_st" "$TMPDIR_CHECK/tool.err"
  fi
}

# 1. Nativum Core は HTML+CSS only — JS/TS runtime file が存在しない
#    (.git / .direnv / .opencode は Core の成果物ではないため除外)
#    -iname で拡張子の大小文字を無視し、mjs/cjs/mts/cts も含める
#    シンボリックリンクも名前で検査する (-type l)。リンクは辿らない (ツリー内に /nix/store 等への
#    リンクがあっても、リンク先は走査しない)。リンク先が何であっても、名前が .js なら違反。
if find_any "JS/TS runtime file" . \( -path ./.git -o -path ./.direnv -o -path ./.opencode \) -prune -o \
    \( -type f -o -type l \) \( \
      -iname '*.js' -o -iname '*.jsx' -o -iname '*.ts' -o -iname '*.tsx' \
      -o -iname '*.mjs' -o -iname '*.cjs' -o -iname '*.mts' -o -iname '*.cts' \
    \) -print; then
  fail "JavaScript/TypeScript runtime file found (CoreはHTML+CSS only)"
fi

# 2. install artifacts / 依存グラフの痕跡が存在しない
if find_any "node_modules" . \( -path ./.git -o -path ./.direnv -o -path ./.opencode \) -prune -o \
    -type d -name node_modules -print; then
  fail "node_modules directory found (installが実行されている)"
fi

for f in package-lock.json pnpm-lock.yaml yarn.lock npm-shrinkwrap.json; do
  if find_any "install artifact $f" . \( -path ./.git -o -path ./.direnv -o -path ./.opencode \) -prune -o \
      -name "$f" -print; then
    fail "package manager install artifact found: $f (Nativum Coreは依存を持たない)"
  fi
done

# 3. Nativum Core は Node-based build を採用しない
for f in vite.config.* webpack.config.* postcss.config.*; do
  if [ -f "$f" ]; then
    fail "Node build config found: $f"
  fi
done

# 4. package.json が存在する場合、passive artifact metadata であること
#    (将来の npm 配布用。dependencies が空・install hook が無いことを検査する)
if [ -f package.json ]; then
  echo "  package.json を検査 (passive artifact metadata)..."

  for key in dependencies optionalDependencies peerDependencies; do
    if gr "package.json ($key)" -Eq "\"$key\"" package.json; then
      if ! gr "package.json ($key が空)" -Eq "\"$key\"[[:space:]]*:[[:space:]]*\{\}" package.json; then
        fail "package.json の $key が空ではありません (third-party runtime dependency)"
      fi
    fi
  done

  for hook in preinstall install postinstall prepare prepublish; do
    if gr "package.json ($hook)" -Eq "\"$hook\"" package.json; then
      fail "install lifecycle script ($hook) が package.json に存在します (executable install hook)"
    fi
  done

  # runtime JavaScript entry point の禁止 (main は nativum.css のみ許可)
  if gr "package.json (runtime JavaScript entry point)" -Eq '"(main|module|exports|bin)"[[:space:]]*:[[:space:]]*"[^"]*\.(js|mjs|cjs|ts|tsx)"' package.json; then
    fail "package.json に runtime JavaScript entry point が存在します"
  fi

  echo "  package.json: passive artifact metadata OK"
fi

# 5. コミット済み dist/ と src/ の整合性 (dist drift の検出)
#    dist/ を破壊せず、一時ディレクトリへビルドして比較する
NATIVUM_DIST="$TMPDIR_CHECK" ./tools/build.sh > /dev/null

if ! cmp -s "$TMPDIR_CHECK/nativum.css" dist/nativum.css; then
  fail "dist/nativum.css が src/ と一致しません (tools/build.sh で再生成し、dist/ をコミットしてください)"
fi

if ! cmp -s "$TMPDIR_CHECK/SHA256SUMS" dist/SHA256SUMS; then
  fail "dist/SHA256SUMS が nativum.css と一致しません"
fi

# 共有定義: CSS の検査 (6) と HTML の検査 (7) の両方が使うデコーダ・正規化・URL の先頭形。
#
# デコード: ブラウザは属性値の文字参照 (href="&#104;ttps://…") と CSS のエスケープ (url(\68ttps://…)) を
#   展開してから URL として扱う。そこで正規化の前に、デコードしたコピーを 1 回だけ作る (元ファイルは変更しない)。
#   1 つの awk プログラムに 2 つのスイッチがあり (-v ent=… -v css=…、1 で有効)、行ごとに ent、css の順で処理する。
#   ent (文字参照):
#   - デコードするのは数値参照 (10 進 &#NNN / 16 進 &#xHH・&#XHH。; は省略可、先頭の 0 は任意個、
#     桁は最長一致なので &#1045; は &#104 + 5 ではない) と、ASCII 記号を表す名前付き参照
#     (; 必須、大小文字を区別する) だけ。
#   - 対象は符号位置 1〜126 のみ。マークアップに意味のある & < > " ' は数値でも名前 (&amp; &lt; 等) でも
#     デコードしない。コード例の &lt;script src="https://…"&gt; は文字列のまま無害に残り、引用符あり値の
#     境界も動かない。127 以上・0・不正な参照 (&#; / 未知の名前) も元のまま。処理は 1 回だけ
#     (&amp;#104; は &#104; のまま)。
#   - 1〜31 (タブ・LF・CR 等の制御文字) の参照は TAB 1 文字にする。下の正規化で生のタブ・改行と
#     同じマーカーになる。
#   css (CSS のエスケープ。ent の結果に対して、バックスラッシュごとに 1 回だけ左から右へ):
#   - バックスラッシュ + 16 進 1〜6 桁 (桁は数えて止める。直後の空白・TAB は 1 文字だけ消費する): 符号位置
#     1〜126 なら文字へ (1〜31 は TAB 1 文字)。ただし " & ' < > は ent と同じ理由でデコードしない。
#     範囲外・0・デコードしない文字は元のテキスト (バックスラッシュ・桁・消費した空白) のまま。
#   - バックスラッシュ + その他の 1 文字: " ' < > & なら元のまま、他は文字そのもの
#     (\\ → \、\h → h、\ + 空白 → 空白、\ + TAB → TAB)。\\68 は \ + 68 であり h にならない。
#   - 行末のバックスラッシュは削除する。
#   awk は LC_ALL=C (バイト単位。多バイト文字はそのまま通す) で、BSD awk / gawk / mawk のどれでも同じ
#   結果になる機能だけで書く (interval 式・strtonum・gensub・\x エスケープは使わない)。
DECODE_AWK='
BEGIN {
  n = split("Tab:9 NewLine:10 excl:33 num:35 dollar:36 percnt:37 lpar:40 rpar:41 ast:42 midast:42 plus:43 comma:44 period:46 sol:47 colon:58 semi:59 equals:61 quest:63 commat:64 lsqb:91 lbrack:91 bsol:92 rsqb:93 rbrack:93 Hat:94 lowbar:95 UnderBar:95 grave:96 DiacriticalGrave:96 lcub:123 lbrace:123 verbar:124 vert:124 VerticalLine:124 rcub:125 rbrace:125", P, " ")
  for (i = 1; i <= n; i++) { split(P[i], kv, ":"); N[kv[1]] = kv[2] + 0 }
  hex = "0123456789abcdef"; sq = sprintf("%c", 39)
}
{
  s = $0
  if (ent + 0) {
    o = ""
    while ((p = index(s, "&")) > 0) {
      o = o substr(s, 1, p - 1); s = substr(s, p); v = -1
      if (match(s, /^&#[0-9]+;?/)) {
        t = substr(s, 1, RLENGTH); v = 0
        for (i = 3; i <= length(t); i++) { c = substr(t, i, 1); if (c == ";") break; v = v * 10 + c; if (v > 1000) v = 1000 }
      } else if (match(s, /^&#[xX][0-9a-fA-F]+;?/)) {
        t = substr(s, 1, RLENGTH); v = 0
        for (i = 4; i <= length(t); i++) { c = substr(t, i, 1); if (c == ";") break; v = v * 16 + index("0123456789abcdef", tolower(c)) - 1; if (v > 1000) v = 1000 }
      } else if (match(s, /^&[A-Za-z]+;/)) {
        t = substr(s, 1, RLENGTH); k = substr(t, 2, RLENGTH - 2)
        if (k in N) v = N[k]
      } else t = "&"
      if (v >= 1 && v <= 126 && v != 34 && v != 38 && v != 39 && v != 60 && v != 62) {
        if (v < 32) o = o "\t"; else o = o sprintf("%c", v)
      } else o = o t
      s = substr(s, length(t) + 1)
    }
    s = o s
  }
  if (css + 0) {
    o = ""
    while ((p = index(s, "\\")) > 0) {
      o = o substr(s, 1, p - 1); s = substr(s, p + 1)
      if (s == "") break
      m = 0; v = 0
      while (m < 6 && m < length(s) && (d = index(hex, tolower(substr(s, m + 1, 1)))) > 0) { v = v * 16 + d - 1; m++ }
      if (m > 0) {
        t = "\\" substr(s, 1, m); s = substr(s, m + 1); c = substr(s, 1, 1)
        if (c == " " || c == "\t") { t = t c; s = substr(s, 2) }
        if (v >= 1 && v <= 126 && v != 34 && v != 38 && v != 39 && v != 60 && v != 62) {
          if (v < 32) o = o "\t"; else o = o sprintf("%c", v)
        } else o = o t
      } else {
        c = substr(s, 1, 1); s = substr(s, 2)
        if (index("\"&<>" sq, c) > 0) o = o "\\" c; else o = o c
      }
    }
    s = o s
  }
  print s
}
'

# decode_run <検査名> <ent> <css> <入力> <出力>: DECODE_AWK で入力をデコードして出力へ書く。awk の失敗は内部エラー
# (デコードされていないファイルを黙って検査しない)。パイプの途中に置かないため終了状態を直接見られる。
decode_run() {
  _dr_st=0
  LC_ALL=C awk -v ent="$2" -v css="$3" "$DECODE_AWK" "$4" > "$5" 2> "$TMPDIR_CHECK/tool.err" || _dr_st=$?
  if [ "$_dr_st" -ne 0 ]; then
    tool_error "$1" awk "$_dr_st" "$TMPDIR_CHECK/tool.err"
  fi
}

# 自己テスト: この環境の awk の方言は手元で試せないため、実ファイルをデコードする前に固定の入力を
# デコードして期待と比べる。一致しなければ検査を続けない。
#   ent: 10 進・16 進の x / X・; なし・先頭の 0・名前付き・制御文字・デコードしない & < > " ' と範囲外・不正な参照
#        (css を切っているのでバックスラッシュは触らない)
#   css: 16 進 (直後の空白あり・なし、6 桁、7 桁目は対象外、大文字)・非 16 進・\\・デコードしない 5 文字
#        (文字そのものと 16 進の両方)・制御文字・0・範囲外・TAB・行末のバックスラッシュ・文字参照は触らない
#   ent + css: 文字参照のあとに CSS エスケープ (&#92;68 → \68 → h、\&#104; → \h → h)
# decode_selftest <名前> <ent> <css> <入力> <期待> <awk が扱えないもの>
decode_selftest() {
  printf '%s\n' "$4" > "$TMPDIR_CHECK/decode-in.txt"
  printf '%s\n' "$5" > "$TMPDIR_CHECK/decode-want.txt"
  decode_run "$1の自己テスト" "$2" "$3" "$TMPDIR_CHECK/decode-in.txt" "$TMPDIR_CHECK/decode-got.txt"
  if ! cmp -s "$TMPDIR_CHECK/decode-want.txt" "$TMPDIR_CHECK/decode-got.txt"; then
    fail "内部エラー: $1の自己テストが期待と一致しません (この環境の awk では $6を正しく扱えず、検査を行えません)"
  fi
}
TB="$(printf '\t')"
SQ="'"
NL='
'
decode_selftest "文字参照デコード" 1 0 \
  'a&#104;&#x68;&#X48;&#00065;&#104z&colon;&#1;&amp;&#38;&lt;&#60;&gt;&#62;&quot;&#34;&apos;&#39;&#1045;&#0;&bogus;&#;\68' \
  'ahhHAhz:'"$TB"'&amp;&#38;&lt;&#60;&gt;&#62;&quot;&#34;&apos;&#39;&#1045;&#0;&bogus;&#;\68' \
  "HTML の文字参照"
decode_selftest "CSS エスケープデコード" 0 1 \
  'a\68|b\68 |c\000068|d\000068 |e\h\\|f\ g|h\"\'"$SQ"'\<\>\&|i\22 \26 \27 \3c \3e |j\1 |k\7f|l\e9 |m\0 |n\2F|o\41 \42x|r\0000417|&#104;|s\'"$TB"'t|u\41'"$TB"'v'"$NL"'end\' \
  'ah|bh|ch|dh|eh\|f g|h\"\'"$SQ"'\<\>\&|i\22 \26 \27 \3c \3e |j'"$TB"'|k\7f|l\e9 |m\0 |n/|oABx|rA7|&#104;|s'"$TB"'t|uAv'"$NL"'end' \
  "CSS のエスケープ"
decode_selftest "文字参照・CSS エスケープ併用デコード" 1 1 \
  '&#92;68ttps|&#92;&#92;|\&#104;|\&lt;|&#x5c;41 |&#9;x' \
  'https|\|h|\&lt;|A|'"$TB"'x' \
  "HTML の文字参照と CSS のエスケープ"

# 検査用の正規化: flatten_run <検査名> <入力> <出力> は、デコード後のテキストをファイルごとに 1 行にして
# 出力へ追記する (出力は呼び出し側で空にしておく)。
#   生の FF (0x0C) は空白へ、CR / LF / TAB は FF (マーカー) へ置き換える。
#   - HTML tokenizer では FF も CR / LF / TAB も空白なので、タグが複数行に分かれていても 1 つの
#     正規表現が全体にマッチする ([[:space:]] は FF を含む)。属性 walker はそのまま使える。
#     CSS でも改行・TAB・FF は空白なので、複数行の url( / @import / @font-face が 1 つの正規表現に収まる。
#   - URL パーサは URL 中のタブ・改行を削除する (href="ht<改行>tps://host/" は https://host/ になる)
#     が、FF は削除しない。そのためマーカーと、元からの空白・FF を区別できる。URL の先頭形・scheme を
#     見る検査はマーカーを 0 個以上許容し (下記 FFR)、実際の空白は許容しない。
#   ファイルごとに 1 行 (echo で改行を足す) とし、別ファイルの内容同士は連結しない。
flatten_run() {
  _fl_st=0
  tr '\f\r\n\t' ' \f\f\f' < "$2" >> "$3" 2> "$TMPDIR_CHECK/tool.err" || _fl_st=$?
  if [ "$_fl_st" -ne 0 ]; then
    tool_error "$1" tr "$_fl_st" "$TMPDIR_CHECK/tool.err"
  fi
  echo >> "$3"
}

# URL の先頭形 (大小文字は grep -i が無視する)。URL パーサが正規化する書き方を含める。CSS と HTML で共有する。
#   FFR: マーカー (上記の FF) の 0 個以上。ff_lit はリテラルの各文字の間に FFR を挟んだ ERE 断片を出す。
#   remote (H_URL_R): http: / https: (// が無くても、file: や http: のページでは別ホストへ解決される)
#   protocol-relative (H_URL_P): スラッシュ・バックスラッシュ 2 文字 (// \\ /\ \/ のどれでも)
#   H_FULL_R / H_FULL_P: 従来の http(s):// と // (inline style と <meta content> の既存規則で使う)
#   H_DATA / H_JS: data: と javascript:
#   生の空白は許容しない (href="h ttps://x" や href="java script:x" は URL の先頭形ではない)。
#   既知の過大検出: 引用符なし値は生の改行・タブで終わる (HTML tokenizer) が、パターンは許容する
#   (<img src=ht<改行>tps://x>)。ping / srcset のリストは改行・タブでも区切られる。
FF="$(printf '\f')"
FFR="$FF*"
ff_lit() {
  _fl_s="$1"
  _fl_o=""
  while [ -n "$_fl_s" ]; do
    _fl_r="${_fl_s#?}"
    _fl_c="${_fl_s%"$_fl_r"}"
    if [ -n "$_fl_o" ]; then
      _fl_o="$_fl_o$FFR"
    fi
    _fl_o="$_fl_o$_fl_c"
    _fl_s="$_fl_r"
  done
  printf '%s' "$_fl_o"
}
H_URL_R="$(ff_lit http)$FFR(s$FFR)?:"
H_URL_P="[/\\]$FFR[/\\]"
H_URL_RP="($H_URL_R|$H_URL_P)"
H_FULL_R="$H_URL_R$FFR/$FFR/"
H_FULL_P="/$FFR/"
H_DATA="$(ff_lit data)$FFR:"
H_JS="$(ff_lit javascript)$FFR:"

# 6. remote リソースが存在しない (CSS側)
#    url() / @import の直後 (任意の空白・引用符のあと) が http(s):// または //
#    data: URI は :// が url( の直後に来ないためマッチしない。
#    行全体を data:image で除外しない (同一行の remote url を隠すため)。
if gr "CSS の remote URL" -rinE '(@import|url\()[[:space:]]*["'"'"']?https?://' src/; then
  fail "remote URL found in CSS (implicit remote resource loading)"
fi

if gr "CSS の protocol-relative URL" -rinE '(@import|url\()[[:space:]]*["'"'"']?//' src/; then
  fail "protocol-relative URL found in CSS (implicit remote resource loading)"
fi

if gr "CSS の remote font" -rnE 'font-family:[^;]*(url\()|@font-face[^{]*\{[^}]*url\(' src/ > /dev/null; then
  fail "remote font found"
fi

# 6b. CSS を正規化してから再検査する (src/ examples/ skills/ とリポジトリ全体の全 *.css、拡張子の大小文字は無視)。
#   上の 3 つの grep は行単位なので、url(⏎"https://…") や @import⏎"https://…"、複数行の
#   @font-face { … src: url(…) } は見えず、CSS のエスケープ (url(\68ttps://…)) やコメント
#   (@import/**/"https://…") も解釈しない。そこで各ファイルを css=1 でデコードし (CSS に文字参照は無いので
#   ent=0)、HTML と同じ 1 行へ正規化したコピーを検査する。上の 3 つの grep はそのまま残す。
#   URL を読み込む文脈は次の 3 つ。URL の先頭形は HTML と共通 (H_URL_R / H_URL_P、マーカー許容)。
#   - (url|src)( + 任意の空白 + 任意の引用符 + 任意の空白 (src( は url( の文字列形)
#   - @import + GAP (空白と CSS コメントの繰り返し) + (引用符 + 任意の空白、または上の url( / src( 形)
#   - image-set( / image( / cross-fade( (-webkit- 付きも) + ; { } 以外の任意の文字 + 引用符 + 任意の空白
#     (これらは url() なしで文字列を URL として読み込む。関数名を列挙するのは、a:not([href^="https://…"]) のように
#     属性セレクタの文字列を持つ関数型擬似クラスを誤検出しないため)
#   data: URI は url( の直後でも通る。@import の直後に data: が来る場合だけ違反にする
#   (data: の stylesheet は内容を検査できない)。
#   font は @font-face ブロック内の url( と、font-family 宣言 (; { } を越えない) 内の url(。
#   既知の過検出: コメントや文字列の中の url(https://…) / src("https://…") / image-set("https://…") 等も違反になる
#   (行単位の検査と同じ)。data: の font を持つ @font-face も違反になる。
#   違反が見つかったらそのファイルのパスを標準出力へ出す。
#   探索は scan_set (上記)。リンクの循環で find が失敗したら内部エラー。
CSS_GAP='([[:space:]]|/\*[^*]*\*+([^/*][^*]*\*+)*/)*'
CSS_URLFN="(url|src)\([[:space:]]*[\"']?[[:space:]]*"
CSS_IMPORT="@import$CSS_GAP([\"'][[:space:]]*|$CSS_URLFN)"
CSS_IMGSET="(image-set|image|cross-fade)\([^;{}]*[\"'][[:space:]]*"
CSS_CTX="($CSS_URLFN|$CSS_IMPORT|$CSS_IMGSET)"
CSS_DEC="$TMPDIR_CHECK/css-decoded.txt"
CSS_FLAT="$TMPDIR_CHECK/css-flat.txt"
scan_set "CSS 検査対象の探索" "src examples skills" -iname '*.css'
CSS_FILES="$(cat "$SCAN_LIST")"
for f in $CSS_FILES; do
  decode_run "CSS のエスケープデコード" 0 1 "$f" "$CSS_DEC"
  : > "$CSS_FLAT"
  flatten_run "CSS の正規化" "$CSS_DEC" "$CSS_FLAT"

  if gr "CSS (正規化後) の remote URL" -Ei "$CSS_CTX$H_URL_R" "$CSS_FLAT" > /dev/null; then
    echo "$f"
    fail "remote URL found in CSS (implicit remote resource loading)"
  fi

  if gr "CSS (正規化後) の protocol-relative URL" -Ei "$CSS_CTX$H_URL_P" "$CSS_FLAT" > /dev/null; then
    echo "$f"
    fail "protocol-relative URL found in CSS (implicit remote resource loading)"
  fi

  if gr "CSS (正規化後) の @font-face" -Ei '@font-face[^{]*\{[^}]*url\(' "$CSS_FLAT" > /dev/null \
    || gr "CSS (正規化後) の font-family" -Ei 'font-family[[:space:]]*:[^;{}]*url\(' "$CSS_FLAT" > /dev/null; then
    echo "$f"
    fail "remote font found"
  fi

  if gr "CSS (正規化後) の data: stylesheet" -Ei "$CSS_IMPORT$H_DATA" "$CSS_FLAT" > /dev/null; then
    echo "$f"
    fail "data: URL stylesheet found in CSS"
  fi
done

# 7. remote / 実行可能 markup が存在しない (HTML — examples/ skills/ とリポジトリ全体の全 *.html / *.htm / *.shtml)
#    相対・同一文書の form action ("#", "/login") は許可。
#    通常の <a href="https://..."> はランタイム資源とはみなさない。
#    正規表現は POSIX ERE のみを使用する (\b や \s は使わない)
#    属性値は引用符あり ("..." / '...') でも引用符なし (href=https://... のような
#    HTML として有効な書き方) でも検査する。
#    タグ名・属性名は大小文字を区別しないため、HTML の grep は全て -i を付ける。
#    タグは複数行に分けて書けるため、検査前に各ファイルを 1 行へ正規化する (下記)。
#    タグ内の属性は [^>]* ではなく、属性を 1 つずつ辿る共通 walker (下記 H_*) で
#    到達する。引用符あり値の中の > (alt="a>b") や、属性区切りの / (<img/src=...>)、
#    値の直後に区切りなしで続く属性 (alt="x"src=...) があっても取りこぼさない。
#    属性値の文字参照 (href="&#104;ttps://…") は検査前にデコードする。URL パーサが削除するタブ・改行
#    (href="ht<改行>tps://…") は、正規化コピー上のマーカーとして URL の形の検査が許容する (下記)。
# 探索は scan_set (CSS と同じ)。一覧は $SCAN_LIST を使う ($( ) の中では fail が効かないため helper は外で呼ぶ)。
# 一覧は引き続き未クォートで反復する (ファイル名に空白を含めない前提)。
# official example HTML の有無は公式ルート側 ($SCAN_OFFICIAL) だけで判定する (リポジトリ全体の分は数えない)。
scan_set "HTML 検査対象の探索" "examples skills" -iname '*.html' -o -iname '*.htm' -o -iname '*.shtml'
if [ ! -s "$SCAN_OFFICIAL" ]; then
  fail "official example HTML が見つかりません"
fi
HTML_FILES="$(cat "$SCAN_LIST")"

# 検査用の正規化コピーを 2 つ作る (デコードと 1 行化は上の共有定義)。
#   $HTML_FLAT: 文字参照だけをデコードしたコピー。大半の HTML 検査はこれだけを読む
#     (CSS エスケープを解釈すると src="\\host\x" がバックスラッシュ 1 文字になり、URL の形が変わってしまう)。
#   $HTML_FLAT_CSS: 文字参照のあとに CSS エスケープもデコードしたコピー。CSS として解釈される文脈の検査
#     (inline style の url() 2 件と、属性の url() / image-set() 2 件) だけが $HTML_FLAT と両方を読む。
#   以降の HTML 検査は $HTML_FILES ではなくこれらを対象にする。
HTML_DEC="$TMPDIR_CHECK/html-decoded.txt"
HTML_FLAT="$TMPDIR_CHECK/html-flat.txt"
HTML_FLAT_CSS="$TMPDIR_CHECK/html-flat-css.txt"
: > "$HTML_FLAT"
: > "$HTML_FLAT_CSS"
for f in $HTML_FILES; do
  decode_run "HTML の文字参照デコード" 1 0 "$f" "$HTML_DEC"
  flatten_run "HTML の正規化" "$HTML_DEC" "$HTML_FLAT"
  decode_run "HTML の文字参照・CSS エスケープデコード" 1 1 "$f" "$HTML_DEC"
  flatten_run "HTML の正規化 (CSS エスケープ解釈後)" "$HTML_DEC" "$HTML_FLAT_CSS"
done

# 開始タグの属性 walker (全ての「タグ内の属性」検査で共有する):
#   <タグ名 区切り ($H_ATTR)* 目的の属性名 = ... の形で、整形式の属性を 1 つずつ辿る。
#   HTML tokenizer に合わせて次のように読む。
#   - 属性名: 空白・/ ・> ・= 以外の並び (引用符も名前の一部になる: <img "x" src=...>)
#   - 値は "..." / '...' / 引用符なしのいずれか。引用符あり値は 1 つの値として読み飛ばすので、
#     title="a>b" や title="set onwards=5" の中身は属性として扱われない。
#   - 引用符なし値: 先頭は引用符・空白・> 以外、以降は空白と > 以外 (alt=a"b のように
#     2 文字目以降の引用符は値の一部)。終わりは空白 (/ は値の一部なので a/onclick=x は
#     1 つの値)。
#   区切りは空白と / (HTML は <a/onclick=x> も属性区切りとして扱う)。
#   引用符あり値の直後は区切りなしで次の属性が続いてよい (class="x"onclick=x)。
HS='[[:space:]/]'
HW='[[:space:]]*'
H_ANAME="[^[:space:]/>=]+"
H_QVAL="(\"[^\"]*\"|'[^']*')"
H_UVAL="[^[:space:]>\"'][^[:space:]>]*"
H_ATTR="$H_ANAME($HS+|$HW=$HW$H_QVAL$HS*|$HW=$HW$H_UVAL[[:space:]]+)"

# ランタイム資源属性は要素名で絞らず、どの開始タグでも検査する (<track src> / <a ping> /
# <body background> / SVG <image href> のような固定リスト外の要素も見逃さない)。
#   単一 URL 属性: src data poster action formaction background
#     と、取得に使われる古い属性 codebase classid manifest lowsrc dynsrc、SMIL で属性値を
#     差し替える to from by (<set attributeName="href" to="https://…">)。
#     値の先頭 (引用符の内側の空白は許可。ブラウザは先頭の空白を除去する) に URL があれば違反。
#   srcset / imagesrcset: 「候補」の先頭 = 値の先頭、またはカンマの直後 (空白は任意) が URL なら違反。
#     URL 内のカンマ (data:...;base64,//8A や ?a=1,//x) は候補の区切りではない。
#     そこで区切りは「カンマ+空白」か「空白で区切られた descriptor (1x / 100w) の直後のカンマ」
#     (srcset="a.png 1x,//host/x.png 2x") に限る。引用符なし値は空白を含められず 1 つの URL なので
#     先頭だけを見る。引用符あり値は閉じ引用符を越えないよう "[^"]*" / '[^']*' の中で探す。
#   ping / attributionsrc: 空白区切りの各 token の先頭が URL なら違反 (ping="/local //host/p")。
#   archive: 空白またはカンマ区切りの各 item の先頭が URL なら違反 (archive="a.jar,https://host/x.jar")。
#     引用符なし値は空白を含められないのでカンマの直後だけを見る。
#   values: ; 区切りの各 item の先頭が URL なら違反 (; の後の空白は任意。values="a.png; //host/x.png")。
#   cite / longdesc / profile / itemtype / itemid / xmlns* / data-* は取得に使われないため対象外。
# 値の途中に現れる http(s):// や // (クエリ文字列・data: URI) は URL の先頭ではないので対象外。
res_any_re() {
  _u="$1"
  _first="[\"']?$HW$_u"
  _cand_d="\"[^\"]*(,[[:space:]]+|[[:space:]][^[:space:],\"]*,)$HW$_u"
  _cand_s="'[^']*(,[[:space:]]+|[[:space:]][^[:space:],']*,)$HW$_u"
  _ping_d="\"[^\"]*[[:space:]]$_u"
  _ping_s="'[^']*[[:space:]]$_u"
  _arc_d="\"[^\"]*[[:space:],]$HW$_u"
  _arc_s="'[^']*[[:space:],]$HW$_u"
  _arc_u="(,|[^[:space:]>\"'][^[:space:]>]*,)$_u"
  _val_d="\"[^\"]*;$HW$_u"
  _val_s="'[^']*;$HW$_u"
  _val_u="(;|[^[:space:]>\"'][^[:space:]>]*;)$_u"
  printf '%s' "<[a-z][^[:space:]/>]*$HS+($H_ATTR)*((src|data|poster|action|formaction|background|codebase|classid|manifest|lowsrc|dynsrc|to|from|by)$HW=$HW$_first|(srcset|imagesrcset)$HW=$HW($_first|$_cand_d|$_cand_s)|(ping|attributionsrc)$HW=$HW($_first|$_ping_d|$_ping_s)|archive$HW=$HW($_first|$_arc_d|$_arc_s|$_arc_u)|values$HW=$HW($_first|$_val_d|$_val_s|$_val_u))"
}

# href / xlink:href は <a> と <area> の遷移リンクだけ remote を許可する (通常の
# <a href="https://..."> はランタイム資源ではない)。ERE には「a / area 以外」を書けないので、
# grep -o で一致した開始タグの断片を中間ファイルへ取り出し、<a / <area で始まるものを
# grep -v で除外する (パイプにせず、2 段とも終了状態を個別に見る)。
# (href を含む正規表現は ping 等の他属性を持たないため、a の別属性が除外に巻き込まれない)
res_nav_re() {
  printf '%s' "<[a-z][^[:space:]/>]*$HS+($H_ATTR)*(href|xlink:href)$HW=$HW[\"']?$HW$1"
}
H_NAV_OK='^<(a|area)([[:space:]/]|$)'

# nav_remote <検査名> <URL の先頭形>: <a> / <area> 以外の href / xlink:href の値が URL で始まれば 0。
nav_remote() {
  gr "$1 (href の抽出)" -oEi "$(res_nav_re "$2")" "$HTML_FLAT" > "$TMPDIR_CHECK/nav-href.txt" || return 1
  gr "$1 (a / area の除外)" -vEi "$H_NAV_OK" "$TMPDIR_CHECK/nav-href.txt" > /dev/null
}

# url() / src() / image-set() / image() / cross-fade() は style 以外の属性でも資源を読み込む (SVG の fill / filter / mask /
# clip-path / cursor、SMIL の to / from 等)。開始タグの任意の属性 (名前は問わない) の値 (引用符あり・なし) の中に
#   (url|src)( + 任意の空白 + 任意の引用符 + 任意の空白 + URL の先頭形
#   (image-set|image|cross-fade)( + ; { } 以外の任意の文字 + 引用符 + 任意の空白 + URL の先頭形
# があれば違反。url(#id) や url(../x.svg#f) は URL の先頭形ではないので通る。
# 文字列の引用符は属性自身の区切りとは別の種類 (style="…image-set('https://…' 1x)")。引用符なし値では
# どちらでもよい。属性 walker を通るため、本文中の image-set("https://…") は対象外。
# title="url(https://…)" や data-bg="url(//…)" のような属性も違反になる (意図した過検出)。
# 関数名を列挙するのは CSS 側と同じ理由 (属性セレクタの文字列を持つ関数型擬似クラスを誤検出しない)。
res_url_re() {
  _uf="(url|src)\([[:space:]]*[\"']?$HW$1"
  _isd="(image-set|image|cross-fade)\([^;{}\"]*'$HW$1"
  _iss="(image-set|image|cross-fade)\([^;{}']*\"$HW$1"
  _isu="(image-set|image|cross-fade)\([^;{}[:space:]>]*[\"']$HW$1"
  printf '%s' "<[a-z][^[:space:]/>]*$HS+($H_ATTR)*$H_ANAME$HW=$HW(\"[^\"]*($_uf|$_isd)|'[^']*($_uf|$_iss)|([^[:space:]>\"'][^[:space:]>]*)?($_uf|$_isu))"
}

if gr "リソース属性 (http(s):)" -Ei "$(res_any_re "$H_URL_R")" "$HTML_FLAT" > /dev/null \
  || nav_remote "href / xlink:href (http(s):)" "$H_URL_R"; then
  fail "remote resource attribute found in official examples"
fi

if gr "リソース属性 (//)" -Ei "$(res_any_re "$H_URL_P")" "$HTML_FLAT" > /dev/null \
  || nav_remote "href / xlink:href (//)" "$H_URL_P"; then
  fail "protocol-relative resource attribute found in official examples"
fi

# <meta content> (content は meta 専用の属性。他の要素では検査しない)
#   (a) 値の中のどこかに http(s)://: 引用符あり (閉じ引用符まで) と、引用符なし (空白か > まで) の両方。
#       どの <meta> にも適用する (URL 中のタブ・改行は許容する)。
#   (b) meta refresh の remote / protocol-relative な遷移先: http-equiv の値がちょうど refresh
#       (引用符あり・なし、大小文字は無視) の <meta> だけに適用する。http-equiv と content は
#       どちらの順序でもよく、どちらも属性 walker で辿る。content の値の先頭が refresh 形式
#       (秒数 + 区切り [; , 空白] + 任意の url= + 任意の引用符) で、その直後が http: / https:
#       (// なしでも) または スラッシュ・バックスラッシュ 2 文字 (// \\ /\ \/)。
#       http-equiv=refresh を持たない <meta> の content="2024 // roadmap" のような通常の文章は
#       対象にしない (data-http-equiv や http-equiv="refreshing" も refresh ではない)。
#   H_META_REF_A: http-equiv が content より前。H_META_REF_B: content が前で、値を最後まで読み飛ばして
#   から walker で http-equiv へ進む (値が引用符あり / 引用符なしかで終わり方が違うので 3 通り)。
H_META="<meta$HS+($H_ATTR)*content$HW=$HW"
H_REFV="[0-9.]+[[:space:];,]+(url$HW=$HW)?[\"']?$HW$H_URL_RP"
H_HEQ_A="http-equiv$HW=$HW(\"refresh\"|'refresh'|refresh[[:space:]])$HS*"
H_HEQ_B="http-equiv$HW=$HW(\"refresh\"|'refresh'|refresh([[:space:]>]|\$))"
H_META_REF_A="<meta$HS+($H_ATTR)*$H_HEQ_A($H_ATTR)*content$HW=$HW[\"']?$HW$H_REFV"
H_META_REF_B="$H_META(\"$HW$H_REFV[^\"]*\"$HS*|'$HW$H_REFV[^']*'$HS*|$HW$H_REFV[^[:space:]>]*[[:space:]]+)($H_ATTR)*$H_HEQ_B"
if gr "meta content (http(s)://)" -Ei "$H_META(\"[^\"]*|'[^']*|[^[:space:]>]*)$H_FULL_R" "$HTML_FLAT" > /dev/null \
  || gr "meta refresh (http-equiv が先)" -Ei "$H_META_REF_A" "$HTML_FLAT" > /dev/null \
  || gr "meta refresh (content が先)" -Ei "$H_META_REF_B" "$HTML_FLAT" > /dev/null; then
  fail "remote URL found in meta content of official examples"
fi

# inline style 内の url(https://...) / url(//...)
# 値は引用符あり (閉じ引用符まで) でも引用符なし (空白か > まで) でもよい。
# CSS として解釈される文脈なので、CSS エスケープを解釈したコピーも読む (url(\68ttps://…))。
if gr "inline style の remote url()" -Ei 'style[[:space:]]*=[[:space:]]*(["'"'"'][^"'"'"']*|[^[:space:]>]*)url\([[:space:]]*["'"'"']?'"$H_FULL_R" "$HTML_FLAT" "$HTML_FLAT_CSS" > /dev/null; then
  fail "remote url() found in inline style of official examples"
fi

if gr "inline style の protocol-relative url()" -Ei 'style[[:space:]]*=[[:space:]]*(["'"'"'][^"'"'"']*|[^[:space:]>]*)url\([[:space:]]*["'"'"']?'"$H_FULL_P" "$HTML_FLAT" "$HTML_FLAT_CSS" > /dev/null; then
  fail "protocol-relative url() found in inline style of official examples"
fi

# 上の inline style の 2 検査のあとで、style 以外の属性も含む任意の属性を検査する
# (style の従来形は上のメッセージのまま。http: / \\ など上で拾えない形はここで拾う)。
# こちらも CSS として解釈される文脈なので、CSS エスケープを解釈したコピーも読む。
if gr "属性の remote url()" -Ei "$(res_url_re "$H_URL_R")" "$HTML_FLAT" "$HTML_FLAT_CSS" > /dev/null; then
  fail "remote url() found in attribute of official examples"
fi

if gr "属性の protocol-relative url()" -Ei "$(res_url_re "$H_URL_P")" "$HTML_FLAT" "$HTML_FLAT_CSS" > /dev/null; then
  fail "protocol-relative url() found in attribute of official examples"
fi

if gr "<script" -Ei '<script' "$HTML_FLAT" > /dev/null; then
  fail "<script> found in official examples"
fi

if gr "<style" -Ei '<style' "$HTML_FLAT" > /dev/null; then
  fail "<style> found in official examples"
fi

if gr "javascript:" -Ei "$H_JS" "$HTML_FLAT" > /dev/null; then
  fail "javascript: URL found in official examples"
fi

# inline event handler (on*=)
#   (a) 値が引用符あり: on[a-z]+ = " / ' はどこに現れても検出する (任意の on* 名・大小文字無視)
#   (b) 値が引用符なし: 一般の on[a-z]+= は once= / one= / online= のような非handler属性や
#       本文・属性値の中の文字列と区別できないため、開始タグの「属性位置」にある場合だけ検出する。
#       上の属性 walker で on[a-z]+ = の手前まで辿る。本文 (> のあと) は対象外。
#       handler 名の一覧は持たない (onsecuritypolicyviolation= 等も検出する)。
if gr "inline event handler (引用符あり)" -Ei "[[:space:]/\"']on[a-z]+$HW=$HW[\"']" "$HTML_FLAT" > /dev/null \
  || gr "inline event handler (引用符なし)" -Ei "<[a-z][^[:space:]/>]*$HS+($H_ATTR)*on[a-z]+$HW=" "$HTML_FLAT" > /dev/null; then
  fail "inline event handler (on*=) found in official examples"
fi

# 8. ネイティブ要素の div 再実装が存在しない (単一・二重引用符・引用符なし)
#    role は空白区切りの token list なので、いずれかの token が button なら違反
#    (role="button link" / role='presentation button')。引用符なしの値は空白を含められないため
#    空白か > で終わる button だけ (role=buttons は対象外)。
#    大小文字は区別しない (<DIV ROLE=BUTTON>)。タグは正規化コピーで複数行も検査する。
#    role は属性 walker で属性名として到達するため、data-role="button" や title 内の
#    role=button は対象外。
if gr "role=button" -Ei "<(div|span)$HS+($H_ATTR)*role$HW=$HW(\"([^\"]*[[:space:]])?button([[:space:]][^\"]*)?\"|'([^']*[[:space:]])?button([[:space:]][^']*)?'|button([[:space:]>]|\$))" "$HTML_FLAT" > /dev/null; then
  fail 'role="button" reimplementation found in official examples'
fi

# 8b. ネスト文書は official examples に置かない (srcdoc や data: の文書は中身を確実には検査できない)
#    (a) srcdoc 属性: どの要素でも、開始タグの属性名の位置にあれば違反 (値あり・引用符なし・値なし)。
#        data-srcdoc= や title="srcdoc=y" のような属性名でない出現は対象外。
#    (b) <iframe> / <frame> / <object> / <embed> の src / data の先頭が data: (引用符内の先頭の空白は許可)。
#        他の要素の data: (<img src="data:image/svg+xml,…"> / <link rel=icon href="data:,">) は許可。
if gr "srcdoc" -Ei "<[a-z][^[:space:]/>]*$HS+($H_ATTR)*srcdoc([[:space:]/>=]|\$)" "$HTML_FLAT" > /dev/null; then
  fail "srcdoc attribute found in official examples"
fi

if gr "data: URL の文書" -Ei "<(iframe|frame|object|embed)$HS+($H_ATTR)*(src|data)$HW=$HW[\"']?$HW$H_DATA" "$HTML_FLAT" > /dev/null; then
  fail "data: URL document found in official examples"
fi

# 8b'. <link> の data: stylesheet は official examples に置かない (内容を検査できない)。
#    rel の値が stylesheet を空白区切りの token として含み (引用符あり・なし、大小文字は無視)、href の先頭が
#    data: (引用符内の先頭の空白は許可) の <link>。属性の順序はどちらでもよく、どちらも属性 walker で辿る。
#    <link rel=icon href="data:,"> や rel=stylesheetx は許可。
H_REL_Q="(\"([^\"]*[[:space:]])?stylesheet([[:space:]][^\"]*)?\"|'([^']*[[:space:]])?stylesheet([[:space:]][^']*)?')"
H_LINK_REL_A="rel$HW=$HW($H_REL_Q$HS*|stylesheet[[:space:]]+)"
H_LINK_REL_B="rel$HW=$HW($H_REL_Q|stylesheet([[:space:]>]|\$))"
H_LINK_HREF_A="href$HW=$HW[\"']?$HW$H_DATA"
H_LINK_HREF_B="href$HW=$HW(\"$HW$H_DATA[^\"]*\"$HS*|'$HW$H_DATA[^']*'$HS*|$H_DATA[^[:space:]>]*[[:space:]]+)"
if gr "data: URL の stylesheet (rel が先)" -Ei "<link$HS+($H_ATTR)*$H_LINK_REL_A($H_ATTR)*$H_LINK_HREF_A" "$HTML_FLAT" > /dev/null \
  || gr "data: URL の stylesheet (href が先)" -Ei "<link$HS+($H_ATTR)*$H_LINK_HREF_B($H_ATTR)*$H_LINK_REL_B" "$HTML_FLAT" > /dev/null; then
  fail "data: URL stylesheet found in official examples"
fi

# 8c. XML として解釈される文書型は official examples に置かない。名前空間の接頭辞・実体・処理命令が
#    あり、ここの grep では確実に検査できない (<svg:script> や外部実体など)。.html に埋め込んだ
#    インライン <svg> は許可し、通常どおり検査する。他の拡張子 (.md .txt .png .json 等) は対象外。
#    examples/ skills/ だけでなくリポジトリ全体が対象 (例: examples の <iframe src="../docs/x.svg"> が読む docs/ の svg)。
# 探索は scan_set (CSS・HTML と同じ): 名前が .svg 等のリンクも、リンク先を読むため対象にする。
scan_set "検査できない文書型の探索" "examples skills" \
  -iname '*.svg' -o -iname '*.svgz' -o -iname '*.xhtml' -o -iname '*.xht' \
  -o -iname '*.xml' -o -iname '*.xsl' -o -iname '*.xslt'
if [ -s "$SCAN_LIST" ]; then
  IFS= read -r UNVERIFIABLE_PATH < "$SCAN_LIST"
  fail "unverifiable document type found in official examples: $UNVERIFIABLE_PATH"
fi

# 9. src/50-forms.css の text-field :where() リストは重複箇所で同一内容に保つ
#    (2箇所更新ルール。更新漏れはここで検出する。仕様は同ファイルのコメント参照)
if ! awk '/^[[:space:]]*:where\(/{n++;capture=1;buf="";next} /^[[:space:]]*\)/{if(capture){capture=0;if(n==1){first=buf}else if(buf!=first){exit 1}};next} capture{buf=buf $0 "\n"} END{if(n<2){exit 1}}' src/50-forms.css; then
  fail "src/50-forms.css の :where() リストが重複箇所で不一致です (全箇所を同一に更新してください)"
fi

echo "VERIFY OK — executable supply-chain attack surface は検出されませんでした"
