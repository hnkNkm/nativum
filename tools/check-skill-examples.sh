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
# 「違反なし」「対象なし」とみなさず、違反とは別の内部エラーメッセージで fail にする (fail closed)。
set -eu

cd "$(dirname "$0")/.."

fail() {
  echo "EXAMPLES FAIL: $1" >&2
  exit 1
}

# 一時ディレクトリ (検査ツールの stderr と、パイプの代わりに使う中間ファイルの置き場)。
TMPDIR_CHECK="$(mktemp -d)"
trap 'rm -r "$TMPDIR_CHECK"' EXIT HUP INT TERM

# 以下の tool_error / gr / find_run は tools/verify.sh の同名ヘルパーと同じ内容 (同期して保つこと)。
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

SRC_DIR="src"
SKILL_DIR="skills/nativum-ui"

# src/ の実在クラス・トークン一覧 (クラスは .nv- で始まるもののみ)。
# 抽出結果が 0 件 (grep が 1) でも一覧が空になるだけで、エラーは gr がその場で fail にする。
# sed / sort は単独のコマンドとして実行する (失敗すれば set -e で止まる)。
SRC_CLASSES="$TMPDIR_CHECK/src-classes.txt"
SRC_TOKENS="$TMPDIR_CHECK/src-tokens.txt"
gr "src/ のクラス抽出" -hoE '\.nv-[a-z0-9-]+' "$SRC_DIR"/*.css > "$TMPDIR_CHECK/src-classes.raw" || true
sed 's/^\.//' "$TMPDIR_CHECK/src-classes.raw" > "$TMPDIR_CHECK/src-classes.stripped"
sort -u "$TMPDIR_CHECK/src-classes.stripped" > "$SRC_CLASSES"
gr "src/ のトークン抽出" -hoE -- '--nv-[a-z0-9-]+' "$SRC_DIR"/*.css > "$TMPDIR_CHECK/src-tokens.raw" || true
sort -u "$TMPDIR_CHECK/src-tokens.raw" > "$SRC_TOKENS"

# examples/ 直下に *.html が 1 件以上あること (glob のみ。外部コマンドを使わない)
HAVE_EXAMPLE_HTML=0
for f in "$SKILL_DIR"/examples/*.html; do
  if [ -e "$f" ]; then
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

# 検査対象ファイル: examples/*.html と references/**/*.md (一覧は $FIND_OUT、1 行 1 ファイル)
find_run "検査対象ファイルの探索" "$SKILL_DIR/examples" "$SKILL_DIR/references" \( -name '*.html' -o -name '*.md' \)
if [ ! -s "$FIND_OUT" ]; then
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
done < "$FIND_OUT"

echo "EXAMPLES OK — skill の examples / references のクラス・トークンは src/ と整合しています"
