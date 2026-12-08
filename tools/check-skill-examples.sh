#!/usr/bin/env sh
# Nativum skill example check — Skillが src/ の実在APIのみ参照しているかを検査
#
# Agent Skill と CSS 実装の乖離 (stale reference) を CI で検出するための検査。
# 対象:
#   - skills/nativum-ui/examples/*.html         の class="..." / class='...' と var(--nv-...)
#   - skills/nativum-ui/references/**/*.md      のコード例の class="..." / class='...' と var(--nv-...)
#   - skills/nativum-ui/examples/popover.html   の存在 (file-set。日英バイト一致は要求しない)
# 非対象 (誤検出を避けるため):
#   - md 内の散文 (anti-pattern 記述が「存在しないクラス」を禁止例として
#     言及することを許容する。class 属性構文のみを検査するため、
#     散文の言及はマッチしない)
#   - コマンド・属性・説明の意味論 (実ブラウザでの動作確認と手動レビューで担保)
#   - 公式 examples/ と skill examples/ のバイト一致
#
# POSIX shell + 標準Unix toolのみ。
#
# 検査に使う grep / find 自体のエラー (読めないファイル・ディレクトリ等) は
# 「違反なし」「対象なし」とみなさず、違反とは別の内部エラーメッセージで fail にする (fail closed)。fail を通らない他のコマンドの失敗と、
# シグナルによる中断も、メッセージなしで終わらせず内部エラーとして報告する (下の共有ブロック)。
#
# ファイル名とシンボリックリンク: src/ と 2 つのディレクトリ (examples/ と references/) の下の全てのエントリ (ファイル・ディレクトリ・リンク。find と同じくリンクは辿らない) の
# 名前と、シンボリックリンクが 1 つも無いこと (リンク先が何であっても違反。リンク先はリポジトリの内容ではなく、ゲートを走らせる環境が決めるため) は、
# src/ も一覧も読む前に検査する (下記。tools/verify.sh と同じ定義と規則)。名前が合っても通常ファイルでないもの (x.md というディレクトリ・FIFO) は検査対象から外す。
set -eu

# ロケール: 検査は全てバイト単位で行う。呼び出し元のロケールに任せると、macOS (BSD) の grep は UTF-8 ロケールで不正な UTF-8 のバイト列を含む行を黙って
# 読み飛ばし (違反を見逃す)、tr は "Illegal byte sequence" で失敗する。そこで C ロケールに固定して export する (LC_ALL は LANG と他の LC_* に優先し、
# 子プロセス (find 等) にも渡る)。正規表現は ASCII のリテラルと [a-z] 等の範囲・[:space:] 等のクラスだけを使い、非 ASCII のリテラルは使わない。
LC_ALL=C
export LC_ALL

cd "$(dirname "$0")/.."

# このスクリプトの失敗メッセージの接頭辞 (下の共有ブロックが使う。tools/verify.sh と違うのはこの 1 行だけ)。
GATE_PREFIX=EXAMPLES

# ---- ここから共有ブロック (fail・終了処理・シグナル・一時ディレクトリの作成。tools/verify.sh と同じ内容。同期して保つこと) ----
# メッセージは printf で出す。echo はシェルによって (dash・macOS の /bin/sh) バックスラッシュのエスケープを解釈し、
# ファイル名に含まれる \t や \\ が別の文字に変わって、報告するパスが実際の名前と違ってしまう。
# GATE_FAILED は、fail が (または下の gate_signal が) 既にメッセージを出したことを終了処理に伝える。
GATE_FAILED=0
fail() {
  GATE_FAILED=1
  printf '%s\n' "$GATE_PREFIX FAIL: $1" >&2
  exit 1
}

# 終了処理 (EXIT)。終了状態が 0 でなく、fail も gate_signal も出していないのは、fail を通らないコマンド (cp・cat・sed・sort・mktemp・build.sh の起動・リダイレクト等) が
# set -e でスクリプトを止めたということなので、メッセージなしで終わらせず内部エラーとして報告する (終了状態は変わらない)。成功 (0) のときと、メッセージを出した後は何も出さない。
# 一時ディレクトリは rm -rf で消す (既に無くてもエラーを出さない)。
TMPDIR_CHECK=""
gate_exit() {
  _gx_st=$?
  if [ "$_gx_st" -ne 0 ] && [ "$GATE_FAILED" -eq 0 ]; then
    printf '%s\n' "$GATE_PREFIX FAIL: 内部エラー: 検査の途中でコマンドが失敗し、終了状態 $_gx_st で終了しました (違反の有無を判定できません)" >&2
  fi
  if [ -n "$TMPDIR_CHECK" ]; then
    rm -rf "$TMPDIR_CHECK" || :
  fi
}

# シグナル (HUP INT TERM): 以降の検査を続けず、中断を内部エラーとして報告して終了する (終了状態は 128 + シグナル番号。一時ディレクトリは上の EXIT が消す)。
# trap の処理は実行中の外部コマンドが終わってから走る。受けたシグナルは以降無視し、メッセージが 2 回出ないようにする。
gate_signal() { # $1 = シグナル名, $2 = 終了状態
  trap '' HUP INT TERM
  GATE_FAILED=1
  printf '%s\n' "$GATE_PREFIX FAIL: 内部エラー: SIG$1 を受けて中断されました (interrupted。検査は完了していません)" >&2
  exit "$2"
}
trap gate_exit EXIT
trap 'gate_signal HUP 129' HUP
trap 'gate_signal INT 130' INT
trap 'gate_signal TERM 143' TERM

# 一時ディレクトリ (検査ツールの stderr と、パイプの代わりに使う中間ファイルなどの置き場)。
TMPDIR_CHECK="$(mktemp -d)" || fail "内部エラー: 一時ディレクトリを作れません (mktemp が失敗しました)"
# ---- 共有ブロックここまで ----

# 以下の tool_error / gr / find_run / find_any と、ファイル名の検査の部品 (NAME_NL から nl_check まで) と、その後の symlink_check と、上の共有ブロック (fail から TMPDIR_CHECK の作成まで) は
# tools/verify.sh の同名の定義と同じ内容 (同期して保つこと。共有ブロックは GATE_PREFIX の行だけが違う)。
# 検査ツール自体の失敗は「違反なし」と区別する。
#   grep の終了状態: 0 = 一致あり、1 = 一致なし、2 以上 = エラー。エラーを一致なしと同一視すると
#   検査が黙って無効になるため、エラーは常に違反メッセージとは別の内部エラーとして fail にする。
#   POSIX sh には pipefail が無いので、パイプの前段は中間ファイル ($TMPDIR_CHECK) へ出力して
#   終了状態を個別に見る。fail は exit するため、gr / find_run はパイプや $( ) の中では使わない。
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

# 検査できないファイル名 (tools/verify.sh と同じ定義。検査するのは $SRC_DIR と $SKILL_DIR/examples と $SKILL_DIR/references の下の全てのエントリ)。
# このスクリプトの一覧は 1 行 1 パスのファイルで、read -r で 1 行ずつ読み、パスは常にクォートして grep へ渡すので、空白・glob 文字・" ・ \ ・ : を
# 含む名前でも別のファイルにはならない。扱えないのは、改行を含む名前 (一覧の 1 行が 2 つの別のパスに割れ、読めずに内部エラーになるか、
# 両方が実在すれば黙って飛ばす) と、メッセージに出すパスの制御文字・バックスラッシュ (dash の echo が書き換える) だけである。それ以外の
# * ? [ " \ : 先頭の - まで弾くのは、「検査できるファイル名」の定義を tools/verify.sh (ゲートでは先に走り、同じ名前を弾く) と 1 つに保つため。
# 空白・他の ASCII 制御文字・改行・* ? [ " \ : と、先頭の - が対象で、制御文字は ? で表す。
# UNSAFE_NAME_RE は grep -E の式。制御文字はロケールに依らないよう、文字クラスではなく実際のバイトで並べる (改行は 1 行に入らないので除く)。
NAME_NL='
'
NAME_CTRL="$(printf '\001\002\003\004\005\006\007\010\011\013\014\015\016\017\020\021\022\023\024\025\026\027\030\031\032\033\034\035\036\037\177')"
UNSAFE_NAME_RE="[$NAME_CTRL *?[\"\\\\:]|^-"
NAME_BAD="$TMPDIR_CHECK/name-bad.txt"
NAME_FIRST="$TMPDIR_CHECK/name-first.txt"
NAME_SHOWN="$TMPDIR_CHECK/name-shown.txt"

# unverifiable_name_fail <ファイル>: ファイルの内容 (検査できないパス 1 件。改行を含むパスは複数行) を違反として報告する。
# 制御文字と改行は ? で表すので、メッセージは 1 行になる。
unverifiable_name_fail() {
  _un_st=0
  LC_ALL=C tr "$NAME_CTRL$NAME_NL" '[?*]' < "$1" > "$NAME_SHOWN" 2> "$TMPDIR_CHECK/tool.err" || _un_st=$?
  if [ "$_un_st" -ne 0 ]; then
    tool_error "検査できないファイル名の表示" tr "$_un_st" "$TMPDIR_CHECK/tool.err"
  fi
  echo >> "$NAME_SHOWN"
  IFS= read -r _un_p < "$NAME_SHOWN"
  _un_p="${_un_p%?}"
  fail "unverifiable file name found: ${_un_p#./}"
}

# names_check <検査名> <一覧ファイル>: 一覧 (1 行 1 パス) に検査できない名前があれば、最初の 1 件で fail にする。
names_check() {
  if gr "$1 (検査できないファイル名)" -aE "$UNSAFE_NAME_RE" "$2" > "$NAME_BAD"; then
    IFS= read -r _nc_p < "$NAME_BAD"
    printf '%s\n' "$_nc_p" > "$NAME_FIRST"
    unverifiable_name_fail "$NAME_FIRST"
  fi
}

# nl_check <検査名> <find の引数...>: 一覧を作る探索と同じ引数 (ルート・prune・リンクの扱い) に -path "*改行*" を足して find を実行し、
# 改行を含むパスが 1 件でもあれば fail にする。行単位の一覧には改行を含む名前を表せない。
nl_check() {
  if find_any "$@"; then
    unverifiable_name_fail "$FIND_OUT"
  fi
}

# symlink_check <検査名> <find の引数...>: find の引数 (ルート。ルートの下の一部を除くときは `. \( -path ./.git \) -prune -o` のように式を前に付ける) の下に
# シンボリックリンクが 1 つでもあれば fail にする。リンク先が何であっても (通常ファイルでも) 違反である: git はリンク先のパスの文字列だけを保存し、リンク先は
# ゲートを走らせる環境が決める (リポジトリの外のファイル・ディレクトリ、.git の中、リンク切れ、環境ごとに違う /etc/hosts 等) ので、リポジトリの内容として検査できない。
# 列挙はリンクを辿らない (find -type l -print。ルート自身がリンクでも出る) ので、ループや FIFO でも find は止まらない。複数あれば LC_ALL=C sort の最初の 1 件を報告する
# (find の列挙順は実装で違う)。メッセージは 1 つ (unverifiable symlink found: <パス>。先頭の ./ は外す)。
# 報告するパスの名前は検査済みでなければならない: 呼び出す前に、同じルートの全てのエントリの名前を (リンクを辿らずに) 検査すること。
SYMLINK_LIST="$TMPDIR_CHECK/symlink-list.txt"
symlink_check() {
  _sy_name="$1"
  shift
  find_run "$_sy_name (シンボリックリンクの列挙)" "$@" -type l -print
  _sy_st=0
  LC_ALL=C sort "$FIND_OUT" > "$SYMLINK_LIST" 2> "$TMPDIR_CHECK/tool.err" || _sy_st=$?
  if [ "$_sy_st" -ne 0 ]; then
    tool_error "$_sy_name (シンボリックリンクの整列)" sort "$_sy_st" "$TMPDIR_CHECK/tool.err"
  fi
  _sy_p=""
  IFS= read -r _sy_p < "$SYMLINK_LIST" || :
  if [ -n "$_sy_p" ]; then
    fail "unverifiable symlink found: ${_sy_p#./}"
  fi
}

SRC_DIR="src"
SKILL_DIR="skills/nativum-ui"

# ファイル名とシンボリックリンクの検査: src/ と 2 つのディレクトリの下の全てのエントリ (種類を問わない。リンクは辿らない。一覧には入らない
# ディレクトリ・リンク・他の拡張子のファイルも含む) の名前を検査し (改行は find 自身で見つけ、他は出力に names_check をかける)、次にリンクが 1 つも無いことを
# 検査する。src/ の読み取りも、一覧を作る探索も、これより後。
# examples/ が無いときは (examples がリンクのときは除く。それは下の symlink_check の違反)、find の失敗 (内部エラー) ではなく、従来どおり HTML が無いという違反として報告する。
if [ ! -d "$SKILL_DIR/examples" ] && [ ! -L "$SKILL_DIR/examples" ]; then
  fail "skill example HTML が見つかりません: $SKILL_DIR/examples"
fi
nl_check "ファイル名の検査 (改行を含む名前)" "$SRC_DIR" "$SKILL_DIR/examples" "$SKILL_DIR/references" -path "*$NAME_NL*"
find_run "ファイル名の検査" "$SRC_DIR" "$SKILL_DIR/examples" "$SKILL_DIR/references"
names_check "ファイル名の検査" "$FIND_OUT"
symlink_check "シンボリックリンクの検査" "$SRC_DIR" "$SKILL_DIR/examples" "$SKILL_DIR/references"

# src/ の実在クラス・トークン一覧 (クラスは .nv- で始まるもののみ)。
# 抽出結果が 0 件 (grep が 1) でも一覧が空になるだけで、エラーは gr がその場で fail にする。
# sed / sort は単独のコマンドとして実行する (失敗すれば set -e で止まり、終了処理が内部エラーとして報告する)。
# 読むのは通常ファイルの src/*.css だけ (x.css というディレクトリ・FIFO は grep が読めない)。
SRC_CLASSES="$TMPDIR_CHECK/src-classes.txt"
SRC_TOKENS="$TMPDIR_CHECK/src-tokens.txt"
set --
for f in "$SRC_DIR"/*.css; do
  if [ -f "$f" ]; then
    set -- "$@" "$f"
  fi
done
if [ "$#" -eq 0 ]; then
  fail "$SRC_DIR/ に *.css が見つかりません"
fi
gr "src/ のクラス抽出" -hoE '\.nv-[a-z0-9-]+' "$@" > "$TMPDIR_CHECK/src-classes.raw" || true
sed 's/^\.//' "$TMPDIR_CHECK/src-classes.raw" > "$TMPDIR_CHECK/src-classes.stripped"
sort -u "$TMPDIR_CHECK/src-classes.stripped" > "$SRC_CLASSES"
gr "src/ のトークン抽出" -hoE -- '--nv-[a-z0-9-]+' "$@" > "$TMPDIR_CHECK/src-tokens.raw" || true
sort -u "$TMPDIR_CHECK/src-tokens.raw" > "$SRC_TOKENS"

# examples/ 直下に *.html (通常ファイル) が 1 件以上あること (glob のみ。外部コマンドを使わない)
HAVE_EXAMPLE_HTML=0
for f in "$SKILL_DIR"/examples/*.html; do
  if [ -f "$f" ]; then
    HAVE_EXAMPLE_HTML=1
    break
  fi
done
if [ "$HAVE_EXAMPLE_HTML" -eq 0 ]; then
  fail "skill example HTML が見つかりません: $SKILL_DIR/examples"
fi

if [ ! -f "$SKILL_DIR/examples/popover.html" ]; then
  fail "skill examples に popover.html がありません"
fi

# 検査対象ファイル: examples/*.html と references/**/*.md (一覧は $EXAMPLE_FILES、1 行 1 ファイル)。
# 名前が合っても通常ファイルでないもの (x.md というディレクトリ・FIFO) は読めないので外す。リンクは上の symlink_check が既に弾いている。
find_run "検査対象ファイルの探索" "$SKILL_DIR/examples" "$SKILL_DIR/references" \( -name '*.html' -o -name '*.md' \)
EXAMPLE_FILES="$TMPDIR_CHECK/example-files.txt"
: > "$EXAMPLE_FILES"
while IFS= read -r f; do
  if [ -f "$f" ]; then
    printf '%s\n' "$f" >> "$EXAMPLE_FILES"
  fi
done < "$FIND_OUT"
if [ ! -s "$EXAMPLE_FILES" ]; then
  fail "検査対象ファイルが見つかりません"
fi

CLASS_ATTRS="$TMPDIR_CHECK/class-attrs.txt"
CLASS_RAW="$TMPDIR_CHECK/class-names.raw"
CLASS_NAMES="$TMPDIR_CHECK/class-names.txt"
TOKEN_VARS="$TMPDIR_CHECK/token-vars.txt"
TOKEN_RAW="$TMPDIR_CHECK/token-names.raw"
TOKEN_NAMES="$TMPDIR_CHECK/token-names.txt"

while IFS= read -r f; do
  # class="..." と class='...' の両方から nv- クラスを抽出 (散文の nv-* は対象外)。
  # 一致なし (grep が 1) は正常 (クラスを持たないファイル)。
  gr "class 属性の抽出 (\"...\"): $f" -hoE 'class="[^"]+"' "$f" > "$CLASS_ATTRS" || true
  gr "class 属性の抽出 ('...'): $f" -hoE "class='[^']+'" "$f" >> "$CLASS_ATTRS" || true
  gr "class 名の抽出: $f" -oE 'nv-[a-z0-9-]+' "$CLASS_ATTRS" > "$CLASS_RAW" || true
  sort -u "$CLASS_RAW" > "$CLASS_NAMES"
  while IFS= read -r cls; do
    if ! gr "class の実在確認: $cls" -qx -- "$cls" "$SRC_CLASSES"; then
      fail "$f が存在しないクラスを参照しています: $cls"
    fi
  done < "$CLASS_NAMES"

  # var() からトークンを抽出
  gr "var() の抽出: $f" -hoE 'var\(--nv-[a-z0-9-]+\)' "$f" > "$TOKEN_VARS" || true
  gr "トークン名の抽出: $f" -oE -- '--nv-[a-z0-9-]+' "$TOKEN_VARS" > "$TOKEN_RAW" || true
  sort -u "$TOKEN_RAW" > "$TOKEN_NAMES"
  while IFS= read -r tok; do
    if ! gr "トークンの実在確認: $tok" -qx -- "$tok" "$SRC_TOKENS"; then
      fail "$f が存在しないトークンを参照しています: $tok"
    fi
  done < "$TOKEN_NAMES"
done < "$EXAMPLE_FILES"

echo "EXAMPLES OK — skill の examples / references のクラス・トークンは src/ と整合しています"
