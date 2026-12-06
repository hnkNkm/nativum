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
# HTML 検査は examples/ と skills/ の *.html のみ。docs/ の markdown は対象外。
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

# 1. Nativum Core は HTML+CSS only — JS/TS runtime file が存在しない
#    (.git / .direnv / .opencode は Core の成果物ではないため除外)
#    -iname で拡張子の大小文字を無視し、mjs/cjs/mts/cts も含める
if find_any "JS/TS runtime file" . \( -path ./.git -o -path ./.direnv -o -path ./.opencode \) -prune -o \
    -type f \( \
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

# 7. remote / 実行可能 markup が存在しない (HTML — examples/ と skills/ の全HTML)
#    docs/ は走査しない。相対・同一文書の form action ("#", "/login") は許可。
#    通常の <a href="https://..."> はランタイム資源とはみなさない。
#    正規表現は POSIX ERE のみを使用する (\b や \s は使わない)
#    属性値は引用符あり ("..." / '...') でも引用符なし (href=https://... のような
#    HTML として有効な書き方) でも検査する。
#    タグ名・属性名は大小文字を区別しないため、HTML の grep は全て -i を付ける。
#    タグは複数行に分けて書けるため、検査前に各ファイルを 1 行へ正規化する (下記)。
#    タグ内の属性は [^>]* ではなく、属性を 1 つずつ辿る共通 walker (下記 H_*) で
#    到達する。引用符あり値の中の > (alt="a>b") や、属性区切りの / (<img/src=...>)、
#    値の直後に区切りなしで続く属性 (alt="x"src=...) があっても取りこぼさない。
# find_run が $FIND_OUT に出力した一覧を使う ($( ) の中では fail が効かないため helper は外で呼ぶ)。
# 一覧は引き続き未クォートで反復する (ファイル名に空白を含めない前提)。
find_run "HTML 検査対象の探索" examples skills -type f -iname '*.html'
if [ ! -s "$FIND_OUT" ]; then
  fail "official example HTML が見つかりません"
fi
HTML_FILES="$(cat "$FIND_OUT")"

# 検査用の正規化コピー: ファイルごとに CR/LF/TAB を空白へ置き換えて 1 行にする。
#   これでタグが複数行に分かれていても 1 つの正規表現が全体にマッチする。
#   ファイルごとに 1 行 (echo で改行を足す) とし、別ファイルのタグ同士は連結しない。
#   以降の HTML 検査は $HTML_FILES ではなくこの $HTML_FLAT を対象にする。
HTML_FLAT="$TMPDIR_CHECK/html-flat.txt"
: > "$HTML_FLAT"
for f in $HTML_FILES; do
  tr '\r\n\t' '   ' < "$f" >> "$HTML_FLAT"
  echo >> "$HTML_FLAT"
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

# URL の先頭形: remote は http(s)://、protocol-relative は // (大小文字は grep -i が無視する)
H_URL_R='https?://'
H_URL_P='//'

# ランタイム資源属性は要素名で絞らず、どの開始タグでも検査する (<track src> / <a ping> /
# <body background> / SVG <image href> のような固定リスト外の要素も見逃さない)。
#   単一 URL 属性: src data poster action formaction background
#     値の先頭 (引用符の内側の空白は許可。ブラウザは先頭の空白を除去する) に URL があれば違反。
#   srcset / imagesrcset: 「候補」の先頭 = 値の先頭、またはカンマの直後 (空白は任意) が URL なら違反。
#     URL 内のカンマ (data:...;base64,//8A や ?a=1,//x) は候補の区切りではない。
#     そこで区切りは「カンマ+空白」か「空白で区切られた descriptor (1x / 100w) の直後のカンマ」
#     (srcset="a.png 1x,//host/x.png 2x") に限る。引用符なし値は空白を含められず 1 つの URL なので
#     先頭だけを見る。引用符あり値は閉じ引用符を越えないよう "[^"]*" / '[^']*' の中で探す。
#   ping: 空白区切りの各 token の先頭が URL なら違反 (ping="/local //host/p")。
# 値の途中に現れる http(s):// や // (クエリ文字列・data: URI) は URL の先頭ではないので対象外。
res_any_re() {
  _u="$1"
  _first="[\"']?$HW$_u"
  _cand_d="\"[^\"]*(,[[:space:]]+|[[:space:]][^[:space:],\"]*,)$HW$_u"
  _cand_s="'[^']*(,[[:space:]]+|[[:space:]][^[:space:],']*,)$HW$_u"
  _ping_d="\"[^\"]*[[:space:]]$_u"
  _ping_s="'[^']*[[:space:]]$_u"
  printf '%s' "<[a-z][^[:space:]/>]*$HS+($H_ATTR)*((src|data|poster|action|formaction|background)$HW=$HW$_first|(srcset|imagesrcset)$HW=$HW($_first|$_cand_d|$_cand_s)|ping$HW=$HW($_first|$_ping_d|$_ping_s))"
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

if gr "リソース属性 (http(s)://)" -Ei "$(res_any_re "$H_URL_R")" "$HTML_FLAT" > /dev/null \
  || nav_remote "href / xlink:href (http(s)://)" "$H_URL_R"; then
  fail "remote resource attribute found in official examples"
fi

if gr "リソース属性 (//)" -Ei "$(res_any_re "$H_URL_P")" "$HTML_FLAT" > /dev/null \
  || nav_remote "href / xlink:href (//)" "$H_URL_P"; then
  fail "protocol-relative resource attribute found in official examples"
fi

# <meta content> (content は meta 専用の属性。他の要素では検査しない)
#   (a) 値の中のどこかに http(s)://: 引用符あり (閉じ引用符まで) と、引用符なし (空白か > まで) の両方。
#       どの <meta> にも適用する。
#   (b) meta refresh の protocol-relative な遷移先: http-equiv の値がちょうど refresh
#       (引用符あり・なし、大小文字は無視) の <meta> だけに適用する。http-equiv と content は
#       どちらの順序でもよく、どちらも属性 walker で辿る。content の値の先頭が refresh 形式
#       (秒数 + 区切り [; , 空白] + 任意の url= + 任意の引用符) で、その直後が //。
#       http-equiv=refresh を持たない <meta> の content="2024 // roadmap" のような通常の文章は
#       対象にしない (data-http-equiv や http-equiv="refreshing" も refresh ではない)。
#   H_META_REF_A: http-equiv が content より前。H_META_REF_B: content が前で、値を最後まで読み飛ばして
#   から walker で http-equiv へ進む (値が引用符あり / 引用符なしかで終わり方が違うので 3 通り)。
H_META="<meta$HS+($H_ATTR)*content$HW=$HW"
H_REFV="[0-9.]+[[:space:];,]+(url$HW=$HW)?[\"']?$HW//"
H_HEQ_A="http-equiv$HW=$HW(\"refresh\"|'refresh'|refresh[[:space:]])$HS*"
H_HEQ_B="http-equiv$HW=$HW(\"refresh\"|'refresh'|refresh([[:space:]>]|\$))"
H_META_REF_A="<meta$HS+($H_ATTR)*$H_HEQ_A($H_ATTR)*content$HW=$HW[\"']?$HW$H_REFV"
H_META_REF_B="$H_META(\"$HW$H_REFV[^\"]*\"$HS*|'$HW$H_REFV[^']*'$HS*|$HW$H_REFV[^[:space:]>]*[[:space:]]+)($H_ATTR)*$H_HEQ_B"
if gr "meta content (http(s)://)" -Ei "$H_META(\"[^\"]*|'[^']*|[^[:space:]>]*)https?://" "$HTML_FLAT" > /dev/null \
  || gr "meta refresh (http-equiv が先)" -Ei "$H_META_REF_A" "$HTML_FLAT" > /dev/null \
  || gr "meta refresh (content が先)" -Ei "$H_META_REF_B" "$HTML_FLAT" > /dev/null; then
  fail "remote URL found in meta content of official examples"
fi

# inline style 内の url(https://...) / url(//...)
# 値は引用符あり (閉じ引用符まで) でも引用符なし (空白か > まで) でもよい
if gr "inline style の remote url()" -Ei 'style[[:space:]]*=[[:space:]]*(["'"'"'][^"'"'"']*|[^[:space:]>]*)url\([[:space:]]*["'"'"']?https?://' "$HTML_FLAT" > /dev/null; then
  fail "remote url() found in inline style of official examples"
fi

if gr "inline style の protocol-relative url()" -Ei 'style[[:space:]]*=[[:space:]]*(["'"'"'][^"'"'"']*|[^[:space:]>]*)url\([[:space:]]*["'"'"']?//' "$HTML_FLAT" > /dev/null; then
  fail "protocol-relative url() found in inline style of official examples"
fi

if gr "<script" -Ei '<script' "$HTML_FLAT" > /dev/null; then
  fail "<script> found in official examples"
fi

if gr "<style" -Ei '<style' "$HTML_FLAT" > /dev/null; then
  fail "<style> found in official examples"
fi

if gr "javascript:" -Ei 'javascript:' "$HTML_FLAT" > /dev/null; then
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

# 9. src/50-forms.css の text-field :where() リストは重複箇所で同一内容に保つ
#    (2箇所更新ルール。更新漏れはここで検出する。仕様は同ファイルのコメント参照)
if ! awk '/^[[:space:]]*:where\(/{n++;capture=1;buf="";next} /^[[:space:]]*\)/{if(capture){capture=0;if(n==1){first=buf}else if(buf!=first){exit 1}};next} capture{buf=buf $0 "\n"} END{if(n<2){exit 1}}' src/50-forms.css; then
  fail "src/50-forms.css の :where() リストが重複箇所で不一致です (全箇所を同一に更新してください)"
fi

echo "VERIFY OK — executable supply-chain attack surface は検出されませんでした"
