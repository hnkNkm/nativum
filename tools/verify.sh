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
# JS 探索・node_modules・lockfile の探索は .git / .direnv / .opencode を prune する (PRUNE_EXPR。.opencode は agent 実行環境)。
# ただし GitHub Actions (環境変数 GITHUB_ACTIONS=true) では厳格モードになり .git だけを prune する (下記)。
# HTML (*.html *.htm *.shtml)・CSS (*.css)・XML として解釈される文書型 (svg 等) の検査は、公式ルート
# (HTML・XML は examples/ skills/、CSS は src/ examples/ skills/。リンクは無い: 下記 symlink_check) と、リポジトリ全体
# (JS 探索と同じ prune。リンクは辿らない) の和集合を対象にする (下記 scan_set)。markdown (*.md *.markdown) は、コード
# (fenced code・inline code span) を空白にしたコピーを同じ HTML の検査にかける (下記 7b の MD_AWK / md_set)。
# 拡張子がそれ以外のファイルは先頭を見て markup か判定し、HTML として検査する / 検査できない文書型として
# fail にする (下記 sniff_list / sniff_classify)。HTML・CSS の対象は NUL バイトを含んではならない (nul_check)。
#
# 検査の対象にするファイルの一覧は、何かを読む前に 0 で全て作る。その前に、木全体のエントリ (ファイル・ディレクトリ・リンク。リンク切れも) の名前を
# 検査する (下記 tree_names_check)。空白・制御文字・glob 文字等を含む名前は一覧を未クォートで反復できず、別のファイルを検査したり黙って落としたり
# するので、検査できない名前として fail にする (下記 UNSAFE_NAME_RE)。
# 検査する木にシンボリックリンクがあってはならない: 公式ルート (src examples skills) の下は、リンク先が何であっても (通常ファイルでも) fail にする (下記 symlink_check)。
# 厳格モードは木全体 (.git を除く) を同じ規則で検査する。ローカルモードで git の作業ツリーなら、索引のパス (追跡対象とステージ済み) がディスク上でリンクなら fail にする
# (下記 index_symlink_check。公式ルートの外の未追跡のリンクは見ない)。git はリンク先のパスの文字列しか保存せず、リンク先はゲートを走らせる環境が決める
# (リポジトリの外のファイル・ディレクトリ、.git の中、リンク切れ、環境ごとに違うファイル) ので、リンク先はリポジトリの内容として検査できない。
# 公式ルートの下にリンクが無いので、ルートを find -L で辿っても辿るリンクは無く、循環せず、BSD と GNU の find が同じ結果になる (find のメッセージは解釈しない)。
# 同じ理由 (検査した内容と git が配る内容を一致させる) で、.gitmodules という名前のエントリ (submodule。actions/checkout は取得しない) と、.gitattributes という名前のエントリ
# (working-tree-encoding・export-subst・filter 等で、作業ツリーや git archive のバイトが blob と違う) も fail にする (下記 forbidden_entry_check。ローカルの作業ツリーでは索引の gitlink も)。
# ローカルモードの git の状態 (作業ツリー・作業ツリーの外・git の失敗) は GIT_STATE で 1 回だけ決める。リポジトリの中で git が失敗したとき、
# または git コマンドが無いときは「作業ツリーではない」ではなく内部エラーにする (git が必要。厳格モードは git を呼ばない)。
#
# POSIX shell + 標準Unix toolのみ。正規表現は POSIX ERE (\b や \s は使わない)。
#
# 検査に使う grep / find 自体のエラー (不正な正規表現・読めないファイル等) は
# 「違反なし」とみなさず、違反とは別の内部エラーメッセージで fail にする (fail closed)。fail を通らない他のコマンドの失敗と、
# シグナルによる中断も、メッセージなしで終わらせず内部エラーとして報告する (下の共有ブロック)。
set -eu

# ロケール: 検査は全てバイト単位で行う。呼び出し元のロケールに任せると、macOS (BSD) の grep は UTF-8 ロケールで不正な UTF-8 のバイト列を含む行を黙って
# 読み飛ばし (違反を見逃す)、tr は "Illegal byte sequence" で失敗する。そこで C ロケールに固定して export する (LC_ALL は LANG と他の LC_* に優先し、
# 子プロセス (build.sh・find・git 等) にも渡る)。正規表現は ASCII のリテラルと [a-z] 等の範囲・[:space:] 等のクラスだけを使い、非 ASCII のリテラルは使わない。
LC_ALL=C
export LC_ALL

cd "$(dirname "$0")/.."

# このスクリプトの失敗メッセージの接頭辞 (下の共有ブロックが使う。tools/check-skill-examples.sh と違うのはこの 1 行だけ)。
GATE_PREFIX=VERIFY

# ---- ここから共有ブロック (fail・終了処理・シグナル・一時ディレクトリの作成。tools/check-skill-examples.sh と同じ内容。同期して保つこと) ----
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

# 厳格モード: 環境変数 GITHUB_ACTIONS が true のときだけ有効 (GitHub Actions は常に設定する)。
#   CI は見ない: エージェントのシェル等、開発機のツールも CI=true を export するため、スイッチにするとローカル実行が
#   全て厳格モードになり、ignore 済みのツール用ファイル (.opencode/package-lock.json 等) で失敗する。
#   CI の checkout はコミット済みファイルだけを持つので、.direnv / .opencode 等のツール用ディレクトリの中身は
#   リポジトリの内容そのもの (.opencode/opencode.json は追跡対象で、ignore されたパスも force-add できる)。
#   そこで厳格モードでは全ての探索が .git だけを prune し、.direnv / .opencode も検査する。
#   ローカルではこれらにツールの実行時ファイル (.opencode/package-lock.json, .opencode/node_modules/,
#   nix-direnv のリンク等) が入るため従来どおり除外する。厳格モードの再現: 新しい clone で
#   GITHUB_ACTIONS=true ./tools/verify.sh
#   .git/ は両モードとも検査しない。git は .git/ 以下のパスを保存できないので、リポジトリ経由で
#   そこへ内容が届くことはなく、.git/refs/heads/fix/x.js のような参照ファイルは誤検出になる。
#   PRUNE_EXPR: JS/TS・node_modules・lockfile・scan_set (B) の全ての探索が共有する prune 条件 (find の式。単語分割して使う)。
#   SNIFF_PRUNE: 内容判定の探索 (sniff_list (B)) の prune パターン。ローカルでは先頭が . の最上位エントリを全て
#     除外する (.omp/ .playwright-mcp/ 等のローカルのツール状態は任意のキャッシュ済みページを持ちうる。
#     追跡対象の dot ディレクトリは厳格モードが見る。markdown だけは、ローカルでも git の索引にあるものを md_set が足す)。
#   STRICT_MODE: 厳格モードなら 1。git の状態 (下記 GIT_STATE) をローカルモードだけ決めるために使う。
if [ "${GITHUB_ACTIONS:-}" = true ]; then
  PRUNE_EXPR='-path ./.git'
  STRICT_MODE=1
  SNIFF_PRUNE='./.git'
  echo "厳格モード (GITHUB_ACTIONS=true): .direnv / .opencode 等も検査します (除外は .git のみ)"
else
  PRUNE_EXPR='-path ./.git -o -path ./.direnv -o -path ./.opencode'
  SNIFF_PRUNE='./.?*'
  STRICT_MODE=0
fi

# 検査ツール自体の失敗は「違反なし」と区別する。
#   grep の終了状態: 0 = 一致あり、1 = 一致なし、2 以上 = エラー。エラーを一致なしと同一視すると
#   検査が黙って無効になるため、エラーは常に違反メッセージとは別の内部エラーとして fail にする。
#   POSIX sh には pipefail が無いので、パイプの前段は中間ファイル ($TMPDIR_CHECK) へ出力して
#   終了状態を個別に見る。fail は exit するため、gr / find_run / find_any はパイプや $( ) の中では使わない。
#   tool_error / gr / find_run / find_any と、下記のファイル名の検査の部品 (NAME_NL から nl_check まで) と symlink_check と、上の共有ブロック (fail から TMPDIR_CHECK の作成まで) は
#   tools/check-skill-examples.sh に同じ内容の複製がある (共有ブロックは GATE_PREFIX の行だけが違う)。変更するときは両方を同期して保つこと。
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

# 検査できないファイル名。ファイルの一覧は 1 行 1 パスのファイルで、反復するときは未クォートで展開する (単語分割と glob 展開が起きる) し、
# パスは grep / awk / cmp 等へオペランドとして渡る。次の名前はその途中で別のパスや別のファイルになるか、黙って落ちるか、報告するパスが
# 違ってしまう。そこで、一覧を反復する前に fail にする (names_check と nl_check。UNSAFE_NAME_RE)。
#   - 空白 (空白・TAB・CR 等) と他の ASCII 制御文字 (1〜31・127): 単語分割で別のパスに割れる。改行は一覧の行そのものを割り、
#     [ -f ] が両方の断片で偽になって黙って落ちる (grep では行にならないので nl_check が find 自身で見つける)。
#   - * ? [ (glob 文字): 別のファイル名 (x[1].html → x1.html) へ展開され、別のファイルを検査してしまう。
#   - " と \ : git ls-files は C 形式 (" で囲み、\t \" \\ にする) で出力する。行頭の " のため、先頭が . のパスの絞り込みから黙って落ちる。
#   - : : grep -n の「パス:行番号:本文」からパスを切り出す markdown の {{ 検査が、パスと行番号を取り違える。
#   - 先頭の - : grep / awk / cmp 等にオプションとして読まれる。
# ' $ { } ; & ( ) + , = @ ~ # % ! < > | ` ^ と非 ASCII の文字は、引用符付きで渡せば同じファイル名のまま扱われるので許可する。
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

# tree_names_check <検査名>: 木全体のエントリの名前を、種類を問わず (ファイル・ディレクトリ・リンク。リンク切れ・ディレクトリへのリンクも)
# 検査する。一覧を作る探索は [ -f ] で絞るので、これらは一覧に入らず、名前が検査されないままになる。次の 2 つの探索が出す全てのエントリを検査する。
# どちらもリンクを辿らない (公式ルートの下にリンクが無いことは、この後の symlink_check が保証する。それまでに find -L を使うと、
# ディレクトリへのリンクの循環で find が失敗しうる。名前を先に検査するので、検査できない名前のリンクは symlink_check ではなくここで報告される)。
#   (A) 公式ルート src examples skills。一覧を作る探索 (find -L) と同じエントリを出す (symlink_check が通れば)。(B) の部分集合だが、
#       複数の違反があるときに最初に報告するパスが変わらないよう、先に検査する。
#   (B) リポジトリ全体: SNIFF_PRUNE を prune する (ローカルでは先頭が . の最上位エントリを全て、厳格モードでは .git だけ)。
#       ローカルで prune される先頭が . のエントリの下の追跡対象は、GIT_STATE のブロックが索引で検査する。
# 改行は find 自身で見つけ (nl_check)、他は探索の出力に names_check をかける。(B) のパスは ./ 付きで出るが、先頭の - の規則は以降のスクリプトが
# 使う形 (./ なし) に掛けるので、./ を外した一覧を検査する (報告するパスも ./ なし)。
TREE_NAMES="$TMPDIR_CHECK/tree-names.txt"
tree_names_check() {
  nl_check "$1 (公式ルートの改行を含む名前)" src examples skills -path "*$NAME_NL*"
  nl_check "$1 (リポジトリ全体の改行を含む名前)" . \( -path "$SNIFF_PRUNE" \) -prune -o -path "*$NAME_NL*" -print
  find_run "$1 (公式ルート)" src examples skills
  names_check "$1 (公式ルート)" "$FIND_OUT"
  find_run "$1 (リポジトリ全体)" . \( -path "$SNIFF_PRUNE" \) -prune -o -print
  while IFS= read -r _tn_p; do
    printf '%s\n' "${_tn_p#./}"
  done < "$FIND_OUT" > "$TREE_NAMES"
  names_check "$1 (リポジトリ全体)" "$TREE_NAMES"
}

# scan_set <検査名> <公式ルート (空白区切り)> <find の名前条件...>: 検査対象ファイルの一覧を作る。
#   (A) 公式ルート: find -L (公式ルートの下にシンボリックリンクは無い: 0 の symlink_check が保証するので、辿るリンクは無く、-L の有無で結果は変わらない。
#       -L は残してあるだけである)。結果は $SCAN_OFFICIAL。
#   (B) リポジトリ全体: JS/TS 検査と同じ prune (PRUNE_EXPR) でリンクは辿らず、名前に合う
#       ファイルとリンクのうち [ -f ] が真のものだけを ./ なしで $SCAN_REPO へ出す。-f はリンクを 1 回だけ辿るので、名前が .html のリンクはリンク先を読み、
#       リンク切れ・ディレクトリへのリンクは落ちる。ただし 0 の検査が、厳格モードの全てのリンクと、ローカルモードの git の索引にあるリンクを fail にするので、ここへ届くのは
#       ローカルモードの公式ルートの外の未追跡のリンクだけである (読み取り専用で、リンク先は検査対象に入る)。ルート直下に /nix/store 等へのリンクがあっても、その先は走査しない。
#   和集合 (LC_ALL=C sort -u) は $SCAN_LIST。呼び出しごとに 3 つとも上書きされる。
SCAN_OFFICIAL="$TMPDIR_CHECK/scan-official.txt"
SCAN_REPO="$TMPDIR_CHECK/scan-repo.txt"
SCAN_LIST="$TMPDIR_CHECK/scan-list.txt"
scan_set() {
  _ss_name="$1"
  _ss_roots="$2"
  shift 2
  nl_check "$_ss_name (公式ルートの改行を含む名前)" -L $_ss_roots -type f \( "$@" \) -path "*$NAME_NL*"
  find_run "$_ss_name (公式ルート)" -L $_ss_roots -type f \( "$@" \)
  cp "$FIND_OUT" "$SCAN_OFFICIAL"
  nl_check "$_ss_name (リポジトリ全体の改行を含む名前)" . \( $PRUNE_EXPR \) -prune -o \
    \( -type f -o -type l \) \( "$@" \) -path "*$NAME_NL*" -print
  find_run "$_ss_name (リポジトリ全体)" . \( $PRUNE_EXPR \) -prune -o \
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
  names_check "$_ss_name" "$SCAN_LIST"
}

# sort_union <検査名> <出力> <入力...>: 入力の和集合 (LC_ALL=C sort -u) を出力へ書く。sort の失敗は内部エラー。
sort_union() {
  _su_name="$1"
  _su_out="$2"
  shift 2
  _su_st=0
  LC_ALL=C sort -u "$@" > "$_su_out" 2> "$TMPDIR_CHECK/tool.err" || _su_st=$?
  if [ "$_su_st" -ne 0 ]; then
    tool_error "$_su_name" sort "$_su_st" "$TMPDIR_CHECK/tool.err"
  fi
}

# nul_check <検査名> <ファイル>: ファイルが NUL バイトを含めば fail にする。
#   UTF-16 などで保存されたページ・スタイルシートはブラウザが描画するが、バイト単位の grep には
#   <\0s\0c\0r… としか見えず何にも一致しない。NUL を除いたコピーと cmp で比べる
#   (cmp の終了状態: 0 = 同一 = NUL なし、1 = 差あり = NUL あり、2 以上 = エラー)。
nul_check() {
  _nc_st=0
  LC_ALL=C tr -d '\000' < "$2" > "$TMPDIR_CHECK/nul-stripped.txt" 2> "$TMPDIR_CHECK/tool.err" || _nc_st=$?
  if [ "$_nc_st" -ne 0 ]; then
    tool_error "$1" tr "$_nc_st" "$TMPDIR_CHECK/tool.err"
  fi
  _nc_st=0
  cmp -s "$2" "$TMPDIR_CHECK/nul-stripped.txt" 2> "$TMPDIR_CHECK/tool.err" || _nc_st=$?
  case "$_nc_st" in
    0) ;;
    1) fail "unverifiable encoding (NUL byte) found in official examples: $2" ;;
    *) tool_error "$1" cmp "$_nc_st" "$TMPDIR_CHECK/tool.err" ;;
  esac
}

# git の状態 (ローカルモードだけ。厳格モードは git を呼ばない)。先頭が . の最上位ディレクトリにある追跡対象の markdown (md_set) と、
# 索引のファイル名の検査が使うので、ここで 1 回だけ決める。
#   strict   : 厳格モード。git を呼ばず、git が無くてもよい。
#   notrepo  : git が作業ツリーではないと答えた (git ディレクトリの中等。rev-parse が 0 で true 以外を出す)、または git が失敗し、
#              かつ作業ディレクトリから / までのどこにも .git というエントリ (ファイル・リンク・ディレクトリ) が無く GIT_DIR も無い、
#              または git コマンドが無く、かつ同じく .git というエントリも GIT_DIR も無い (リポジトリの外の木)。
#   worktree : git が作業ツリーだと答えた。索引の一覧 (git ls-files。追跡対象とステージ済みで、未追跡は含まない) を $GIT_INDEX へ保存する。
#              一覧が空 (他のリポジトリの中に置いた未追跡のツリー、最初の git add の前等) でも worktree のままで、情報行を出す。
#   git が失敗したのに .git が祖先にある (または GIT_DIR が設定されている) のは、リポジトリの中にいるのに git が答えられない状態
#   (safe.directory による dubious ownership、壊れた設定・.git・HEAD 等)。「作業ツリーではない」と区別できず、先頭が . の
#   追跡対象の markdown を黙って飛ばすことになるので、内部エラーにする (fail closed)。git の stderr は空行を詰めて渡す
#   (tool_error は先頭の 3 行だけを出し、dubious ownership の対処 (git config --global --add safe.directory …) は 4 行目)。
#   git コマンドが無いのに .git があるのも同じ理由で内部エラーにする (git が無い木が、リポジトリの外にあるとは言えない)。
# 情報行 (strict 以外で、検査しない範囲があるとき) はこのブロックで 1 回だけ出す。
#
# git_evidence: 作業ディレクトリから / までのどこかに .git というエントリ (ファイル・リンク・ディレクトリ) があるか、GIT_DIR が設定されていれば 0
# (リポジトリの中にいる証拠)、なければ 1。
git_evidence() {
  _gv_d="$(pwd -P)"
  if [ -n "${GIT_DIR:-}" ]; then
    return 0
  fi
  while :; do
    if [ -e "$_gv_d/.git" ] || [ -L "$_gv_d/.git" ]; then
      return 0
    elif [ -z "$_gv_d" ]; then
      return 1
    else
      _gv_d="${_gv_d%/*}"
    fi
  done
}
GIT_STATE=strict
GIT_INDEX="$TMPDIR_CHECK/git-index.txt"
if [ "$STRICT_MODE" = 0 ]; then
  if command -v git > /dev/null 2>&1; then
    GIT_ANSWER="$TMPDIR_CHECK/git-answer.txt"
    GIT_ERR="$TMPDIR_CHECK/git-err.txt"
    GIT_ERR_SHOWN="$TMPDIR_CHECK/git-err-shown.txt"
    _gs_st=0
    git rev-parse --is-inside-work-tree > "$GIT_ANSWER" 2> "$GIT_ERR" || _gs_st=$?
    if [ "$_gs_st" -eq 0 ]; then
      _gs_ans=""
      _gs_more=0
      {
        IFS= read -r _gs_ans || :
        if IFS= read -r _gs_junk; then _gs_more=1; fi
      } < "$GIT_ANSWER"
      if [ "$_gs_ans" = true ] && [ "$_gs_more" -eq 0 ]; then
        GIT_STATE=worktree
      else
        GIT_STATE=notrepo
      fi
    else
      # git が答えられない。リポジトリの中なら内部エラー、外なら作業ツリーではない。
      if git_evidence; then
        _gs_tr=0
        tr -s '\n' < "$GIT_ERR" > "$GIT_ERR_SHOWN" 2> "$TMPDIR_CHECK/tool.err" || _gs_tr=$?
        if [ "$_gs_tr" -ne 0 ]; then
          tool_error "git の状態の判定 (stderr の整形)" tr "$_gs_tr" "$TMPDIR_CHECK/tool.err"
        fi
        tool_error "git の状態の判定 (git rev-parse --is-inside-work-tree)" git "$_gs_st" "$GIT_ERR_SHOWN"
      fi
      GIT_STATE=notrepo
    fi
  elif git_evidence; then
    fail "内部エラー: git が見つかりません: git のリポジトリの中にある木では、ローカルモードは git が必要です (先頭が . の最上位ディレクトリにある追跡対象の markdown とファイル名を git の索引で検査するため。git が無いとそれらを黙って飛ばすことになります)。対処: git をインストールするか、変更を commit した clean な clone を厳格モード (GITHUB_ACTIONS=true ./tools/verify.sh。git を呼びません) で検査してください"
  else
    GIT_STATE=notrepo
  fi
  if [ "$GIT_STATE" = notrepo ]; then
    echo "git の作業ツリーではないため、先頭が . の最上位ディレクトリにある追跡対象の markdown とファイル名は検査しません (GitHub Actions の厳格モードは検査します)"
  else
    _gs_st=0
    git -c core.quotePath=false ls-files > "$GIT_INDEX" 2> "$TMPDIR_CHECK/tool.err" || _gs_st=$?
    if [ "$_gs_st" -ne 0 ]; then
      tool_error "git の索引の一覧" git "$_gs_st" "$TMPDIR_CHECK/tool.err"
    fi
    # 索引の全ての行 (先頭が . でないパスも。git が C 形式にした行は先頭が " で、これも違反)。厳格モードでは、同じ名前を
    # 内容判定・markdown の探索が一覧にして検査する。
    names_check "git の索引" "$GIT_INDEX"
    if [ ! -s "$GIT_INDEX" ]; then
      echo "git の索引にこのツリーのファイルが無いため、先頭が . の最上位ディレクトリにある追跡対象の markdown とファイル名は検査しません (GitHub Actions の厳格モードは検査します)"
    fi
  fi
fi

# md_set: markdown の検査対象を MD_LIST へ書く。scan_set / sniff_list と同じ形: (A) 公式ルート examples skills を find -L で、
#   (B) リポジトリ全体を、内容判定 (sniff_list) と同じ prune (SNIFF_PRUNE。ローカルでは先頭が . の最上位エントリを全て除外する:
#   .omp/ のようなローカルのツール状態は任意の markdown を持ちうる。厳格モードは .git だけ) でリンクを辿らず、[ -f ] で絞って。
#   (C) ローカルモードで git の状態が worktree のときだけ、索引 (GIT_INDEX。追跡対象とステージ済みで、未追跡は含まない) のうち先頭が . のパスを足す。
#   (B) の prune で .github/release-notes/ のような追跡対象の markdown が CI の厳格モードでしか検査されなくなるのを防ぐ。
#   .omp/ 等の未追跡のツール状態は索引に無いので入らない。名前の条件は find の -iname '*.md' -o -iname '*.markdown' と同じ。
#   [ -f ] (作業ツリーから消したファイルは落ちる) と sort -u は (B) と同じ。git は呼ばない (状態と索引は上の GIT_STATE で 1 回だけ決める)。
#   一覧の名前の検査は 0 の tree_names_check と GIT_STATE のブロック (索引) が引き受ける (0 の説明を参照)。
MD_OFFICIAL="$TMPDIR_CHECK/md-official.txt"
MD_REPO="$TMPDIR_CHECK/md-repo.txt"
MD_LIST="$TMPDIR_CHECK/md-list.txt"
MD_STRIPPED="$TMPDIR_CHECK/md-stripped.txt"
MD_DOT="$TMPDIR_CHECK/md-dot.txt"
MD_GIT="$TMPDIR_CHECK/md-git.txt"
md_set() {
  find_run "markdown 検査対象の探索 (公式ルート)" -L examples skills -type f \( -iname '*.md' -o -iname '*.markdown' \)
  cp "$FIND_OUT" "$MD_OFFICIAL"
  find_run "markdown 検査対象の探索 (リポジトリ全体)" . \( -path "$SNIFF_PRUNE" \) -prune -o \
    \( -type f -o -type l \) \( -iname '*.md' -o -iname '*.markdown' \) -print
  : > "$MD_REPO"
  while IFS= read -r _md_p; do
    if [ -f "$_md_p" ]; then
      printf '%s\n' "${_md_p#./}" >> "$MD_REPO"
    fi
  done < "$FIND_OUT"
  : > "$MD_GIT"
  if [ "$GIT_STATE" = worktree ]; then
    : > "$MD_DOT"
    if gr "markdown 検査対象の探索 (索引の絞り込み)" -iE '^\.(md|markdown)$|^\..*\.(md|markdown)$' "$GIT_INDEX" > "$MD_DOT"; then
      :
    fi
    while IFS= read -r _md_p; do
      if [ -f "$_md_p" ]; then
        printf '%s\n' "$_md_p" >> "$MD_GIT"
      fi
    done < "$MD_DOT"
  fi
  sort_union "markdown 検査対象の和集合" "$MD_LIST" "$MD_OFFICIAL" "$MD_REPO" "$MD_GIT"
}

# sniff_list <検査名> <公式ルート (空白区切り)> <除外する名前条件...>: 内容判定 (7a) の対象 (除外する名前条件に合わないファイル) を
# 探して $SNIFF_LIST へ書く。探索は scan_set と同じ形 (パスは ./ なしの形)。分類は後の sniff_classify が行う。
SNIFF_OFFICIAL="$TMPDIR_CHECK/sniff-official.txt"
SNIFF_REPO="$TMPDIR_CHECK/sniff-repo.txt"
SNIFF_LIST="$TMPDIR_CHECK/sniff-list.txt"
sniff_list() {
  _sn_name="$1"
  _sn_roots="$2"
  shift 2
  find_run "$_sn_name (公式ルート)" -L $_sn_roots -type f ! \( "$@" \)
  cp "$FIND_OUT" "$SNIFF_OFFICIAL"
  find_run "$_sn_name (リポジトリ全体)" . \( -path "$SNIFF_PRUNE" \) -prune -o \
    \( -type f -o -type l \) ! \( "$@" \) -print
  : > "$SNIFF_REPO"
  while IFS= read -r _sn_p; do
    if [ -f "$_sn_p" ]; then
      printf '%s\n' "${_sn_p#./}" >> "$SNIFF_REPO"
    fi
  done < "$FIND_OUT"
  sort_union "$_sn_name" "$SNIFF_LIST" "$SNIFF_OFFICIAL" "$SNIFF_REPO"
}

# index_symlink_check: GIT_STATE が worktree のとき、索引 (GIT_INDEX。追跡対象とステージ済み) の各パスについて、パス自身と、途中のディレクトリの各成分 (浅い方から) が
#   ディスク上でシンボリックリンクなら fail にする (メッセージは symlink_check と同じ。報告するのはリンク自身のパス)。索引のパスはリポジトリの内容として宣言されたもので、
#   実体がリンクに置き換わっていれば、読むのはリポジトリの内容ではない (md_set の (C) は索引のパスをそのまま読む)。途中の成分も見るのは、追跡対象のディレクトリが
#   ディスク上でディレクトリへのリンクに置き換わると、その下の索引のパスが [ -f ] や [ -L ] でリンクの先を指すため。ディスクに無いパス (追跡対象を消した) は
#   [ -L ] が偽なので対象外。未追跡のリンクは索引に無いので見ない (公式ルートの下は symlink_check が見る)。git は呼ばない (索引は上の GIT_STATE のブロックが作り、
#   名前も検査済み)。索引の順 (パスのバイト順) の最初の 1 件を報告する。
index_symlink_check() {
  while IFS= read -r _ix_p; do
    _ix_cur=""
    _ix_rest="$_ix_p"
    while :; do
      case "$_ix_rest" in
        */*)
          _ix_cur="$_ix_cur${_ix_rest%%/*}"
          if [ -L "$_ix_cur" ]; then
            fail "unverifiable symlink found: $_ix_cur"
          fi
          _ix_cur="$_ix_cur/"
          _ix_rest="${_ix_rest#*/}"
          ;;
        *)
          _ix_cur="$_ix_cur$_ix_rest"
          if [ -L "$_ix_cur" ]; then
            fail "unverifiable symlink found: $_ix_cur"
          fi
          break
          ;;
      esac
    done
  done < "$GIT_INDEX"
}

# index_gitlink_check: GIT_STATE が worktree のとき、索引の各パスのうち、ディスク上でディレクトリ (リンクではない: リンクは直前の index_symlink_check が fail にしている) のものは
#   gitlink (submodule。別のリポジトリのコミット ID) なので fail にする。通常のファイルの索引のパスがディレクトリになることは無い。actions/checkout は submodule を取得しないので CI では空の
#   ディレクトリを見るだけで、再帰的に clone した利用者は誰も検査していない内容を受け取る。メッセージは forbidden_entry_check の .gitmodules と同じ。
#   ディスクに無い gitlink は何も届けないので対象外 ([ -d ] が偽)。git は呼ばない。索引の順の最初の 1 件を報告する。
index_gitlink_check() {
  while IFS= read -r _gl_p; do
    if [ -d "$_gl_p" ]; then
      fail "unverifiable submodule found: $_gl_p"
    fi
  done < "$GIT_INDEX"
}

# forbidden_entry_check <検査名> <名前> <メッセージの先頭>: 木の中に、この名前 (大文字小文字を区別しない。種類は問わない: ファイル・ディレクトリ・リンク) のエントリがあれば fail にする。
#   名前だけを見る (中身・属性の構文・パターンは解釈しない)。探索は、厳格モードは .git だけを prune する。ローカルモードは名前の検査と同じ探索 (先頭が . の最上位エントリを prune する) で、
#   prune される最上位エントリ自身の名前は先に比べるので、最上位の .gitattributes は見つかる。さらに git の作業ツリーなら、索引のパスの最後の成分も同じ名前で比べる
#   (prune された .github/.gitattributes のような追跡対象と、ディスクから消した追跡対象。コミットには入るので、消してあっても fail)。探索の結果は LC_ALL=C の整列順の最初の 1 件、
#   次に索引の順の最初の 1 件を報告する。報告するパスの名前は検査済み (tree_names_check と索引の名前の検査)。
FE_LIST="$TMPDIR_CHECK/forbidden-list.txt"
FE_INDEX="$TMPDIR_CHECK/forbidden-index.txt"
forbidden_entry_check() {
  _fe_label="$1"
  _fe_name="$2"
  _fe_msg="$3"
  if [ "$STRICT_MODE" = 1 ]; then
    find_run "$_fe_label (リポジトリ全体)" . \( -path ./.git \) -prune -o -iname "$_fe_name" -print
  else
    find_run "$_fe_label (リポジトリ全体)" . -iname "$_fe_name" -print -o \( -path "$SNIFF_PRUNE" \) -prune
  fi
  sort_union "$_fe_label (整列)" "$FE_LIST" "$FIND_OUT"
  _fe_p=""
  IFS= read -r _fe_p < "$FE_LIST" || :
  if [ -n "$_fe_p" ]; then
    fail "$_fe_msg: ${_fe_p#./}"
  fi
  if [ "$GIT_STATE" = worktree ]; then
    if gr "$_fe_label (索引)" -iE "(^|/)[.]${_fe_name#.}\$" "$GIT_INDEX" > "$FE_INDEX"; then
      IFS= read -r _fe_p < "$FE_INDEX"
      fail "$_fe_msg: $_fe_p"
    fi
  fi
}

# 0. 検査対象ファイルの一覧と、検査できないファイル名・シンボリックリンク・submodule・git の属性ファイルの検査。まず tree_names_check が、何かを読む前に木全体のエントリの名前を
#    (リンクを辿らずに) 検査し、次に symlink_check が公式ルートの下にリンクが無いことを (リンク先が何であっても fail)、厳格モードでは木全体 (.git を除く) にリンクが無いことを、
#    ローカルモードの git 作業ツリーでは index_symlink_check が索引のパスがリンクでないことを検査する (GIT_INDEX が空なら何も検査しない)。その次に、git が配る内容と検査する内容を
#    ずらす 2 つを、報告の順に検査する: submodule (.gitmodules という名前のエントリと、ローカルの作業ツリーでは索引のパスがディレクトリである gitlink。別のリポジトリの内容は
#    actions/checkout が取得しないので CI は検査できない) と、.gitattributes という名前のエントリ (working-tree-encoding・export-subst・filter・ident・eol で、作業ツリーの
#    バイトが blob と違ったり、git archive の出力が両方と違ったりする。属性の構文は解釈せず、名前だけで fail にする)。リポジトリの外の属性 (.git/info/attributes・グローバル設定) は
#    リポジトリの内容ではないので対象外。ここまでは何も読まない。
#    CSS・HTML・XML として解釈される文書型・内容判定・markdown の一覧は、その後ここで全て作る (find -L を使うのはこの後だけ。リポジトリの中身を
#    読むのは、内容判定の分類 (sniff_classify) と後の検査)。不変条件: 反復する一覧の全てのパスは、使う前に名前を検査済みである。根拠:
#      - sniff_list と md_set の (A) (src examples skills の find -L の -type f) は tree_names_check (A) の部分集合 (リンクが無いので、
#        find -L と find は同じ名前を出す)。(B) (SNIFF_PRUNE を prune し、
#        リンクを辿らず、-type f / -type l を [ -f ] で絞って ./ を外す) は tree_names_check (B) の部分集合。md_set の (C) は GIT_INDEX の部分集合で、
#        索引は上の GIT_STATE のブロックが検査済み (MD_GIT は worktree のときだけ作られる)。そこで sniff_list と md_set は自分では検査しない。
#      - scan_set の (A) は tree_names_check (A) の部分集合だが、(B) は PRUNE_EXPR を使うので、ローカルでは tree_names_check (B) が prune する
#        先頭が . の最上位エントリ (.github/ 等。.git .direnv .opencode を除く) の下の未追跡のパスにも届く。索引は追跡対象しか見ないので、
#        scan_set は自分でも検査する (nl_check と names_check)。
#    以降の検査は、ここで保存した一覧を未クォートで反復してよい (名前に空白・glob 文字が無いため)。
#    公式ルートの HTML ($HTML_OFFICIAL) の有無は 7 で判定する。
tree_names_check "木全体のファイル名の検査"
symlink_check "公式ルートのシンボリックリンクの検査" src examples skills
if [ "$STRICT_MODE" = 1 ]; then
  symlink_check "リポジトリ全体のシンボリックリンクの検査" . \( $PRUNE_EXPR \) -prune -o
elif [ "$GIT_STATE" = worktree ]; then
  index_symlink_check
fi
forbidden_entry_check "submodule の検査" .gitmodules "unverifiable submodule found"
if [ "$GIT_STATE" = worktree ]; then
  index_gitlink_check
fi
forbidden_entry_check "git の属性ファイルの検査" .gitattributes "unverifiable git attributes file found"
CSS_LIST="$TMPDIR_CHECK/css-list.txt"
HTML_OFFICIAL="$TMPDIR_CHECK/html-official.txt"
HTML_SCAN_LIST="$TMPDIR_CHECK/html-scan-list.txt"
XML_SCAN_LIST="$TMPDIR_CHECK/xml-scan-list.txt"
scan_set "CSS 検査対象の探索" "src examples skills" -iname '*.css'
cp "$SCAN_LIST" "$CSS_LIST"
scan_set "HTML 検査対象の探索" "examples skills" -iname '*.html' -o -iname '*.htm' -o -iname '*.shtml'
cp "$SCAN_OFFICIAL" "$HTML_OFFICIAL"
cp "$SCAN_LIST" "$HTML_SCAN_LIST"
# 拡張子が HTML でないファイルも、先頭が markup なら HTML として検査する (7a)。除外するのは名前で扱いが決まる拡張子
# (HTML・CSS・XML として解釈される文書型) と markdown (7b で別に検査する)。XML 宣言・サーバ側スクリプトで始まるものは 8c で fail にする。
sniff_list "markup 判定の探索" "src examples skills" \
  -iname '*.html' -o -iname '*.htm' -o -iname '*.shtml' -o -iname '*.css' \
  -o -iname '*.svg' -o -iname '*.svgz' -o -iname '*.xhtml' -o -iname '*.xht' \
  -o -iname '*.xml' -o -iname '*.xsl' -o -iname '*.xslt' \
  -o -iname '*.md' -o -iname '*.markdown'
scan_set "検査できない文書型の探索" "examples skills" \
  -iname '*.svg' -o -iname '*.svgz' -o -iname '*.xhtml' -o -iname '*.xht' \
  -o -iname '*.xml' -o -iname '*.xsl' -o -iname '*.xslt'
cp "$SCAN_LIST" "$XML_SCAN_LIST"
md_set

# 1. Nativum Core は HTML+CSS only — JS/TS runtime file が存在しない
#    (.git は常に、.direnv / .opencode はローカルのみ除外する。厳格モード = GitHub Actions では .git だけ。PRUNE_EXPR 参照)
#    -iname で拡張子の大小文字を無視し、mjs/cjs/mts/cts も含める
#    シンボリックリンクも名前で検査する (-type l)。リンクは辿らない (ツリー内に /nix/store 等への
#    リンクがあっても、リンク先は走査しない)。リンク先が何であっても、名前が .js なら違反。
#    *.mdx *.vue *.svelte *.astro も同じ扱い: JavaScript / TypeScript を埋め込むことが形式の定義である component 形式で (import・式・script)、
#    ここの grep は中身を確実には検査できないので、名前だけで違反にする (拡張子の大小文字は無視。リンクの名前も同じ)。
if find_any "JS/TS runtime file" . \( $PRUNE_EXPR \) -prune -o \
    \( -type f -o -type l \) \( \
      -iname '*.js' -o -iname '*.jsx' -o -iname '*.ts' -o -iname '*.tsx' \
      -o -iname '*.mjs' -o -iname '*.cjs' -o -iname '*.mts' -o -iname '*.cts' \
      -o -iname '*.mdx' -o -iname '*.vue' -o -iname '*.svelte' -o -iname '*.astro' \
    \) -print; then
  fail "JavaScript/TypeScript runtime file found (CoreはHTML+CSS only)"
fi

# 2. install artifacts / 依存グラフの痕跡が存在しない
if find_any "node_modules" . \( $PRUNE_EXPR \) -prune -o \
    -type d -name node_modules -print; then
  fail "node_modules directory found (installが実行されている)"
fi

for f in package-lock.json pnpm-lock.yaml yarn.lock npm-shrinkwrap.json; do
  if find_any "install artifact $f" . \( $PRUNE_EXPR \) -prune -o \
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
_bs_st=0
NATIVUM_DIST="$TMPDIR_CHECK" ./tools/build.sh > /dev/null 2> "$TMPDIR_CHECK/tool.err" || _bs_st=$?
if [ "$_bs_st" -ne 0 ]; then
  tool_error "dist drift の一時ビルド" tools/build.sh "$_bs_st" "$TMPDIR_CHECK/tool.err"
fi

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
# 入力ファイルは標準入力で渡し、awk のオペランドにはしない: awk は name=value の形のオペランドを変数代入として読むので (リポジトリ直下の a=b.html 等)、
# ファイルを読まずにスクリプトの標準入力 (CI では空、端末では待ち続ける) を読み、中身を検査しないまま通してしまう。2> を < より先に置くので、< の失敗
# (読めないファイル) の診断も tool.err に入り、終了状態は 0 でなく、内部エラーになる。
decode_run() {
  _dr_st=0
  LC_ALL=C awk -v ent="$2" -v css="$3" "$DECODE_AWK" 2> "$TMPDIR_CHECK/tool.err" < "$4" > "$5" || _dr_st=$?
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

# URL の先頭の制御文字: URL パーサは入力の先頭と末尾の C0 制御文字と空白 (0x00〜0x20) を取り除き (TAB / LF / CR は途中でも削除する)、
#   値の先頭に 0x01 を置いた src="<0x01>https://host/" も remote を読み込む。空白 (09〜0D・20) は [[:space:]] とマーカーで既に読み飛ばしていて、
#   文字参照 (&#1; &#x1F;) と CSS エスケープ (\1 \1f ) は DECODE_AWK が TAB (マーカー) にするので、残るのは生の 0x01〜0x08 と 0x0E〜0x1F である。
#   H_CTL: その生のバイト (bracket expression の中身。0x00 は nul_check が先に拒否する。0x7F は取り除かれないので含めない)。
#   HC: 制御文字の 0 個以上。HWC: 空白と制御文字の 0 個以上 (順序は問わない)。「URL の先頭の前の空白」を読み飛ばす箇所だけが使う (属性値の先頭
#   (引用符の直後) と、url( ・ image-set( ・ @import の文字列の引用符の直後、refresh の url= の後、候補・token・item の先頭)。
#   片側だけ: scheme の途中の制御文字 (ht<0x01>tps://) は URL パーサが削除しないので、パターンも許容しない (マーカーと違い、HC / HWC は先頭にだけ置く)。
#   既知の過検出: 引用符なしの url(<0x01>https://…) は CSS では bad-url (何も読み込まない) だが、属性の url( と inline style では違反にする。
H_CTL="$(printf '\001\002\003\004\005\006\007\010\016\017\020\021\022\023\024\025\026\027\030\031\032\033\034\035\036\037')"
HC="[$H_CTL]*"
HWC="[[:space:]$H_CTL]*"

# 自己テスト (H_CTL): 生の制御文字を並べた bracket expression が、この環境の grep で 1 バイトずつ期待どおりに働くこと。BSD と GNU の grep、
#   C ロケールでの動作の差を実行時に確かめる。入力は a<1 バイト>b の行 (最後は空の ab)。HC は 0x01 0x08 0x0E 0x1F と空だけ、
#   HWC はそれに TAB・VT・FF・CR・空白を足したものだけに一致し、! と DEL (0x7F) には一致しない。
CTL_IN="$TMPDIR_CHECK/ctl-in.txt"
CTL_GOT="$TMPDIR_CHECK/ctl-got.txt"
CTL_WANT="$TMPDIR_CHECK/ctl-want.txt"
printf 'a\001b\na\010b\na\016b\na\037b\na\tb\na\013b\na\fb\na\rb\na b\na!b\na\177b\nab\n' > "$CTL_IN"
printf 'a\001b\na\010b\na\016b\na\037b\nab\n' > "$CTL_WANT"
if gr "H_CTL の自己テスト (HC)" -aE "^a${HC}b\$" "$CTL_IN" > "$CTL_GOT"; then :; fi
if ! cmp -s "$CTL_WANT" "$CTL_GOT"; then
  fail "内部エラー: 制御文字の自己テスト (HC) が期待と一致しません (この環境の grep では bracket expression の中の制御文字を正しく扱えず、検査を行えません)"
fi
printf 'a\001b\na\010b\na\016b\na\037b\na\tb\na\013b\na\fb\na\rb\na b\nab\n' > "$CTL_WANT"
if gr "H_CTL の自己テスト (HWC)" -aE "^a${HWC}b\$" "$CTL_IN" > "$CTL_GOT"; then :; fi
if ! cmp -s "$CTL_WANT" "$CTL_GOT"; then
  fail "内部エラー: 制御文字の自己テスト (HWC) が期待と一致しません (この環境の grep では bracket expression の中の制御文字を正しく扱えず、検査を行えません)"
fi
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

# 引用符の文字参照 (H_QR) と引用符 (H_Q。リテラルまたは参照)。ブラウザは属性値の文字参照をデコードしてから CSS / refresh の値として読むので、
# url(&quot;https://…&quot;) や image-set(&apos;//…&apos; 1x) は url("https://…") / image-set('//…' 1x) と同じく remote を読み込む。
# DECODE_AWK は " ' & < > を (数値参照でも名前でも) 意図的にデコードしない (&lt;script src="https://…"&gt; を無害に残すため) ので、引用符を許す HTML の
# 検査は、引用符のリテラルの代わりにこの断片も受け取る。参照の形: &quot; (; なしの &quot も。&QUOT; は grep -i が拾う)・&apos;・10 進 34 / 39・
# 16 進 22 / 27 (x / X・先頭の 0 は任意個・; は省略可)。; なしの &#34 に桁が続けば別の文字 (&#341) だが、使うのは直後に URL の先頭形か空白が続くことを
# 要求するパターンの中だけなので、取り違えない。
# 使う場所: CSS として読まれる文脈の引用符だけ (url( / src( の中、image-set( 等の文字列、meta refresh の url= の後、inline style の文字列)。
# 使わない場所: 属性値を囲む引用符 (src= の直後など)。src=&quot;https://…&quot; は値が引用符 1 文字で始まる相対 URL で、remote ではない。
# 既知の過検出: ; なしの &quot の直後に英数字・= が続く形 (&quothttps://…) も引用符とみなす (ブラウザは属性値の中ではデコードしない)。
H_QR="(&quot;?|&apos;|&#0*(34|39);?|&#x0*(22|27);?)"
H_Q="([\"']|$H_QR)"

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
#   文字列の remote URL (CSS_STR): url( 等の関数名に頼らず、文字列そのもの (引用符 + 任意の空白 + remote の先頭形) を見る。:root{--u:"https://…"} に
#   image-set(var(--u) 1x) が続くと、url( / image-set( の中に文字列が無くても画像を読み込むため。引用符の直前 (空白を除く) の文字が = のものは除く
#   (a[href^="https://"] や、追跡対象の url("data:image/svg+xml,…xmlns='http://www.w3.org/2000/svg'…") の属性選択子・属性値: リソースを読み込む CSS 構文に = の直後の文字列は無い)。
#   既知の過検出: コメント・content・@namespace・local() の中の "https://…" も違反になる。
#   違反が見つかったらそのファイルのパスを標準出力へ出す。
#   探索は 0 の scan_set (上記)。公式ルートの下にディレクトリへのリンクは無い (0 の symlink_check) ので、find が循環で失敗することはない。
#   @import の対象は .css で終わること (? / # 以降は許容)。対象は引用符付きの文字列、または url( / src( の中身
#   (引用符付きでもよい)。取り出し (CSS_IMPORT_ANY。閉じていない場合は行末まで) と、.css で終わる形 (CSS_IMPORT_CSS)。
#   remote と data: の対象は上の検査が先に違反にする。
CSS_GAP='([[:space:]]|/\*[^*]*\*+([^/*][^*]*\*+)*/)*'
CSS_URLFN="(url|src)\([[:space:]]*([\"']$HWC)?"
CSS_IMPORT="@import$CSS_GAP([\"']$HWC|$CSS_URLFN)"
CSS_IMGSET="(image-set|image|cross-fade)\([^;{}]*[\"']$HWC"
CSS_CTX="($CSS_URLFN|$CSS_IMPORT|$CSS_IMGSET)"
CSS_STR="(^|[^=[:space:]])[[:space:]]*[\"']$HWC$H_URL_RP"
CSS_STR_FILE=""
CSS_IMP_TGT_D="\"[^\"?#]*[.]css([?#][^\"]*)?[[:space:]]*\""
CSS_IMP_TGT_S="'[^'?#]*[.]css([?#][^']*)?[[:space:]]*'"
CSS_IMP_TGT_U="[^[:space:]\"'()?#]*[.]css([?#][^[:space:])]*)?"
CSS_IMPORT_ANY="@import$CSS_GAP(\"[^\"]*(\"|\$)|'[^']*('|\$)|(url|src)\\([^)\"']*(\"[^\"]*\"|'[^']*')?[^)]*(\\)|\$))"
CSS_IMPORT_CSS="^@import$CSS_GAP($CSS_IMP_TGT_D|$CSS_IMP_TGT_S|(url|src)\\([[:space:]]*($CSS_IMP_TGT_D|$CSS_IMP_TGT_S|$CSS_IMP_TGT_U)[[:space:]]*\\))"
CSS_IMPORTS="$TMPDIR_CHECK/css-imports.txt"
CSS_DEC="$TMPDIR_CHECK/css-decoded.txt"
CSS_FLAT="$TMPDIR_CHECK/css-flat.txt"
CSS_FILES="$(cat "$CSS_LIST")"
for f in $CSS_FILES; do
  nul_check "CSS の NUL バイト" "$f"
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

  # @import の対象は .css で終わること (? / # 以降は許容)。対象は文字列か url( / src( 形。remote と data: は上で先に失敗する。
  # 対象を grep -o で 1 件ずつ中間ファイルへ取り出し (閉じていない場合は行末まで)、.css で終わるものを grep -v で除外する。
  if gr "CSS (正規化後) の @import の抽出" -oEi "$CSS_IMPORT_ANY" "$CSS_FLAT" > "$CSS_IMPORTS" \
    && gr "CSS (正規化後) の @import の対象 (.css 以外)" -vEi "$CSS_IMPORT_CSS" "$CSS_IMPORTS" > /dev/null; then
    echo "$f"
    fail "non-.css @import found in CSS"
  fi

  # 文字列の remote URL (上の全ての検査より後。最初のファイルだけを覚え、失敗は 6c の後で報告する)。
  if [ -z "$CSS_STR_FILE" ] && gr "CSS (正規化後) の文字列の remote URL" -Ei "$CSS_STR" "$CSS_FLAT" > /dev/null; then
    CSS_STR_FILE="$f"
  fi
done

# 6c. CSS のテンプレート構文。Jekyll は front matter で始まる任意のファイルに Liquid を走らせ、他の生成ツールも設定で CSS をテンプレートとして展開できる。
#    展開後に url( の中身が remote になったり (url( の直後に { { site.cdn } } を置いた形)、テンプレートのコメントが url( や @import を分けたりするので
#    (ur{# c #}l( は展開後に url( になる)、上の検査はこれらを見られない。HTML・markdown と同じく、正規化・デコードしない生のテキストで { の直後が { % # のどれかなら違反。
#    対象は上の CSS の検査と同じ $CSS_FILES。上の検査より後なので、既存の結果のメッセージは変わらない。パスは上の検査と同じく先に標準出力へ出す (最初の 1 件)。
#    過大検出: ネストした id セレクタを空白なしで書く圧縮済みの CSS (@media print{#nav{…}}) も違反になる。{ の後ろに空白か改行を入れて書き直す。
CSS_TPL="$TMPDIR_CHECK/css-template.txt"
if gr "server-side template 構文 (CSS の {{ / {% / {#)" -alE '\{[{%#]' $CSS_FILES /dev/null > "$CSS_TPL"; then
  IFS= read -r f < "$CSS_TPL"
  echo "$f"
  fail "server-side template tag found in CSS"
fi

# 6d. 文字列の remote URL (6b のループで見つけた最初のファイル。上の既存の検査と 6c が先に失敗するので、既存の内容のメッセージは変わらない)。パスは上と同じく先に標準出力へ出す。
if [ -n "$CSS_STR_FILE" ]; then
  echo "$CSS_STR_FILE"
  fail "remote URL string found in CSS"
fi

# 7a. 拡張子に依らない内容判定 (HTML として解釈されるファイルの検出) の部品。
#   ブラウザや Content-Type を付けないサーバは、拡張子が何であれ先頭が markup のファイルを HTML として解釈する
#   (docs/x.txt、拡張子なしの examples/page、x.php …)。拡張子で HTML / CSS / XML と判るファイルと markdown
#   (md markdown。7b が別に扱う: コードを除いたコピーを HTML として検査する) を除く全てのファイルの
#   先頭の SNIFF_BYTES バイトを見て分類する。ブラウザの MIME sniffing (WHATWG) は resource header として最大 1445 バイトを読み、その中で先頭の空白 (09 0A 0C 0D 20) を読み飛ばしてから
#   markup かを判定する。先頭 1024 バイトだけでは、空白を 1024 個以上並べてから script 要素を置いたファイルを見逃すので、1445 を超える 2048 にする (値は SNIFF_BYTES の 1 か所)。
#   - NUL バイトと BOM のバイト (EF BB BF / FF FE / FE FF を成す 0xEF 0xBB 0xBF 0xFF 0xFE) を tr で除き
#     (UTF-16 のページは NUL が挟まる。nul_check が後でそのファイルを拒否する。UTF-8 では 0xFF 0xFE は現れず、
#     0xEF 0xBB 0xBF が連なるのは BOM か U+FEFF だけ)、先頭の空白 (空白 TAB CR LF FF) を awk で読み飛ばす。
#   - <? で始まる (XML 宣言・サーバ側スクリプト。どちらも検査できない) → xml。8c で fail にする。
#   - <! または < + ASCII 英字で始まる → html。HTML の検査対象に加わり、全ての HTML 検査と nul_check を受ける。
#   - それ以外 (<3、本文、バイナリ等) → other。無視する。
#   探索 (sniff_list。0 で呼ぶ) は scan_set と同じ形: (A) 公式ルートを find -L で、(B) リポジトリ全体をリンクを辿らず
#   [ -f ] で絞って。(B) の prune は SNIFF_PRUNE。先頭の読み取りは dd / tr / awk を中間ファイルで繋ぎ
#   (パイプの前段にしない)、どれかの失敗は内部エラー。awk は LC_ALL=C で、interval 式なし (BSD awk / gawk / mawk 共通)。
#   awk の文字列はバイトか UTF-8 の文字かが実装で違うため、バイト値の比較 (BOM) は awk に持たせない。
#   この環境の awk の方言は手元で試せないため、実ファイルの前に固定の入力で自己テストする。
SNIFF_AWK='
{ s = s $0 "\n" }
END {
  k = "other"
  i = 1; n = length(s)
  while (i <= n) {
    c = substr(s, i, 1)
    if (c == " " || c == "\t" || c == "\r" || c == "\n" || c == "\f") i++
    else break
  }
  s = substr(s, i)
  if (substr(s, 1, 1) == "<") {
    c = substr(s, 2, 1)
    if (c == "?") k = "xml"
    else if (c != "" && (c == "!" || index("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz", c) > 0)) k = "html"
  }
  print k
}
'
SNIFF_BYTES=2048
SNIFF_HEAD="$TMPDIR_CHECK/sniff-head.bin"
SNIFF_NONUL="$TMPDIR_CHECK/sniff-nonul.bin"
SNIFF_OUT="$TMPDIR_CHECK/sniff-kind.txt"
SNIFF_HTML="$TMPDIR_CHECK/sniff-html.txt"
SNIFF_XML="$TMPDIR_CHECK/sniff-xml.txt"
HTML_LIST="$TMPDIR_CHECK/html-list.txt"
XML_LIST="$TMPDIR_CHECK/xml-list.txt"
SNIFF_KIND=""

# sniff_kind <ファイル>: 先頭を分類し、SNIFF_KIND へ html / xml / other を入れる。
sniff_kind() {
  _sk_st=0
  dd if="$1" of="$SNIFF_HEAD" bs="$SNIFF_BYTES" count=1 2> "$TMPDIR_CHECK/tool.err" || _sk_st=$?
  if [ "$_sk_st" -ne 0 ]; then
    tool_error "markup 判定 (先頭の読み取り)" dd "$_sk_st" "$TMPDIR_CHECK/tool.err"
  fi
  LC_ALL=C tr -d '\000\357\273\277\377\376' < "$SNIFF_HEAD" > "$SNIFF_NONUL" 2> "$TMPDIR_CHECK/tool.err" || _sk_st=$?
  if [ "$_sk_st" -ne 0 ]; then
    tool_error "markup 判定 (NUL の除去)" tr "$_sk_st" "$TMPDIR_CHECK/tool.err"
  fi
  LC_ALL=C awk "$SNIFF_AWK" "$SNIFF_NONUL" > "$SNIFF_OUT" 2> "$TMPDIR_CHECK/tool.err" || _sk_st=$?
  if [ "$_sk_st" -ne 0 ]; then
    tool_error "markup 判定 (分類)" awk "$_sk_st" "$TMPDIR_CHECK/tool.err"
  fi
  IFS= read -r SNIFF_KIND < "$SNIFF_OUT"
}

# sniff_expect <期待>: $TMPDIR_CHECK/sniff-in.bin を分類して期待と比べる。
sniff_expect() {
  sniff_kind "$TMPDIR_CHECK/sniff-in.bin"
  if [ "$SNIFF_KIND" != "$1" ]; then
    fail "内部エラー: markup 判定の自己テストが期待と一致しません (この環境の awk では先頭の判定を正しく扱えず、検査を行えません)"
  fi
}

# sniff_selftest <期待> <printf の書式>: 固定の入力 (BOM・NUL・空白・< の形) を分類して期待と比べる。
sniff_selftest() {
  printf "$2" > "$TMPDIR_CHECK/sniff-in.bin"
  sniff_expect "$1"
}

# sniff_selftest_pad <期待> <先頭の空白> <続き>: 長い空白の後ろに続きを置いた入力 (読み取りの幅と、長い入力でも空白を読み飛ばせること) を分類して期待と比べる。
sniff_selftest_pad() {
  printf '%s%s' "$2" "$3" > "$TMPDIR_CHECK/sniff-in.bin"
  sniff_expect "$1"
}
sniff_selftest html '\357\273\277\n \t<!doctype html>'
sniff_selftest html '<p>x'
sniff_selftest html '\f\r\n<A'
sniff_selftest html '\377\376<\000!\000d\000'
sniff_selftest html '\376\377\000<\000a\000'
sniff_selftest xml '\n<?xml version="1.0"?>'
sniff_selftest xml '\377\376<\000?\000p\000'
sniff_selftest other '<3 love'
sniff_selftest other 'plain <script>'
sniff_selftest other '\211PNG\r\n\032\n\000\000'
sniff_selftest other ''
sniff_selftest html '\t\n\f\r <p>'
sniff_selftest html ' \t\r\n\f\t\n\r\f <p>'
# 読み取りの幅 (SNIFF_BYTES) ちょうど: < と英字が両方 SNIFF_BYTES バイトの中に入れば html。< が最後の 1 バイトで英字が幅の外なら other。
SNIFF_SP=""
while [ "${#SNIFF_SP}" -lt "$SNIFF_BYTES" ]; do
  SNIFF_SP="$SNIFF_SP "
done
sniff_selftest_pad html "${SNIFF_SP#??}" '<p>'
sniff_selftest_pad other "${SNIFF_SP#?}" '<p>'
sniff_selftest_pad other "$SNIFF_SP" '<p>'
# 5 種類の空白 (空白 TAB LF CR FF) が混ざった、従来の幅 (1024) を超える空白。
SNIFF_MIX=""
while [ "${#SNIFF_MIX}" -lt 1100 ]; do
  SNIFF_MIX="$SNIFF_MIX $TB$NL$(printf '\r')$FF"
done
sniff_selftest_pad html "$SNIFF_MIX" '<p>'
sniff_selftest_pad xml "$SNIFF_MIX" '<?php'

# sniff_classify: 0 の sniff_list が作った $SNIFF_LIST の各ファイルを分類し、html を $SNIFF_HTML、xml を $SNIFF_XML へ書く
# (呼び出しごとに上書き。パスは scan_set と同じ ./ なしの形)。
sniff_classify() {
  : > "$SNIFF_HTML"
  : > "$SNIFF_XML"
  _sn_files="$(cat "$SNIFF_LIST")"
  for _sn_f in $_sn_files; do
    sniff_kind "$_sn_f"
    case "$SNIFF_KIND" in
      html) printf '%s\n' "$_sn_f" >> "$SNIFF_HTML" ;;
      xml) printf '%s\n' "$_sn_f" >> "$SNIFF_XML" ;;
    esac
  done
}

# 7b. markdown (*.md *.markdown) の部品。
#   CommonMark を実装する renderer は raw HTML をそのまま通すため、.md に書いた <script> や <img src=https://…> は描画時に生きた markup
#   になり、link が出力する <a href="…"> の " は、直前の未完のタグの属性値を閉じうる。そこで markdown には raw HTML を一切置かせない
#   (コメントを含む。コードの中は除く)。規則 H: 除去後の各行 (fence として空白にした行を除く) で、< の直後が ASCII 英字・/・!・? のものは、
#   その位置が autolink (<scheme:…> か <user@host>) でなければ違反。最初の行番号を FLAG のファイルへ書き、呼び出し側が fail にする。
#   健全性の根拠: raw HTML は必ず「コードの外の < + 英字 / ! ?」で始まる。ここで認識するコードは CommonMark のコードの部分集合
#   (下記の fence と inline の規則) なので、そのような < は除去後も残って H が見る。code span より左の < を隠しうる構造 (link の
#   destination・label、bare URL、表のセルの境界、バックスラッシュ、閉じのない ` の連続) は全て poisoned にする。
#   モデルは CommonMark + GFM (表・bare autolink)。kramdown・MDX 等の方言は扱わない。コードと認識できなかった引用は誤検出になり、
#   文書を書き換えて直す (検査を緩めない)。規則は次のとおり。
#   - 前処理: 1 行目が UTF-8 BOM (BOM を外して分析) か、行の途中に CR があるファイルは dead (その行からファイル末尾まで何も除去せず、
#     fence も認識しない。H と画像は dead でも動く)。行末の CR は読み飛ばして戻す。1 行目が --- なら、次の --- か ... の行まで
#     (なければ末尾まで) は front matter で、その中の fence-like は dead。
#   - fence-like: 先頭の空白 > * + - 数字 . ) の並びを読み飛ばした後が 3 個以上の ` か ~。認識する開き (F) は、読み飛ばした部分が
#     0〜3 個の空白だけで、` の fence は info string に ` を含まないもの。それ以外の fence-like は dead。
#   - FENCE: 空白行は空白にする。閉じ (開き以上の同じ文字だけの行) は、先頭が 0〜3 個の空白で、開きの字下げ k が 1 以下か、閉じの
#     字下げが k 以上のとき空白にして終わる。それ以外の閉じ (字下げ 4 個以上・TAB・k 未満) は dead。他の行は、k が 2 以上で字下げが
#     k 未満 (先頭の TAB は 4 個以上) なら dead、そうでなければ空白にする。閉じなければ末尾まで。dead になった行は通常の行として扱う。
#   - inline code span: 連続する非空行を 1 グループとして処理する。左から右へ、LINK (]( … ) と ][ … ])・バックスラッシュ直後・
#     bare URL (://、www. を含む語) の直後の ` は poisoned (グループの残りは除去しない)。それ以外は同じ行の次の「ちょうど n 個」で
#     閉じ、なければ poisoned。表のグループ (- : | 空白だけの行を含む。| は不要) では、エスケープされていない | に先に当たったら閉じなし。
#   - 画像と destination: 除去後の行を順に読み、![ の後 (空白行と fence 行で解除) の ]( と、画像があるファイルの ]: は、後ろの先頭の語を
#     <img src="…"> として出力の末尾に追加する (バックスラッシュを除いたものも)。全ての ]( と ]: の後ろの語がバックスラッシュを含むなら
#     <a href="…"> (バックスラッシュを除いたもの) も追加する (CommonMark は destination のバックスラッシュを外すので、javascript\: が
#     javascript: の href になる)。既存の resource 属性と javascript: の検査がそれを判定する。語は後ろが空なら次の行 (行頭の > の後ろ) から取る。
#     山括弧で始まる destination (< の直後が空白・制御文字でもよい) は、語ではなく < から最初の > までの全体 (> が無ければ行末まで。空白・制御文字を含む) を合成する:
#     先頭の空白と制御文字は URL パーサが取り除くので、< https://… > の中身はブラウザの前で remote の src になりうる (renderer により違うので迷えば合成する)。判定は既存の URL の先頭形のパターンが行う。
#   awk は LC_ALL=C。BSD awk / gawk / mawk のどれでも同じ結果になる機能だけで書く (interval 式・gensub・strtonum は使わない)。
MD_AWK='
BEGIN {
  SP = " "; sq = sprintf("%c", 39); dq = "\""
  AL = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
  SKIP = " \t>*+-0123456789.)"
  BOM = "\357\273\277"
  mode = 0; gc = 0; dead = 0; nh = 0; nd = 0; na = 0; uline = 0
}
{ src[NR] = $0 }
function alp(c) { return c != "" && index(AL, c) > 0 }
function blankp(s) { return s ~ /^[ \t]*$/ }
function spaces(n) { while (length(SP) < n) SP = SP SP; return substr(SP, 1, n) }
function lsp(s,   k) { k = 0; while (substr(s, k + 1, 1) == " ") k++; return k }
function indent(s,   k) { k = lsp(s); if (substr(s, k + 1, 1) == "\t") return 99; return k }
function skipn(t,   i) {
  i = 1
  while (i <= length(t) && index(SKIP, substr(t, i, 1)) > 0) i++
  return i
}
function fencelike(t,   i, s, c, m, pre) {
  i = skipn(t); s = substr(t, i); c = substr(s, 1, 1)
  if (c != "`" && c != "~") return 0
  m = 0; while (substr(s, m + 1, 1) == c) m++
  if (m < 3) return 0
  pre = substr(t, 1, i - 1); flok = 0
  if (pre ~ /^ *$/ && length(pre) <= 3 && (c == "~" || index(substr(s, m + 1), "`") == 0)) {
    flok = 1; fk = length(pre); fc = c; fn = m
  }
  return 1
}
function closerlike(t,   s, m) {
  s = t; sub(/^[ \t]*/, "", s)
  m = 0; while (substr(s, m + 1, 1) == fc) m++
  if (m < fn) return 0
  return substr(s, m + 1) ~ /^[ \t]*$/
}
function die() { flush(); dead = 1 }
function scan(s,   i, len, c, d, m, j, m2, r, done, found, bs, q, p, w) {
  len = length(s); i = 1; done = 0; r = ""
  while (i <= len && !poisoned) {
    c = substr(s, i, 1)
    if (lk != "") {
      if (c == "`") poisoned = 1
      else if (c == "\\") i++
      else if (lkq != "") { if (c == lkq) lkq = "" }
      else if (c != " " && c != "\t") {
        if (lk == ")" && lkfirst && c == "<") lkq = ">"
        else if (c == dq || c == sq) lkq = c
        else if (lk == ")" && c == "(") lkd++
        else if (c == lk) { if (lkd > 0) lkd--; else lk = "" }
        lkfirst = 0
      }
      i++
      continue
    }
    if (c == "]") {
      d = substr(s, i + 1, 1)
      if (d == "(") { lk = ")"; lkd = 0; lkq = ""; lkfirst = 1; i += 2; continue }
      if (d == "[") { lk = "]"; lkd = 0; lkq = ""; lkfirst = 0; i += 2; continue }
    }
    if (c == "`") {
      m = 1; while (substr(s, i + m, 1) == "`") m++
      if (i > 1 && substr(s, i - 1, 1) == "\\") { poisoned = 1; continue }
      p = i - 1
      while (p > done && substr(s, p, 1) != " " && substr(s, p, 1) != "\t") p--
      w = tolower(substr(s, p + 1, i - p - 1))
      if (index(w, "://") > 0 || index(w, "www.") > 0) { poisoned = 1; continue }
      j = i + m; found = 0
      while (j <= len) {
        d = substr(s, j, 1)
        if (d == "`") {
          m2 = 1; while (substr(s, j + m2, 1) == "`") m2++
          if (m2 == m) { found = 1; break }
          j += m2
        } else {
          if (tbl && d == "|") {
            bs = 0; q = j - 1
            while (q >= 1 && substr(s, q, 1) == "\\") { bs++; q-- }
            if (bs % 2 == 0) break
          }
          j++
        }
      }
      if (!found) { poisoned = 1; continue }
      r = r substr(s, done + 1, i - done - 1) spaces(j + m - i)
      done = j + m - 1; i = done + 1
      continue
    }
    i++
  }
  return r substr(s, done + 1)
}
function flush(   i, p) {
  if (gc == 0) return
  tbl = 0
  for (i = 1; i <= gc; i++) {
    p = gl[i]; sub(/^[ \t>]+/, "", p)
    if (p != "" && p ~ /^[-:| \t]*$/ && index(p, "-") > 0) { tbl = 1; break }
  }
  poisoned = 0; lk = ""; lkd = 0; lkq = ""; lkfirst = 0
  for (i = 1; i <= gc; i++) out[gn[i]] = scan(gl[i])
  gc = 0
}
function doline(n, t,   ind, cl, ok) {
  if (mode == 1) {
    ind = indent(t)
    if (blankp(t)) { out[n] = spaces(length(t)); fenceln[n] = 1; return }
    cl = closerlike(t)
    if (cl) ok = (ind <= 3 && (fk <= 1 || ind >= fk))
    else ok = !(fk >= 2 && ind < fk)
    if (ok) {
      out[n] = spaces(length(t)); fenceln[n] = 1
      if (cl) mode = 0
      return
    }
    die(); mode = 0
  }
  if (blankp(t)) { flush(); out[n] = t; return }
  if (fencelike(t)) {
    if (flok && !dead && n > fmend) {
      flush(); out[n] = spaces(length(t)); fenceln[n] = 1; mode = 1
      return
    }
    if (!dead) die()
    out[n] = t
    return
  }
  if (dead) { out[n] = t; return }
  gc++; gl[gc] = t; gn[gc] = n
}
function hline(s,   i, p, d, r) {
  i = 1
  while ((p = index(substr(s, i), "<")) > 0) {
    i += p - 1
    d = substr(s, i + 1, 1)
    if (d == "/" || d == "!" || d == "?" || alp(d)) {
      r = substr(s, i)
      if (!match(r, /^<[A-Za-z][A-Za-z0-9+.-]+:[^ \t<>`]*>/) && !match(r, /^<[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+>/)) return 1
    }
    i++
  }
  return 0
}
function gethead(n, rest,   s, m, i, ang) {
  s = rest; sub(/^[ \t\r]+/, "", s)
  ang = 0
  if (s == "" || s == "<") {
    ang = (s == "<")
    m = n + 1
    while (m <= NR && fenceln[m]) m++
    if (m > NR || ob[m]) return ""
    s = out[m]; sub(/^[ \t\r>]+/, "", s)
  }
  if (substr(s, 1, 1) == "<") { s = substr(s, 2); ang = 1 }
  if (ang) {
    i = index(s, ">")
    if (i == 0) i = length(s) + 1
    return substr(s, 1, i - 1)
  }
  i = 1
  while (i <= length(s) && index(" \t\r)>", substr(s, i, 1)) == 0) i++
  return substr(s, 1, i - 1)
}
function imgpass(   n, s, i, two, h, seen) {
  seen = 0; anyimg = 0
  for (n = 1; n <= NR; n++) {
    if (fenceln[n] || ob[n]) { seen = 0; continue }
    s = out[n]
    for (i = 1; i <= length(s); i++) {
      two = substr(s, i, 2)
      if (two == "![") { seen = 1; anyimg = 1 }
      else if (two == "](") {
        h = gethead(n, substr(s, i + 2))
        if (h != "") { if (seen) hd[++nh] = h; if (index(h, "\\") > 0) ah[++na] = h }
      }
      else if (two == "]:") {
        h = gethead(n, substr(s, i + 2))
        if (h != "") { dd[++nd] = h; if (index(h, "\\") > 0) ah[++na] = h }
      }
    }
  }
}
function emita(h,   c) {
  c = h; gsub(/["<>]/, "", c); gsub(/\\/, "", c)
  if (c != "") print "<a href=\"" c "\">"
}
function emit(h,   c, b) {
  c = h; gsub(/["<>]/, "", c)
  if (c == "") return
  print "<img src=\"" c "\">"
  b = c; gsub(/\\/, "", b)
  if (b != c) print "<img src=\"" b "\">"
}
END {
  bom1 = 0
  if (NR >= 1 && index(src[1], BOM) == 1) { dead = 1; bom1 = 1 }
  for (n = 1; n <= NR; n++) {
    t = src[n]
    if (n == 1 && bom1) t = substr(t, length(BOM) + 1)
    tl = length(t)
    if (tl > 0 && substr(t, tl, 1) == "\r") { t = substr(t, 1, tl - 1); cr[n] = 1 }
    if (index(t, "\r") > 0) dead = 1
    tt[n] = t; ob[n] = blankp(t)
  }
  fmend = 0
  if (NR >= 1 && tt[1] ~ /^---[ \t]*$/) {
    fmend = NR
    for (n = 2; n <= NR; n++) if (tt[n] ~ /^(---|\.\.\.)[ \t]*$/) { fmend = n; break }
  }
  for (n = 1; n <= NR; n++) doline(n, tt[n])
  flush()
  imgpass()
  for (n = 1; n <= NR; n++) if (!fenceln[n] && hline(out[n])) { uline = n; break }
  for (n = 1; n <= NR; n++) print (n == 1 && bom1 ? BOM : "") out[n] (cr[n] ? "\r" : "")
  for (i = 1; i <= nh; i++) emit(hd[i])
  if (anyimg) for (i = 1; i <= nd; i++) emit(dd[i])
  for (i = 1; i <= na; i++) emita(ah[i])
  if (uline) print uline > FLAG
  close(FLAG)
}
'


# md_strip_run <検査名> <入力> <出力>: MD_AWK で入力のコードを空白にして出力へ書く。規則 H の違反の行番号は $MD_FLAG へ書かれる
# (先に空にする。書けなければ内部エラー)。awk の失敗は内部エラー。
MD_FLAG="$TMPDIR_CHECK/md-flag.txt"
md_strip_run() {
  _ms_st=0
  true 2> "$TMPDIR_CHECK/tool.err" > "$MD_FLAG" || _ms_st=$?
  if [ "$_ms_st" -ne 0 ]; then
    tool_error "$1 (フラグファイルの初期化)" 書き込み "$_ms_st" "$TMPDIR_CHECK/tool.err"
  fi
  LC_ALL=C awk -v FLAG="$MD_FLAG" "$MD_AWK" 2> "$TMPDIR_CHECK/tool.err" < "$2" > "$3" || _ms_st=$?
  if [ "$_ms_st" -ne 0 ]; then
    tool_error "$1" awk "$_ms_st" "$TMPDIR_CHECK/tool.err"
  fi
}

# 自己テスト: 固定の markdown を除去して期待 (_ は空白。入力は _ を含まない) と規則 H の行番号を比べる。
#   md_selftest <名前> <期待する規則 H の行番号 (違反なしは空)>。入力は $MD_SAMPLE_IN、期待は $MD_SAMPLE_RAW。
MD_SAMPLE_IN="$TMPDIR_CHECK/md-sample-in.txt"
MD_SAMPLE_RAW="$TMPDIR_CHECK/md-sample-want-raw.txt"
MD_SAMPLE_WANT="$TMPDIR_CHECK/md-sample-want.txt"
MD_SAMPLE_GOT="$TMPDIR_CHECK/md-sample-got.txt"
md_selftest() {
  _ms_st=0
  tr '_' ' ' < "$MD_SAMPLE_RAW" > "$MD_SAMPLE_WANT" 2> "$TMPDIR_CHECK/tool.err" || _ms_st=$?
  if [ "$_ms_st" -ne 0 ]; then
    tool_error "markdown のコード除去の自己テスト ($1。期待の生成)" tr "$_ms_st" "$TMPDIR_CHECK/tool.err"
  fi
  md_strip_run "markdown のコード除去の自己テスト ($1)" "$MD_SAMPLE_IN" "$MD_SAMPLE_GOT"
  _ms_flag=""
  if [ -s "$MD_FLAG" ]; then
    IFS= read -r _ms_flag < "$MD_FLAG"
  fi
  if ! cmp -s "$MD_SAMPLE_WANT" "$MD_SAMPLE_GOT" || [ "$_ms_flag" != "$2" ]; then
    fail "内部エラー: markdown のコード除去の自己テスト ($1) が期待と一致しません (この環境の awk では markdown のコードを正しく扱えず、検査を行えません)"
  fi
}
printf '%s\n' \
  'a `<s>` b ``x`y`` c' '' '```html' '<s> `' '   ```' '' '1. a' '' \
  '   ```sh' '   <s>' '   ```' '' '`a` `' '`b`' '' '| a | b |' \
  '|---|---|' '| `x` | `y | z` |' '' '[l](`)`b`)' '' 'a' ':-:' '`b | `' \
  '' 'see https://x.example/`b` end' '' '~~~' '```' '~~~' '`q`' '````' \
  '```' '````' '`w`' '```' '`unclosed' > "$MD_SAMPLE_IN"
printf '%s\n' \
  'a_______b_________c' '' '_______' '_____' '______' '' '1._a' '' \
  '________' '______' '______' '' '____`' '`b`' '' '|_a_|_b_|' \
  '|---|---|' '|_____|_`y_|_z`_|' '' '[l](`)`b`)' '' 'a' ':-:' '`b_|_`' \
  '' 'see_https://x.example/`b`_end' '' '___' '___' '___' '___' '____' \
  '___' '____' '___' '___' '_________' > "$MD_SAMPLE_RAW"
md_selftest "通常 (fence・list の fence・span・poison・LINK・表・bare URL。コードの中の < は違反でない)" ""
printf '%s\n' \
  'x' '' 'text <b>y</b> z' > "$MD_SAMPLE_IN"
printf '%s\n' \
  'x' '' 'text_<b>y</b>_z' > "$MD_SAMPLE_RAW"
md_selftest "コードの外の < + 英字 (規則 H)" "3"
printf '%s\n' \
  '<https://example.com/a> and <dev@example.com>' '' 'a < b, 1 <2, <3' > "$MD_SAMPLE_IN"
printf '%s\n' \
  '<https://example.com/a>_and_<dev@example.com>' '' 'a_<_b,_1_<2,_<3' > "$MD_SAMPLE_RAW"
md_selftest "autolink と < の後ろが英字でないものは違反でない" ""
printf '%s\n' \
  '`a` `' '`<s>`' > "$MD_SAMPLE_IN"
printf '%s\n' \
  '____`' '`<s>`' > "$MD_SAMPLE_RAW"
md_selftest "poisoned の行の < (規則 H)" "2"
printf '%s\n' \
  '```' '    ```' '`<s>`' > "$MD_SAMPLE_IN"
printf '%s\n' \
  '___' '____```' '`<s>`' > "$MD_SAMPLE_RAW"
md_selftest "dead の後の < (規則 H)" "3"
printf '%s\n' \
  '---' 'a: |' '```' '---' '`<s>`' > "$MD_SAMPLE_IN"
printf '%s\n' \
  '---' 'a:_|' '```' '---' '`<s>`' > "$MD_SAMPLE_RAW"
md_selftest "front matter の中の fence-like は dead" "5"
printf '%s\n' \
  '![x](https://e.example/a.png) `y`' '' '![z](https\://e.example/d.png)' '' '![r]' '' '[r]:' '  <https://e.example/b.png>' \
  '' '[l](https://e.example/c)' > "$MD_SAMPLE_IN"
printf '%s\n' \
  '![x](https://e.example/a.png)____' '' '![z](https\://e.example/d.png)' '' '![r]' '' '[r]:' '__<https://e.example/b.png>' \
  '' '[l](https://e.example/c)' '<img_src="https://e.example/a.png">' '<img_src="https\://e.example/d.png">' '<img_src="https://e.example/d.png">' '<img_src="https://e.example/b.png">' '<a_href="https://e.example/d.png">' > "$MD_SAMPLE_RAW"
md_selftest "markdown の画像と参照定義" ""
printf '%s\n' \
  '![a](< https://e.example/a.png>)' '' '![b](< a b> "t")' '' '![c](' '< https://e.example/c.png>)' '' '[r]: < https://e.example/d.png>' '' '![d][r]' '' \
  '![e](< https://e.example/e.png' '>)' '' '![g](< a https://e.example/g.png>)' > "$MD_SAMPLE_IN"
printf '%s\n' \
  '![a](<_https://e.example/a.png>)' '' '![b](<_a_b>_"t")' '' '![c](' '<_https://e.example/c.png>)' '' '[r]:_<_https://e.example/d.png>' '' '![d][r]' '' \
  '![e](<_https://e.example/e.png' '>)' '' '![g](<_a_https://e.example/g.png>)' \
  '<img_src="_https://e.example/a.png">' '<img_src="_a_b">' '<img_src="_https://e.example/c.png">' '<img_src="_https://e.example/e.png">' '<img_src="_a_https://e.example/g.png">' \
  '<img_src="_https://e.example/d.png">' > "$MD_SAMPLE_RAW"
md_selftest "山括弧の destination (先頭の空白・次の行・閉じの > が次の行・空白を含む中身・参照定義)" ""
MD_C1="$(printf '\001')"
printf '%s\n' "![f](<$MD_C1 https://e.example/f.png> \"t\")" > "$MD_SAMPLE_IN"
printf '%s\n' "![f](<${MD_C1}_https://e.example/f.png>_\"t\")" "<img_src=\"${MD_C1}_https://e.example/f.png\">" > "$MD_SAMPLE_RAW"
md_selftest "山括弧の destination (先頭が制御文字と空白)" ""
printf '%s\n' \
  '[x](javascript\:a(1))' '' '[x]: java&#115;cript\:b' '' '[y](a\-b.html)' '' '> [z](' '> javascript\:c)' > "$MD_SAMPLE_IN"
printf '%s\n' \
  '[x](javascript\:a(1))' '' '[x]:_java&#115;cript\:b' '' '[y](a\-b.html)' '' '>_[z](' '>_javascript\:c)' \
  '<a_href="javascript:a(1">' '<a_href="java&#115;cript:b">' '<a_href="a-b.html">' '<a_href="javascript:c">' > "$MD_SAMPLE_RAW"
md_selftest "destination のバックスラッシュ (次の行の > の後ろも)" ""
printf '\357\273\277# t\n\n`x`\n' > "$MD_SAMPLE_IN"
printf '\357\273\277# t\n\n`x`\n' > "$MD_SAMPLE_RAW"
md_selftest "BOM は dead (行頭の BOM を壊さない)" ""

# 7b'. markdown の属性リスト構文の検査 (下の 8b'' の (続き 3) が使う) の部品。kramdown・Python-Markdown (attr_list)・markdown-it-attrs・Pandoc は { } の中の key=value を
#   要素の属性にし、Pandoc はコードの直後の {=html} (raw 属性) をそのまま HTML にする。MultiMarkdown 6 と Pandoc (mmd_link_attributes。-f markdown_mmd に入っている) は波括弧を使わず、
#   参照定義とインラインのリンク先の後ろの key=value を属性にする。renderer ごとにコードの扱いも違うので、コードの除去はせず、生の行を見る。
#   1 つの awk プログラム (MD_ATTR_AWK) が次の規則のどれかに当たる最小の行番号を出す (無ければ何も出さない)。違反の行は、既存の規則と同じく 1 件だけ報告する。
#   (i)   { の直後が : (kramdown の IAL・ALD・拡張は全て { : で始まる)
#   (iii) 1 行の中で、{ の後ろに } 以外のバイトが続き、= が来て、} 以外のバイトが続き、} が来る (値の中の { では止まらない: { onclick=x//{ })
#   (M)   { の後ろに、{ } " ' ` ( [ ; < のどれでもないバイトだけが続いて = が来る。改行はまたいでよいが、空行 (空白・TAB・CR だけの行) はまたがない。違反の行は { のある行。
#         Pandoc の属性は { と最初の = の間に識別子・#id・.class・- と空白 (改行は 1 つずつ) しか置けず、(M) はその必要条件を広げた (過大側の) 規則で、閉じの } を要らない
#         ({onclick=x を次の行の } で閉じる形も拾う)。{= (Pandoc の raw 属性) も含む。
#   (R)   波括弧のない属性。識別子 = 先頭が ASCII の英字・_・0x80 以上のバイト、続きがそれに ASCII の数字・- : . を足したもの。識別子の直後の = までで当たり (値は見ない)。
#         (R) は renderer の字句解析を真似ない。真似た規則は「renderer より早く読むのをやめる」方向に外れてきたので、曖昧な所は両方の読み方を調べ、読むのをやめる条件を最小にしてある。
#         MultiMarkdown 6 と Pandoc の HTML 出力に対する差分 fuzz (入力の目印の属性が出力の開始タグに現れるなら、この awk が必ず当たる) で確かめ、反例から入れた細部には下で理由を書いた。
#         (Ra) 参照定義: 行頭の UTF-8 BOM (3 バイト。renderer は先頭の BOM を捨てる)・空白・TAB・> ・箇条書きや番号の印の並び (Pandoc は list item・定義リスト・脚注の本体の中でも定義を読む: - + * : ~ # @ ( ) . 、
#              英数字の後ろの . か ) 、[^…]: を並べてよい) の後ろに [ ラベル ]: が来る行 (ラベルは ^ で始まらない = 脚注は除く。ラベルの中の ] は直前が \ のときか、対になる [ があるときだけ許す。Pandoc は入れ子の [ ] のラベルを読む)。
#              ラベルの後ろの行の残り全体を調べ、destination を読み飛ばさない (Pandoc は最初の語が 名前=値 ならそれを属性にし、destination を空にする。MultiMarkdown は (t)名前=… の (t) を title と読む)。
#              行頭か、空白・> ・" ・' ・) の直後に識別子 = があれば当たり ("t"onerror=…、(t)onerror=…、<x>onerror=… を MultiMarkdown が読む)。
#              次の行から次の空行か次の参照定義の行 (その行は単独で調べる) の手前までの継続行 (Pandoc は属性を次の行にも書ける) も同じ。
#              prefix に箇条書き・引用・定義リスト・脚注の印がある定義は、空行のあとの字下げした行も続きとして読む (list item の中)。ラベルの後ろが空の定義は、空行を越えて次の非空行まで読む (Pandoc は空の destination のあとの属性を次の段落に書ける)。
#              違反の行は当たった行。
#         (Rb) インラインのリンク先 (MultiMarkdown は ![i](x.png "t" onerror=…) の属性を読み、次の行にまたがってもよい): ]( の後ろを語ごとに読み、状態を 2 つ持つ (曖昧な所で 2 通りの読みを並べるため)。
#              destination は対になる ( ) と \( \) を含められる語、または < … > (MultiMarkdown は < の後ろか < … > の中に空白があると < を含む語を destination と読み、空の <> も語に含めるので、< … > と普通の語の 2 通りを調べる)。
#              destination が行末で終わっていて次の行の最初の語が 識別子 = なら当たり (MultiMarkdown は行末の ]( のあとの属性を読む)。
#              destination の中の " ' は、title の始まりと destination の一部の 2 通りで読む (MultiMarkdown は src に引用符をそのまま出すので "名前=… は属性になる。\ は捨てる)。
#              その後ろは ) (\) は閉じない) まで、" … " ' … ' ( … ) を同じ行の中で title として飛ばし (閉じない引用符・括弧は普通の文字)、その他の語は識別子 = で始まれば当たり。
#              title・< … > の中身も、先頭と、空白・> ・" ・' ・) の直後に識別子 = があれば当たり (MultiMarkdown は title・src の引用符を出力で閉じないので、中から属性が出る)。title の数は数えない。
#              属性でない語に出会うとそこで終わる (MultiMarkdown と Pandoc は属性でない語の後ろの属性を読まない。差分 fuzz で確認済み。外すと ]( で始まる文章が段落の終わりまで読まれて、この文書自身が過検出になる)。
#              空行で打ち切る。違反の行は当たった行。
#   (M) の状態は 1 つだけで足りる: 次の { は前の走査の停止バイトなので、走査は同時に 2 つ走らない。最小の行が確定したら (走査中の { が無いか、その行が最小より後なら) 読むのをやめる。
#   (R) の継続行・インラインの走査が持つ hit は常に今の行以降で、確定した最小の行より前にはならないので、この条件には入れない。
#   識別子は否定の括弧式 (ASCII の非識別子バイト以外) で書く: 0x80 以上のバイトを範囲で書くと awk ごとに扱いが違うため。
#   語ごとに読む (Rb) では、行頭に固定した match で失敗しうるものを使わない: BSD awk は失敗した固定 match でも行の残りを全部走査し、長い行で 2 乗の時間になる。必ず成功する match (識別子の長さ) と substr で調べる。
#   awk は LC_ALL=C。BSD awk / gawk / mawk のどれでも同じ結果になる機能だけで書く (interval 式なし。長い行でも文字ごとには回らず、index と match で先へ飛ぶ)。
#   md_attr_run は md_strip_run と同じ形 (awk の失敗は内部エラー)。ファイルは標準入力から渡す (awk は a=b.md のようなオペランドを変数代入として読むため)。
MD_ATTR_AWK='
BEGIN {
  dq = "\""; sq = sprintf("%c", 39)
  STOP = "[[{}" dq sq "`(;<=]"
  NIC = "]\001-\037\177 !" dq "#$%&" sq "()*+,/;<=>?@[\\\\^`{|}~"
  NIS = "]\001-\037\177 !" dq "#$%&" sq "()*+,/0-9:;<=>?@[\\\\^`{|}~.-"
  ID = "[^" NIS "][^" NIC "]*="
  IDRUN = "^[^" NIC "]*"
  IDS1 = "^[^" NIS "]"
  RB = "[ \t>" dq sq ")]\\\\*" ID
  DEST = "^([^ \t()" dq sq "\\\\]|\\\\[()]|\\\\)*"
  PFX = "^([ \t>*+:~#@().-]|\357\273\277|[0-9A-Za-z]+[.)]|\\[\\^[^]]*\\]:)*\\["
  WORD = "^([^ \t()" dq sq "\\\\]|\\\\[()]|\\\\)+"
  best = 0; act = 0; actstart = 0; rd = 0; rdc = 0
  ia[0] = 0; ia[1] = 0; st[0] = 0; st[1] = 0; fl[0] = 0; fl[1] = 0
}
function hit(n) { if (best == 0 || n < best) best = n }
function idhit(x,   k) {
  while (substr(x, 1, 1) == "\\") x = substr(x, 2)
  match(x, IDRUN)
  k = RLENGTH
  return k > 0 && substr(x, k + 1, 1) == "=" && match(substr(x, 1, 1), IDS1) > 0
}
function rh(x) { return idhit(x) || match(x, RB) > 0 }
function mach(k, w,   c, q, d, p, r) {
  while (ia[k] && w != "") {
    if (k == 1) {
      d = length(w) * 2 + st[1]
      if (vis[d] == NR) { ia[1] = 0; break }
      vis[d] = NR
    }
    match(w, /^[ \t]*/)
    if (RLENGTH > 0) w = substr(w, RLENGTH + 1)
    if (w != "") {
      c = substr(w, 1, 1)
      if (c == ")") { ia[k] = 0; w = substr(w, 2) }
      else if (st[k] == 0) {
        if (fl[k] && idhit(w)) hit(NR)
        fl[k] = 0
        q = 0
        if (c == "<") q = index(w, ">")
        if (q > 0) {
          if (match(substr(w, 1, q), RB) > 0) hit(NR)
          if (k == 0 && ia[1] == 0) {
            r = substr(w, 2)
            match(r, DEST)
            r = substr(r, RLENGTH + 1)
            if (r != substr(w, q + 1)) {
              ia[1] = 1; st[1] = 1; fl[1] = 0
              mach(1, r)
            }
          }
          w = substr(w, q + 1)
        } else {
          d = 0
          while (w != "") {
            match(w, DEST)
            if (RLENGTH > 0) w = substr(w, RLENGTH + 1)
            c = substr(w, 1, 1)
            if (c == "(") { d++; w = substr(w, 2) }
            else if (c == ")" && d > 0) { d--; w = substr(w, 2) }
            else if (c == dq || c == sq) {
              if (k == 0 && ia[1] == 0 && index(substr(w, 2), c) > 0) {
                ia[1] = 1; st[1] = 1; fl[1] = 0
                mach(1, w)
              }
              w = substr(w, 2)
              if (idhit(w)) hit(NR)
            }
            else break
          }
        }
        st[k] = 1
      }
      else {
        if (idhit(w)) hit(NR)
        if (c == dq || c == sq) {
          q = index(substr(w, 2), c)
          if (idhit(substr(w, 2)) || (q > 0 && match(substr(w, 2, q - 1), RB) > 0)) hit(NR)
          w = (q > 0) ? substr(w, q + 2) : substr(w, 2)
        }
        else if (c == "(") {
          q = index(w, ")")
          if (idhit(substr(w, 2)) || (q > 0 && match(substr(w, 2, q - 2), RB) > 0)) hit(NR)
          w = (q > 0) ? substr(w, q + 1) : substr(w, 2)
        }
        else {
          match(w, WORD)
          w = substr(w, RLENGTH + 1)
          ia[k] = 0
        }
      }
    }
    if (!ia[k] && w != "") {
      p = index(w, "](")
      if (p > 0) { w = substr(w, p + 2); ia[k] = 1; st[k] = 0; fl[k] = 0 }
      else w = ""
    }
  }
}
function lblok(l,   d, m, c) {
  d = 0
  while ((m = match(l, /\[|\]/)) > 0) {
    c = substr(l, m, 1)
    if (m == 1 || substr(l, m - 1, 1) != "\\") {
      if (c == "[") d++
      else if (--d < 0) return 0
    }
    l = substr(l, m + 1)
  }
  return d == 0
}
{
  s = $0
  if (s ~ /^[ \t\r]*$/) { act = 0; rd = (rd == 3) ? 3 : ((rd > 0 && rdc) ? 2 : 0); ia[0] = 0; ia[1] = 0; st[0] = 0; st[1] = 0 }
  else {
    if (index(s, "{:") > 0) hit(NR)
    t = s
    while ((p = index(t, "{")) > 0) {
      t = substr(t, p + 1)
      q = index(t, "}")
      if (q == 0) break
      if (index(substr(t, 1, q - 1), "=") > 0) { hit(NR); break }
      t = substr(t, q + 1)
    }
    u = s
    if (act) {
      m = match(u, STOP)
      if (m == 0) u = ""
      else {
        c = substr(u, m, 1)
        act = 0
        if (c == "=") { hit(actstart); u = "" }
        else if (c == "{") u = substr(u, m)
        else u = substr(u, m + 1)
      }
    }
    while (u != "" && (p = index(u, "{")) > 0) {
      u = substr(u, p + 1)
      m = match(u, STOP)
      if (m == 0) { act = 1; actstart = NR; break }
      c = substr(u, m, 1)
      if (c == "=") { hit(NR); break }
      if (c == "{") u = substr(u, m)
      else u = substr(u, m + 1)
    }
    isrd = 0
    if (match(s, PFX) > 0) {
      m = RLENGTH
      r = substr(s, m + 1)
      p = index(r, "]:")
      if (p > 0 && substr(r, 1, 1) != "^" && lblok(substr(r, 1, p - 1))) {
        isrd = 1
        rdc = match(substr(s, 1, m - 1), /[-+*:~#@()>.0-9A-Za-z]/) > 0
        r = substr(r, p + 2)
        if (rh(r)) hit(NR)
        rd = (r ~ /^[ \t\r]*$/) ? 3 : 1
      }
    }
    if (!isrd && rd > 0) {
      if (rd == 2 && s !~ /^[ \t]/) rd = 0
      else {
        rd = 1
        if (rh(s)) hit(NR)
      }
    }
    if (ia[1]) { if (st[1] == 0) fl[1] = 1; mach(1, s) }
    if (ia[0]) { if (st[0] == 0) fl[0] = 1; mach(0, s) }
    else {
      p = index(s, "](")
      if (p > 0) { ia[0] = 1; st[0] = 0; fl[0] = 0; mach(0, substr(s, p + 2)) }
    }
  }
  if (best > 0 && (!act || actstart >= best)) exit
}
END { if (best > 0) print best }
'
MD_ATTR_IN="$TMPDIR_CHECK/md-attr-in.txt"
MD_ATTR="$TMPDIR_CHECK/md-attr.txt"

# md_attr_run <検査名> <入力> <出力>: MD_ATTR_AWK で入力を調べ、最小の違反の行番号を出力へ書く (違反なしは空)。awk の失敗は内部エラー。
md_attr_run() {
  _ma_st=0
  LC_ALL=C awk "$MD_ATTR_AWK" 2> "$TMPDIR_CHECK/tool.err" < "$2" > "$3" || _ma_st=$?
  if [ "$_ma_st" -ne 0 ]; then
    tool_error "$1" awk "$_ma_st" "$TMPDIR_CHECK/tool.err"
  fi
}

# 自己テスト: 固定の入力 ($MD_ATTR_IN) を調べて、期待する行番号 (違反なしは空) と比べる。一致しなければ検査を続けない。
md_attr_selftest() { # $1 = 名前, $2 = 期待する行番号
  md_attr_run "markdown の属性リスト構文の自己テスト ($1)" "$MD_ATTR_IN" "$MD_ATTR"
  _ma_got=""
  if [ -s "$MD_ATTR" ]; then
    IFS= read -r _ma_got < "$MD_ATTR"
  fi
  if [ "$_ma_got" != "$2" ]; then
    fail "内部エラー: markdown の属性リスト構文の自己テスト ($1) が期待と一致しません (この環境の awk では属性リスト構文を正しく扱えず、検査を行えません)"
  fi
}
MD_CR="$(printf '\r')"
printf '%s\n' 'Hello' 'use {n,m} and ${VAR} and { } and f(x) = {1, 2} and a = b' '' 'x = {' '  1' '}' '{' '  "a": "b=c"' '}' '日本語 {あ} と' > "$MD_ATTR_IN"
md_attr_selftest "違反なし (= の無い { } ・ = が } の後ろ・ = の前に引用符・閉じる複数行の {)" ""
printf '%s\n' 'a' 'b {: c' > "$MD_ATTR_IN"
md_attr_selftest "規則 (i)" "2"
printf '%s\n' 'a' '{"a"="b{" }' > "$MD_ATTR_IN"
md_attr_selftest "規則 (iii) (値の中の { の後ろにも = と } が続く)" "2"
printf '%s\n' 'x' '{ "a" = "b" }' > "$MD_ATTR_IN"
md_attr_selftest "規則 (iii) (= の前に引用符)" "2"
printf '%s\n' 'a' 'b {' '  x=1' > "$MD_ATTR_IN"
md_attr_selftest "規則 (M) (改行をまたぐ。違反の行は { の行)" "2"
printf '%s\n' '{onclick=alert(1)' '}' > "$MD_ATTR_IN"
md_attr_selftest "規則 (M) (閉じの } が次の行)" "1"
printf '%s\n' 'a{=html}' > "$MD_ATTR_IN"
md_attr_selftest "規則 (M) ({= )" "1"
printf '%s\n' 'あ {日本語 y=1' > "$MD_ATTR_IN"
md_attr_selftest "規則 (M) (非 ASCII のバイトは停止バイトでない)" "1"
printf '%s\n' 'x {' '' 'a=1' > "$MD_ATTR_IN"
md_attr_selftest "空行 (空の行) で走査が終わる" ""
printf '%s\n' 'x {' "$TB $TB" 'a=1' > "$MD_ATTR_IN"
md_attr_selftest "空行 (空白と TAB だけの行) で走査が終わる" ""
printf '%s\n' "x {$MD_CR" "$MD_CR" 'a=1' > "$MD_ATTR_IN"
md_attr_selftest "空行 (CR だけの行) で走査が終わる" ""
for _ma_o in '\175' '\042' '\047' '\140' '\050' '\133' '\073' '\074'; do
  _ma_b="$(printf "$_ma_o")"
  printf '%s\n' "x {a${_ma_b}b=1" > "$MD_ATTR_IN"
  md_attr_selftest "停止バイト $_ma_o (同じ行)" ""
  printf '%s\n' 'x {a' "${_ma_b}b=1" > "$MD_ATTR_IN"
  md_attr_selftest "停止バイト $_ma_o (次の行の先頭)" ""
done
printf '%s\n' 'x {a{b=1' > "$MD_ATTR_IN"
md_attr_selftest "停止バイト { (次の { が新しい走査を始める)" "1"
printf '%s\n%s' 'a' 'b {c=1' > "$MD_ATTR_IN"
md_attr_selftest "最後の行に改行が無い ((M))" "2"
printf '%s\n%s' '{' 'a=1' > "$MD_ATTR_IN"
md_attr_selftest "最後の行に改行が無い (走査が最後の行で終わる)" "1"
printf '%s\n%s' 'a' 'b{:' > "$MD_ATTR_IN"
md_attr_selftest "最後の行に改行が無い ((i))" "2"
printf '%s\n' 'x {' 'a=1' 'q{:' > "$MD_ATTR_IN"
md_attr_selftest "最小の行 ((M) が後の (i) より前)" "1"
printf '%s\n' '{' 'a {x=1}' > "$MD_ATTR_IN"
md_attr_selftest "前の走査は次の { で止まる" "2"
printf '%s\n' 'q{:' '{' 'a=1' > "$MD_ATTR_IN"
md_attr_selftest "最小の行 ((i) が後の (M) より前)" "1"
md_attr_case() { # $1 = 名前, $2 = 期待する行番号, 残り = 入力の行
  _mc_n="$1"; _mc_e="$2"; shift 2
  printf '%s\n' "$@" > "$MD_ATTR_IN"
  md_attr_selftest "$_mc_n" "$_mc_e"
}
MD_SQ="$(printf '\047')"
md_attr_case "規則 (Ra) (属性の行)" "3" '![i][r]' '' '[r]: x.png onerror=alert(1)'
md_attr_case "規則 (Ra) (title の後ろ)" "2" 'a' '[r]: x.png "t" onerror=alert(1)'
md_attr_case "規則 (Ra) (title が ' ')" "2" 'a' "[r]: x.png ${MD_SQ}t${MD_SQ} a=1"
md_attr_case "規則 (Ra) (title が ( ))" "2" 'a' '[r]: x.png (t) a=1'
md_attr_case "規則 (Ra) (区切りが TAB)" "1" "[r]: x.png${TB}onerror=alert(1)"
md_attr_case "規則 (Ra) (< > の destination の後ろ)" "1" '[r]: <https://example.com/x.png> onerror=alert(1)'
md_attr_case "規則 (Ra) (< > の直後)" "1" '[r]: <https://example.com/x.png>onerror=alert(1)'
md_attr_case "規則 (Ra) (title の閉じ引用符の直後)" "2" 'a' '[r]: x.png "t"onerror=alert(1)'
md_attr_case "規則 (Ra) (title の閉じ括弧の直後)" "2" 'a' '[r]: x.png (t)onerror=alert(1)'
md_attr_case "規則 (Ra) (属性が 2 つ・大文字)" "1" '[r]: x.png width=1 ONERROR=alert(1)'
md_attr_case "規則 (Ra) (名前に - : . _)" "1" '[r]: x.png data-a:b.c_d=1'
md_attr_case "規則 (Ra) (名前が非 ASCII のバイトで始まる)" "1" '[r]: x.png 日本語=1'
md_attr_case "規則 (Ra) (ラベルに空白)" "1" '[a b]: x.png a=1'
md_attr_case "規則 (Ra) (ラベルの \])" "1" '[a\]b]: x.png a=1'
md_attr_case "規則 (Ra) (ラベルが入れ子の [ ])" "1" '[a [b] c]: x.png a=1'
md_attr_case "規則 (Ra) (ラベルの [ が閉じない)" "" '[a [b]: x.png a=1'
for _ma_p in '> ' '> > ' '- ' '* ' '+ ' '1. ' '12) ' 'a. ' '(1) ' '#. ' '(@) ' ': ' '~ ' '   ' "$TB" '[^1]: ' '- - '; do
  md_attr_case "規則 (Ra) (行頭の印 [$_ma_p])" "1" "${_ma_p}[r]: x.png a=1"
done
md_attr_case "規則 (Ra) (先頭の UTF-8 BOM)" "1" "$(printf '\357\273\277')[r]: x.png a=1"
md_attr_case "規則 (Ra) (継続行)" "2" '[r]: x.png' '    onerror=alert(1)'
md_attr_case "規則 (Ra) (継続行の > の直後)" "3" '> [r]: x.png' '> y' '>onerror=alert(1)'
md_attr_case "規則 (Ra) (継続行が行頭から)" "2" '[r]: x.png "t"' 'onerror=alert(1)'
md_attr_case "規則 (Ra) (継続行は何行でも続く)" "4" '[r]: x.png' 'a b' 'c d' 'onload=alert(1)'
md_attr_case "規則 (Ra) (destination が次の行)" "2" '[r]:' 'x.png onerror=alert(1)'
md_attr_case "規則 (Ra) (destination が次の行、> と空白の後ろ)" "2" '> [r]:' '> x.png onerror=alert(1)'
md_attr_case "規則 (Ra) (次の行の最初の語が属性: Pandoc は destination を空にする)" "2" '[r]:' 'onerror=alert(1)'
md_attr_case "規則 (Ra) (destination が次の行、その後ろの継続行)" "3" '[r]:' 'x.png' 'onerror=alert(1)'
md_attr_case "規則 (Ra) (destination が空の定義は空行を越えて次の非空行まで読む)" "3" '[r]:' '' 'onerror=alert(1)'
md_attr_case "規則 (Ra) (継続行は空行で終わる)" "" '[r]: x.png' '' 'a=b'
md_attr_case "規則 (Ra) (継続行は空白と TAB だけの行で終わる)" "" '[r]: x.png' "$TB $TB" 'a=b'
md_attr_case "規則 (Ra) (継続行は CR だけの行で終わる)" "" '[r]: x.png' "$MD_CR" 'a=b'
md_attr_case "規則 (Ra) (次の定義は単独で調べる: destination だけの行は違反でない)" "" '[r]: x.png' '[s]: https://example.com/?q=1' '[t]: x.png "t"'
md_attr_case "規則 (Ra) (最初の語が 名前=値 なら属性: Pandoc)" "1" '[r]: a=b'
md_attr_case "規則 (Ra) (最初の語が属性で destination が後ろ)" "1" '[r]: zz=1 x.png'
md_attr_case "規則 (Ra) (title の (t) の後ろが属性で destination が無い)" "1" '[r]: (t)onerror=alert(1)'
md_attr_case "規則 (Ra) (引用符の後ろの \ は捨てられる: src に引用符が出る)" "1" '[r]: "\a=1'
md_attr_case "規則 (Ra) (箇条書きの中の定義は空行のあとの字下げした行も読む)" "3" '- [r]: x.png' '' '  a=1'
md_attr_case "規則 (Ra) (箇条書きの中の destination が空の定義)" "3" '- [r]:' '' '  onerror=alert(1)'
md_attr_case "規則 (Ra) (箇条書きの中でも字下げの無い行は読まない)" "" '- [r]: x.png' '' 'a=1'
md_attr_case "規則 (Ra) (箇条書きの外の定義は空行で終わる)" "" '[r]: x.png' '' '  a=1'
md_attr_case "規則 (Ra) (次の定義の行の属性)" "2" '[r]: x.png' '[s]: y.png a=1'
md_attr_case "規則 (Ra) (次の定義の継続行)" "3" '[r]: x.png' '[s]: y.png' 'a=b'
md_attr_case "規則 (Ra) (脚注は定義でない)" "" '[^1]: a footnote with a=b and c=d' '[^2]: x.png a=1'
md_attr_case "規則 (Ra) (脚注の本体の中の定義)" "1" '[^1]: [r]: x.png a=1'
md_attr_case "規則 (Ra) (destination だけ・? # & の中の =)" "" '[r]: https://example.com/?a=b&c=d' '[r]: x.png?v=1' '[r]: page.html#a=b' '[r]: <https://example.com/?a=b>' '[s]: x.png "title"'
md_attr_case "規則 (Ra) (文中の [x]: y は定義でない)" "" 'text [x]: y a=b' 'See [docs][r] for a=b.' '' '[r]: guide.md'
md_attr_case "規則 (Ra) (= の前後に空白・識別子が無い・数字や - で始まる名前)" "" '[r]: x.png onerror = alert(1)' '[r]: x.png =1' '[r]: x.png 9a=1' '[r]: x.png -a=1'
md_attr_case "規則 (Ra) (] の後ろが : でない・ラベルの中の ])" "" '[r] x.png a=1' '[a](b) [c]: d a=1' '[a]b]: x.png a=1'
md_attr_case "規則 (Rb) (インライン)" "1" '![i](x.png onerror=alert(1))'
md_attr_case "規則 (Rb) (リンク)" "2" 'a' '[x](y.html onclick=alert(1))'
md_attr_case "規則 (Rb) (title の後ろ)" "1" '![i](x.png "t" onerror=alert(1))'
md_attr_case "規則 (Rb) (title が ' ')" "2" 'a' "![i](x.png ${MD_SQ}t${MD_SQ} a=1)"
md_attr_case "規則 (Rb) (title が ( ))" "2" 'a' '![i](x.png (t) a=1)'
md_attr_case "規則 (Rb) (title の閉じ引用符の直後)" "2" 'a' '![i](x.png "t"a=1)'
md_attr_case "規則 (Rb) (title の閉じ括弧の直後)" "2" 'a' '![i](x.png (t)a=1)'
md_attr_case "規則 (Rb) (title の中の ))" "1" '[x](y "t)" onerror=alert(1))'
md_attr_case "規則 (Rb) (次の行)" "2" '![i](x.png' 'onerror=alert(1))'
md_attr_case "規則 (Rb) (次の行、title の後ろ)" "2" '![i](x.png "t"' 'onerror=alert(1))'
md_attr_case "規則 (Rb) (title は行をまたがない: 閉じない引用符は普通の文字で、語で終わる)" "" '![i](x.png "t' 'u" a=1)'
md_attr_case "規則 (Rb) (空行で終わる)" "" '![i](x.png' '' 'onerror=alert(1))'
md_attr_case "規則 (Rb) (閉じた後ろの = は違反でない)" "" '[x](y) a=b' '[x](y "t") a=b' 'c=d' '[x](y (t)) e=f'
md_attr_case "規則 (Rb) (最初の語は destination)" "" '[x](a=b)' '[x](https://example.com/?a=b&c=d)' '[x](<a=b>)'
md_attr_case "規則 (Rb) (閉じた後ろの 2 つ目のリンク)" "1" '[x](y) [z](w a=1)'
md_attr_case "規則 (Rb) (属性でない語の後ろの = は違反でない)" "" '![i](x.png a b onerror=alert(1))' '![i](x.png "t" junk onerror=alert(1))' '![i](x.png width onerror=alert(1))'
md_attr_case "規則 (Rb) (title は何個あっても読み続ける)" "2" 'a' '![i](x.png "t" "u" onerror=alert(1))'
md_attr_case "規則 (Rb) (属性でない語の後ろの 2 つ目のリンク)" "1" '[x](y junk) [z](w a=1)'
md_attr_case "規則 (Rb) (destination に括弧)" "1" '![i](x(1).png onerror=alert(1))'
md_attr_case "規則 (Rb) (destination が < > で、その直後)" "1" '![i](<https://example.com/x.png>onerror=alert(1))'
md_attr_case "規則 (Rb) (空の title の後ろ)" "1" '![i](x.png "" onerror=alert(1))'
md_attr_case "規則 (Rb) (属性が複数・値に空白)" "1" '![i](x.png "t" width="1 2" onerror=alert(1))'
md_attr_case "規則 (Rb) (属性が次の行・destination の次の行)" "2" '![i](x.png' '  onerror=alert(1))'
md_attr_case "規則 (Rb) (title の ( が閉じなくても、最初の ) までの中身を調べる)" "1" '![i](x.png (t onerror=alert(1))'
md_attr_case "規則 (Rb) (destination が行末で、次の行の最初の語が属性)" "2" '![i](' 'onerror=alert(1))'
md_attr_case "規則 (Rb) (リンクで destination が行末)" "3" 'a' '[x](' 'a=1)'
md_attr_case "規則 (Rb) (行末の ]( の次の行の destination は属性でない)" "" '![i](' 'x.png)' 'a=1'
md_attr_case "規則 (Rb) (destination の中の \) は閉じない)" "1" '![i](\) a=1)'
md_attr_case "規則 (Rb) (destination の後ろの \) は属性でない語で、そこで終わる)" "" '![i](x.png \) a=1)'
md_attr_case "規則 (Rb) (閉じない < の destination)" "1" '![i](< a=1)'
md_attr_case "規則 (Rb) (空の <> が語に含まれる)" "1" '[x](<>g a=1)'
md_attr_case "規則 (Rb) (< > の中に空白があると < だけが destination)" "1" '![i](< ()a=1>)'
md_attr_case "規則 (Rb) (引用符で始まる destination: src に引用符が出る)" "1" '![i]("a=1)'
md_attr_case "規則 (Rb) (引用符の中から属性が出る)" "1" '![i]("onerror=alert(1)")'
md_attr_case "規則 (Rb) (title の中から属性が出る)" "1" '![i](x.png ("a=1))'
md_attr_case "規則 (Rb) (引用符の直前の \ は捨てられる)" "1" '![i]("\a=1)'
md_attr_case "規則 (Rb) (destination の中の引用符は title の始まりでも destination の一部でもよい)" "1" "![i](\\\" ${MD_SQ}${MD_SQ}a=1\")"
md_attr_case "規則 (Rb) (リンクのあとの文章の引用符・括弧・= は違反でない)" "" "[a](b) it${MD_SQ}s \"q\" (x) y=1" "[a](b \"t\") ) (z) w=2 and ${MD_SQ}v=3${MD_SQ}"
md_attr_case "規則 (Rb) (文中の ]( は属性でない語で終わる)" "" 'a ](x) (y z) b=1' 'c ]( de fg h=1 i'
md_attr_case "最小の行 (規則 (R) の後ろに (i))" "1" '[r]: x.png a=1' 'q{:'
md_attr_case "最小の行 (規則 (i) の後ろに (R))" "1" 'q{:' '[r]: x.png a=1'
md_attr_case "最小の行 ((M) の走査は (R) の行の [ で止まる)" "2" '{' '[r]: x.png a=1' 'b=1'
md_attr_case "最小の行 ((M) が止まった後ろの (R))" "2" 'x {' '[r]: x.png a=1'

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
# 探索は 0 の scan_set (CSS と同じ)。一覧は $HTML_SCAN_LIST を使う。
# 一覧は引き続き未クォートで反復する (0 で、検査できない名前を弾いてあるので、空白・glob 文字を含まない)。
# official example HTML の有無は公式ルート側 ($HTML_OFFICIAL) だけで判定する (リポジトリ全体の分は数えない)。
if [ ! -s "$HTML_OFFICIAL" ]; then
  fail "official example HTML が見つかりません"
fi
# 拡張子が HTML でないファイルも、先頭が markup なら HTML として検査する (7a)。0 の sniff_list が作った一覧 ($SNIFF_LIST) を分類する。
sniff_classify
sort_union "HTML 検査対象の和集合" "$HTML_LIST" "$HTML_SCAN_LIST" "$SNIFF_HTML"
HTML_FILES="$(cat "$HTML_LIST")"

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
  nul_check "HTML の NUL バイト" "$f"
  decode_run "HTML の文字参照デコード" 1 0 "$f" "$HTML_DEC"
  flatten_run "HTML の正規化" "$HTML_DEC" "$HTML_FLAT"
  decode_run "HTML の文字参照・CSS エスケープデコード" 1 1 "$f" "$HTML_DEC"
  flatten_run "HTML の正規化 (CSS エスケープ解釈後)" "$HTML_DEC" "$HTML_FLAT_CSS"
done

# markdown (7b): コードを空白にしたコピーを、HTML のファイルと同じ手順 (デコード → 1 行化) で同じ 2 つのコピーへ追記する。
# markdown に raw HTML は置かせない (規則 H) ので、ここで fail にする。以降の HTML 検査は、画像と destination の合成行と、
# コードの外のテキスト (javascript: 等) を見る。探索は 0 の md_set (公式ルートと、内容判定と同じ prune のリポジトリ全体)。
# 一覧は未クォートで反復する (0 で、検査できない名前を弾いてあるので、空白・glob 文字を含まない)。
MD_FILES="$(cat "$MD_LIST")"
for f in $MD_FILES; do
  nul_check "markdown の NUL バイト" "$f"
  md_strip_run "markdown のコード除去" "$f" "$MD_STRIPPED"
  if [ -s "$MD_FLAG" ]; then
    IFS= read -r MD_HLINE < "$MD_FLAG"
    fail "raw HTML found in markdown: $f:$MD_HLINE"
  fi
  decode_run "markdown の文字参照デコード" 1 0 "$MD_STRIPPED" "$HTML_DEC"
  flatten_run "markdown の正規化" "$HTML_DEC" "$HTML_FLAT"
  decode_run "markdown の文字参照・CSS エスケープデコード" 1 1 "$MD_STRIPPED" "$HTML_DEC"
  flatten_run "markdown の正規化 (CSS エスケープ解釈後)" "$HTML_DEC" "$HTML_FLAT_CSS"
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
  _first="[\"']?$HWC$_u"
  _cand_d="\"[^\"]*(,[[:space:]]+|[[:space:]][^[:space:],\"]*,)$HWC$_u"
  _cand_s="'[^']*(,[[:space:]]+|[[:space:]][^[:space:],']*,)$HWC$_u"
  _ping_d="\"[^\"]*[[:space:]]$HC$_u"
  _ping_s="'[^']*[[:space:]]$HC$_u"
  _arc_d="\"[^\"]*[[:space:],]$HWC$_u"
  _arc_s="'[^']*[[:space:],]$HWC$_u"
  _arc_u="(,|[^[:space:]>\"'][^[:space:]>]*,)$HC$_u"
  _val_d="\"[^\"]*;$HWC$_u"
  _val_s="'[^']*;$HWC$_u"
  _val_u="(;|[^[:space:]>\"'][^[:space:]>]*;)$HC$_u"
  printf '%s' "<[a-z][^[:space:]/>]*$HS+($H_ATTR)*((src|data|poster|action|formaction|background|codebase|classid|manifest|lowsrc|dynsrc|to|from|by)$HW=$HW$_first|(srcset|imagesrcset)$HW=$HW($_first|$_cand_d|$_cand_s)|(ping|attributionsrc)$HW=$HW($_first|$_ping_d|$_ping_s)|archive$HW=$HW($_first|$_arc_d|$_arc_s|$_arc_u)|values$HW=$HW($_first|$_val_d|$_val_s|$_val_u))"
}

# href / xlink:href は <a> と <area> の遷移リンクだけ remote を許可する (通常の
# <a href="https://..."> はランタイム資源ではない)。ERE には「a / area 以外」を書けないので、
# grep -o で一致した開始タグの断片を中間ファイルへ取り出し、<a / <area で始まるものを
# grep -v で除外する (パイプにせず、2 段とも終了状態を個別に見る)。
# (href を含む正規表現は ping 等の他属性を持たないため、a の別属性が除外に巻き込まれない)
res_nav_re() {
  printf '%s' "<[a-z][^[:space:]/>]*$HS+($H_ATTR)*(href|xlink:href)$HW=$HW[\"']?$HWC$1"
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
# どちらでもよい。引用符には文字参照 (H_QR。&quot; &apos; 等) も使える: ブラウザは属性値をデコードしてから CSS として読むので、
# style="…image-set(&quot;https://…&quot; 1x)" は属性自身の区切りと同じ種類でも文字列になる。関数の引数の途中にも参照の ; が現れる
# (image-set(url(&quot;a.png&quot;) 1x, &quot;//…&quot;)) ので、; { } を除く部分では参照を 1 つの塊として許す。
# 属性 walker を通るため、本文中の image-set("https://…") は対象外。
# title="url(https://…)" や data-bg="url(//…)" のような属性も違反になる (意図した過検出)。
# 関数名を列挙するのは CSS 側と同じ理由 (属性セレクタの文字列を持つ関数型擬似クラスを誤検出しない)。
res_url_re() {
  _uf="(url|src)\([[:space:]]*$H_Q?$HWC$1"
  _isd="(image-set|image|cross-fade)\(([^;{}\"]|$H_QR)*('|$H_QR)$HWC$1"
  _iss="(image-set|image|cross-fade)\(([^;{}']|$H_QR)*(\"|$H_QR)$HWC$1"
  _isu="(image-set|image|cross-fade)\(([^;{}[:space:]>]|$H_QR)*$H_Q$HWC$1"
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
H_REFV="[0-9.]+[[:space:];,]+(url$HW=$HW)?$H_Q?$HWC$H_URL_RP"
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
if gr "inline style の remote url()" -Ei 'style[[:space:]]*=[[:space:]]*(["'"'"'][^"'"'"']*|[^[:space:]>]*)url\([[:space:]]*'"$H_Q?$HC$H_FULL_R" "$HTML_FLAT" "$HTML_FLAT_CSS" > /dev/null; then
  fail "remote url() found in inline style of official examples"
fi

if gr "inline style の protocol-relative url()" -Ei 'style[[:space:]]*=[[:space:]]*(["'"'"'][^"'"'"']*|[^[:space:]>]*)url\([[:space:]]*'"$H_Q?$HC$H_FULL_P" "$HTML_FLAT" "$HTML_FLAT_CSS" > /dev/null; then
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

# inline style の値の中の、remote で始まる文字列 (url( / image-set( の外でも: --u:'https://…' に image-set(var(--u) 1x) が続くと画像を読み込む)。
# style 属性だけが対象 (他の属性の title="'https://example.com'" は通る)。文字列の引用符 = 属性が使っていない種類のリテラル、または文字参照 (H_QR)。
# 引用符の後ろは任意の空白 + remote の先頭形 (H_URL_RP)。引用符の直前 (空白を除く) の文字が = のものは除く (CSS 側の文字列の検査と同じ規則)。
# 属性の値は 3 通り: "…" (最初の文字列の前に、末尾が = でも空白でもない文字で終わる部分があるか、何もない)、'…' (同様)、引用符なし (空白・> を含められないので、
# 引用符の直前が = でないことは直前の 1 文字を見るだけ)。CSS エスケープを解釈したコピーも読む ('\68ttps://…' は CSS の文字列で https://… になる)。
# 過検出: style="content:'https://example.com'" のような、読み込みに使われない文字列も違反になる。
H_STYLE_STR="(\"([^\"]*[^\"=[:space:]])?$HW('|$H_QR)|'([^']*[^'=[:space:]])?$HW(\"|$H_QR)|([^[:space:]>\"'=]|[^[:space:]>\"'][^[:space:]>]*[^[:space:]>=])$H_Q)"
if gr "inline style の文字列の remote URL" -Ei "<[a-z][^[:space:]/>]*$HS+($H_ATTR)*style$HW=$HW$H_STYLE_STR$HWC$H_URL_RP" "$HTML_FLAT" "$HTML_FLAT_CSS" > /dev/null; then
  fail "remote URL string found in inline style of official examples"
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

if gr "data: URL の文書" -Ei "<(iframe|frame|object|embed)$HS+($H_ATTR)*(src|data)$HW=$HW[\"']?$HWC$H_DATA" "$HTML_FLAT" > /dev/null; then
  fail "data: URL document found in official examples"
fi

# 8b'. <link> の data: stylesheet は official examples に置かない (内容を検査できない)。
#    rel の値が stylesheet を空白区切りの token として含み (引用符あり・なし、大小文字は無視)、href の先頭が
#    data: (引用符内の先頭の空白は許可) の <link>。属性の順序はどちらでもよく、どちらも属性 walker で辿る。
#    <link rel=icon href="data:,"> や rel=stylesheetx は許可。
H_REL_Q="(\"([^\"]*[[:space:]])?stylesheet([[:space:]][^\"]*)?\"|'([^']*[[:space:]])?stylesheet([[:space:]][^']*)?')"
H_LINK_REL_A="rel$HW=$HW($H_REL_Q$HS*|stylesheet[[:space:]]+)"
H_LINK_REL_B="rel$HW=$HW($H_REL_Q|stylesheet([[:space:]>]|\$))"
H_LINK_HREF_A="href$HW=$HW[\"']?$HWC$H_DATA"
H_LINK_HREF_B="href$HW=$HW(\"$HWC$H_DATA[^\"]*\"$HS*|'$HWC$H_DATA[^']*'$HS*|$H_DATA[^[:space:]>]*[[:space:]]+)"
if gr "data: URL の stylesheet (rel が先)" -Ei "<link$HS+($H_ATTR)*$H_LINK_REL_A($H_ATTR)*$H_LINK_HREF_A" "$HTML_FLAT" > /dev/null \
  || gr "data: URL の stylesheet (href が先)" -Ei "<link$HS+($H_ATTR)*$H_LINK_HREF_B($H_ATTR)*$H_LINK_REL_B" "$HTML_FLAT" > /dev/null; then
  fail "data: URL stylesheet found in official examples"
fi

# 8b''. server-side include (<!--#include / <!--#exec 等) は official examples に置かない。サーバが取り込むファイルは
#    解決できず、exec はサーバでコマンドを実行する。<!--# の直後が ASCII 英字のとき違反 (大小文字は無視)。
#    <!-- #region -->、<!--# x -->、条件付きコメント <!--[if IE]> は許可。
if gr "server-side include" -Ei '<!--#[a-z]' "$HTML_FLAT" > /dev/null; then
  fail "server-side include directive found in official examples"
fi

# 8b''. (続き) server-side template tag は official examples に置かない。サーバが解釈するコードで、ここでは内容を検査できない。
#    (a) 正規化コピー上の <? と <% (リテラル): <?php … ?> / <?= … ?> / <% … %>。コード例の &lt;?php は < が
#        デコードされないので無害に残る。.html が <?xml 宣言で始まる場合もこの検査で fail になる (意図した動作)。
#    (b) HTML の検査対象 ($HTML_FILES。markdown は含まない。markdown は次の (c)) の生のテキストの {{ と {% と {# (Liquid / Jinja / Twig / Nunjucks / Go 等。
#        {# ... #} はコメントで出力から消えるので、<scr{# x #}ipt> は <script> に、on{##}error= は on 属性になる)。
#        テンプレートエンジンはソースを読むので、正規化・デコードしたコピーではなく生のファイルを見る
#        (コード例の &#123;&#123; は通る)。
if gr "server-side template tag" -E '<[?%]' "$HTML_FLAT" > /dev/null \
  || gr "server-side template 構文 ({{ / {% / {#)" -E '\{[{%#]' $HTML_FILES > /dev/null; then
  fail "server-side template tag found in official examples"
fi

# 8b''. (続き 2) markdown の {{ と {% と {#。(b) と同じ理由で生のテキストを見る。Jekyll (Liquid)・Eleventy・Hugo・Zola・MkDocs 等の静的サイト
#    生成ツールは markdown renderer の前に、ソースへテンプレートエンジンを走らせる。コードブロックの中も展開するので、
#    コードの除去はせず、散文・inline code・fenced code のどこでも { の直後が { % # のどれかなら違反 (最初の 1 件のパスと行番号を出す)。
#    表示したいときは、コードの外で &#123;&#123; と書く。/dev/null は、一覧が空でも grep が標準入力を読まず、
#    常にパスを出力するための追加のオペランド (-a: 不正なバイト列のファイルでも「Binary file matches」ではなく行を出させる)。
MD_TPL="$TMPDIR_CHECK/md-template.txt"
if gr "server-side template 構文 (markdown の {{ / {% / {#)" -anE '\{[{%#]' $MD_FILES /dev/null > "$MD_TPL"; then
  IFS= read -r MD_TLINE < "$MD_TPL"
  MD_TREST="${MD_TLINE#*:}"
  fail "server-side template tag found in markdown: ${MD_TLINE%%:*}:${MD_TREST%%:*}"
fi

# 8b''. (続き 3) markdown の属性リスト構文 (部品と自己テストは上の 7b')。kramdown (IAL・ALD・拡張)・Python-Markdown (attr_list。コロンなしの { onclick=x } も)・markdown-it-attrs・
#    Pandoc (属性と、コードの直後の {=html} という raw 属性) は、{ } の中の key=value を要素の属性にし、raw 属性は内容をそのまま HTML として出力する。
#    cmark-gfm はそれらを本文のままにするが、renderer は文書ごとに違うので、同じ文書が別の renderer で生きた on 属性・remote の src・style・<script> になる。
#    MultiMarkdown 6 と Pandoc (mmd_link_attributes) は波括弧を使わず、参照定義とインラインのリンク先の後ろの key=value を属性にする (引用符なしの on 属性・remote の srcset・style)。
#    既存の検査は引用符付きの on…="…" と javascript: を偶然拾うだけで、引用符なしの値・remote の src・style・raw 属性は拾えない。
#    コードかどうかも renderer ごとに違う (fenced code を持たない Python-Markdown、GFM でない kramdown) ので、(テンプレート構文と同じく) コードの除去はせず、
#    markdown の全ての行を生のまま見る。規則は 7b' の (i) (iii) (M) (R)。ファイルごとに awk を 1 回走らせ、一覧の最初のファイルの最小の行番号を 1 件だけ報告する。
#    表示したいときは、コードの外で &#123; と書く ((R) の等号は &#61;)。HTML のファイルは対象外 (HTML の属性は上の検査が見る)。
#    過大検出 (どれも違反になる。書き直す): (M) の形の { の後ろに = が来る文章 (引用符・括弧・; ・< ・波括弧を挟まない { … = … )、fence の中の波括弧のブロック (波括弧の行の次の行に = のある代入・
#    シェル関数の本文)、1 行の中の { } に = を含む CSS (alpha(opacity=50))・JSON の文字列・${X:=y}、{ = x }、見出しの {#id} (テンプレートのコメントとして先に失敗する)、
#    (R): 参照定義の title の中の「空白 名前=」・定義に見えるだけの行 (ラベルとコロンの後ろの文章に名前=)・定義の次の行 (空行なし) の文章や見出しの名前=・無害な width=40px・
#    MultiMarkdown が読まない形 (destination が行末で属性が次の行のインライン、次の行の title、閉じない括弧、インデントしたコードの中の定義)。
#    扱わないもの: 上の 5 つの renderer (kramdown・Python-Markdown・markdown-it-attrs・Pandoc・MultiMarkdown 6) 以外の拡張と、5 つの renderer の上記以外の記法。
for f in $MD_FILES; do
  md_attr_run "markdown の属性リスト構文" "$f" "$MD_ATTR"
  if [ -s "$MD_ATTR" ]; then
    IFS= read -r MD_ALINE < "$MD_ATTR"
    fail "attribute list syntax found in markdown: $f:$MD_ALINE"
  fi
done

# 8b'''. stylesheet の <link> の href は .css で終わること (? / # 以降と、引用符内の前後の空白は許容)。
#    rel が stylesheet を空白区切りの token として含み、href を持つ <link> だけが対象 (href なしや他の rel は無視)。
#    href が 2 つ以上ある stylesheet の <link> も違反: HTML parser は最初の href だけを使うので、どれかが .css で
#    終わっても、最初の href が .css とは限らない (<link rel=stylesheet href="zz.txt" href="ok.css">)。
#    nav_remote と同じ形: 開始タグを grep -o で 1 件ずつ中間ファイルへ取り出し (属性 walker で辿り、末尾の
#    属性・/ ・> までを 1 件とする)、stylesheet のもの、href が複数のもの、href を持つものへ絞り、.css で終わるものを
#    grep -v で除外する。属性名の位置だけを見るので data-href= は href ではない。remote と data: は上で先に失敗する。
LINK_TAGS="$TMPDIR_CHECK/link-tags.txt"
LINK_STYLE="$TMPDIR_CHECK/link-stylesheet.txt"
LINK_HREF="$TMPDIR_CHECK/link-href.txt"
H_LINK_TAIL="($H_ANAME($HW=($HW($H_QVAL|$H_UVAL))?)?)?$HS*>"
H_LINK_HREF_ANY="href$HW=$HW[^[:space:]>]"
H_CSS_HREF_D="\"[^\"?#]*[.]css([?#][^\"]*)?$HW\""
H_CSS_HREF_S="'[^'?#]*[.]css([?#][^']*)?$HW'"
H_CSS_HREF_U="([^[:space:]>\"'?#][^[:space:]>?#]*)?[.]css([?#][^[:space:]>]*)?[[:space:]>]"
H_LINK_HREF_CSS="href$HW=$HW($H_CSS_HREF_D|$H_CSS_HREF_S|$H_CSS_HREF_U)"
H_LINK_HREF_TWICE="href($HS+|$HW=$HW$H_QVAL$HS*|$HW=$HW$H_UVAL[[:space:]]+)($H_ATTR)*href([[:space:]/>=]|\$)"
if gr "<link> の抽出" -oEi "<link$HS+($H_ATTR)*$H_LINK_TAIL" "$HTML_FLAT" > "$LINK_TAGS" \
  && gr "stylesheet の <link>" -Ei "^<link$HS+($H_ATTR)*$H_LINK_REL_B" "$LINK_TAGS" > "$LINK_STYLE"; then
  if gr "stylesheet の <link> の href の重複" -Ei "^<link$HS+($H_ATTR)*$H_LINK_HREF_TWICE" "$LINK_STYLE" > /dev/null \
    || { gr "href を持つ stylesheet の <link>" -Ei "^<link$HS+($H_ATTR)*$H_LINK_HREF_ANY" "$LINK_STYLE" > "$LINK_HREF" \
      && gr "stylesheet の href (.css 以外)" -vEi "^<link$HS+($H_ATTR)*$H_LINK_HREF_CSS" "$LINK_HREF" > /dev/null; }; then
    fail "non-.css stylesheet link found in official examples"
  fi
fi

# 8c. XML として解釈される文書型は official examples に置かない。名前空間の接頭辞・実体・処理命令が
#    あり、ここの grep では確実に検査できない (<svg:script> や外部実体など)。.html に埋め込んだ
#    インライン <svg> は許可し、通常どおり検査する。拡張子が他のファイル (.md .txt .png .json 等) は、先頭が <? のときだけ対象。
#    examples/ skills/ だけでなくリポジトリ全体が対象 (例: examples の <iframe src="../docs/x.svg"> が読む docs/ の svg)。
# 探索は 0 の scan_set (CSS・HTML と同じ): 名前が .svg 等のリンクも、リンク先を読むため対象にする。
#    先頭が <? のファイル (XML 宣言・サーバ側スクリプト。拡張子は問わない。7a の内容判定) は同じ扱いにする ($SNIFF_XML)。
sort_union "検査できない文書型の和集合" "$XML_LIST" "$XML_SCAN_LIST" "$SNIFF_XML"
if [ -s "$XML_LIST" ]; then
  IFS= read -r UNVERIFIABLE_PATH < "$XML_LIST"
  fail "unverifiable document type found in official examples: $UNVERIFIABLE_PATH"
fi

# 9. src/50-forms.css の text-field :where() リストは重複箇所で同一内容に保つ
#    (2箇所更新ルール。更新漏れはここで検出する。仕様は同ファイルのコメント参照)
if ! awk '/^[[:space:]]*:where\(/{n++;capture=1;buf="";next} /^[[:space:]]*\)/{if(capture){capture=0;if(n==1){first=buf}else if(buf!=first){exit 1}};next} capture{buf=buf $0 "\n"} END{if(n<2){exit 1}}' src/50-forms.css; then
  fail "src/50-forms.css の :where() リストが重複箇所で不一致です (全箇所を同一に更新してください)"
fi

echo "VERIFY OK — executable supply-chain attack surface は検出されませんでした"
