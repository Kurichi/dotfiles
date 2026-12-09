#!/usr/bin/env bash
# wait-pr-event.sh — PR の CI 完了・新しいレビュー・merge/close を GitHub のイベント購読
# (gh event listen) で待ち、起きたら要約を出して終了する。待機中は API をポーリングしない。
#
# usage: wait-pr-event.sh [--for any|ci|review] [--timeout DURATION] [PR]
#   PR        PR 番号 / URL / ブランチ名（省略時は現在のブランチの PR）
#   --for     any（既定）: CI とレビューの両方 / ci: CI のみ / review: レビューのみ
#   --timeout 30m, 2h, 90s または秒数（既定: 購読の有効期限まで、最長約 24 時間）
#
# stdout（1 行目は "PR <url>"。レビュー本文などの自由記述は出さない）:
#   CI_FAILED / CI_DONE / REVIEW / PR_MERGED / PR_CLOSED / TIMEOUT / ERROR
# exit: 0 = 要対応のイベントあり, 3 = PR が merge/close 済み, 8 = タイムアウト,
#       1 = エラー, 2 = 引数エラー
#
# 同じ CI 結果・同じレビューは一度しか報告しない（状態は $TMPDIR/pr-wait/ に保存）。
# そのため初回起動時は、既存のレビューと完了済みの CI 結果も報告対象になる。

set -uo pipefail

EV_CHECK=com.github.pull_request.check_suite.status.changed.v1
EV_REVIEW=com.github.pull_request.review.submitted.v1
EV_STATE=com.github.pull_request.state.changed.v1

usage() {
  sed -n '4,8p' "$0" >&2
  exit 2
}
log() { echo "pr-wait: $*" >&2; }
fail() {
  echo "ERROR $*"
  exit 1
}

mode=any
timeout_arg=""
pr=""
while [ $# -gt 0 ]; do
  case "$1" in
  --for | --timeout)
    [ $# -ge 2 ] || usage
    [ "$1" = --for ] && mode=$2 || timeout_arg=$2
    shift 2
    ;;
  --for=*) mode=${1#*=}; shift ;;
  --timeout=*) timeout_arg=${1#*=}; shift ;;
  -h | --help) usage ;;
  -*) echo "ERROR unknown option: $1"; usage ;;
  *) pr=$1; shift ;;
  esac
done

case "$mode" in
any) events="$EV_CHECK,$EV_REVIEW,$EV_STATE"; want_ci=1; want_review=1 ;;
ci) events="$EV_CHECK,$EV_STATE"; want_ci=1; want_review=0 ;;
review) events="$EV_REVIEW,$EV_STATE"; want_ci=0; want_review=1 ;;
*) echo "ERROR --for は any / ci / review のいずれか"; exit 2 ;;
esac

to_seconds() {
  [[ $1 =~ ^([0-9]+)([hms]?)$ ]] || return 1
  case "${BASH_REMATCH[2]}" in
  h) echo $((BASH_REMATCH[1] * 3600)) ;;
  m) echo $((BASH_REMATCH[1] * 60)) ;;
  *) echo $((BASH_REMATCH[1])) ;;
  esac
}
if [ -n "$timeout_arg" ]; then
  want_timeout=$(to_seconds "$timeout_arg") || { echo "ERROR --timeout の形式が不正: $timeout_arg"; exit 2; }
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/pr-wait-run.XXXXXX") || fail "一時ディレクトリを作れない"
lpid=""
cleanup() {
  if [ -n "$lpid" ]; then
    kill "$lpid" 2>/dev/null
    wait "$lpid" 2>/dev/null
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

errtail() { tail -n 3 "$1" 2>/dev/null | tr '\n' ' '; }

# --- 対象 PR -----------------------------------------------------------------
info=$(gh pr view ${pr:+"$pr"} --json url,number --jq '[.url, .number] | @tsv' 2>"$tmp/err") ||
  fail "PR を特定できない: $(errtail "$tmp/err")"
IFS=$'\t' read -r url number <<<"$info"
case "$url" in
https://github.com/*) ;;
*) fail "github.com の PR のみ対応（イベント購読の制約）: $url" ;;
esac
repo=${url#https://github.com/}
repo=${repo%/pull/*}
me=$(gh api user --jq .login 2>"$tmp/err") || fail "gh のログインユーザーを取得できない: $(errtail "$tmp/err")"

# --- 報告済みの記録 -----------------------------------------------------------
state_dir="${TMPDIR:-/tmp}/pr-wait"
mkdir -p "$state_dir" || fail "状態ディレクトリを作れない: $state_dir"
state_file="$state_dir/${repo//\//_}_$number"
touch "$state_file" || fail "状態ファイルを作れない: $state_file"
seen() { grep -qxF -- "$1" "$state_file"; }
mark() { echo "$1" >>"$state_file"; }

# --- 状態の読み直し -----------------------------------------------------------
# イベントの中身は解釈せず「何か変わった」合図として扱い、毎回 PR の現状を読み直す。
# 重複配信や接続前の変化もこれで吸収できる。

# CI: 失敗が 1 つでも出たら、または全部終わったら報告する。
# 「head + 失敗したチェックの集合」単位で一度だけ報告する。
# commit status（Check Run ではない外部連携）は完了してもイベントが来ないので、
# pending でも完了判定を止めない（止めると次のイベントまで報告できなくなる）。
ci_report() {
  local head=$1 status_names=$2 checks bucket name link key is_status
  local runs=0 pending=0 pass=0 skip=0 cancel=0 fails="" fail_links="" status_pending=""
  checks=$(gh pr checks "$url" --json bucket,name,link --jq '.[] | [.bucket, .name, .link] | @tsv' 2>"$tmp/err")
  # push 直後などチェックが未登録のときは gh がエラー終了し、出力が空になる。まだ待つ
  [ -n "$checks" ] || return 1
  while IFS=$'\t' read -r bucket name link; do
    is_status=0
    [ -n "$status_names" ] && grep -qxF -- "$name" <<<"$status_names" && is_status=1
    [ "$is_status" = 0 ] && runs=$((runs + 1))
    case "$bucket" in
    pending)
      if [ "$is_status" = 1 ]; then
        status_pending+="${status_pending:+, }$name"
      else
        pending=$((pending + 1))
      fi
      ;;
    fail)
      fails+="${fails:+, }$name ($link)"
      fail_links+="$link"$'\n'
      ;;
    pass) pass=$((pass + 1)) ;;
    skipping) skip=$((skip + 1)) ;;
    cancel) cancel=$((cancel + 1)) ;;
    esac
  done <<<"$checks"
  # Check Run がまだ 1 つも無い（status だけ）ならイベントが来るまで待つ
  [ "$runs" -gt 0 ] || [ -n "$fails" ] || return 1
  [ -z "$fails" ] && [ "$pending" -gt 0 ] && return 1
  key="ci:$head:$(printf '%s' "$fail_links" | sort | tr '\n' ' ')"
  seen "$key" && return 1
  mark "$key"
  if [ -n "$fails" ]; then
    echo "CI_FAILED head=${head:0:7} pending=$pending failed: $fails" >>"$tmp/out"
  else
    echo "CI_DONE head=${head:0:7} pass=$pass skipping=$skip cancel=$cancel${status_pending:+ status_pending=$status_pending}" >>"$tmp/out"
  fi
}

# レビュー: 自分以外が submit した未報告のレビュー（本文は出さず、有無だけ出す）
review_report() {
  local id login rstate at body n=0
  while IFS=$'\t' read -r id login rstate at body; do
    [ -n "$id" ] || continue
    [ "$login" = "$me" ] && continue
    seen "review:$id" && continue
    mark "review:$id"
    n=$((n + 1))
    [ "$n" -le 5 ] && echo "REVIEW author=$login state=$rstate body=$body submitted=$at" >>"$tmp/out"
  done <<<"$1"
  [ "$n" -gt 5 ] && echo "REVIEW (+$((n - 5)) more)" >>"$tmp/out"
  [ "$n" -gt 0 ]
}

closed=0
evaluate() {
  local view st head found=1
  : >"$tmp/out"
  # 1 行目 state, 2 行目 head, 以降は "R<TAB>レビュー" と "S<TAB>commit status 名"
  view=$(gh pr view "$url" --json state,headRefOid,reviews,statusCheckRollup --jq '
      .state, .headRefOid,
      (.reviews[] | select(.state != "PENDING")
        | ["R", .id, .author.login, .state, .submittedAt, (if (.body // "") == "" then "empty" else "text" end)] | @tsv),
      (.statusCheckRollup[] | select(.__typename == "StatusContext") | ["S", .context] | @tsv)' \
    2>"$tmp/err") || {
    log "PR の取得に失敗（次のイベントで再試行）: $(errtail "$tmp/err")"
    return 1
  }
  st=$(sed -n 1p <<<"$view")
  head=$(sed -n 2p <<<"$view")
  case "$st" in
  MERGED | CLOSED)
    echo "PR_$st" >>"$tmp/out"
    closed=1
    return 0
    ;;
  esac
  # BSD sed は \t を解釈しないので、リテラルのタブで grep して cut する
  [ "$want_ci" = 1 ] && ci_report "$head" "$(grep $'^S\t' <<<"$view" | cut -f2- | sort -u)" && found=0
  [ "$want_review" = 1 ] && review_report "$(grep $'^R\t' <<<"$view" | cut -f2-)" && found=0
  return $found
}

report_and_exit() {
  echo "PR $url"
  cat "$tmp/out"
  if [ "$closed" = 1 ]; then
    # もう待つものがないので購読を片付ける（通常終了時は再待機で再利用するので残す）
    gh event subscription delete "$sub_id" >/dev/null 2>&1
    exit 3
  fi
  exit 0
}

# --- イベント購読 -------------------------------------------------------------
# 作成は冪等（同じ PR・同じイベントなら既存のものが返る）。期限切れ間近なら作り直す。
create_sub() {
  gh event subscription create --resource "$url" --event "$events" --json id,expiresAt \
    --jq '[.id, ((.expiresAt | sub("\\.[0-9]+"; "") | fromdateiso8601) - now | floor)] | @tsv' \
    2>"$tmp/err"
}
sub=$(create_sub) || fail "イベント購読を作れない（preview 未有効・購読数上限の可能性）: $(errtail "$tmp/err")"
IFS=$'\t' read -r sub_id remaining <<<"$sub"
if [ "${remaining:-0}" -lt 600 ]; then
  gh event subscription delete "$sub_id" >/dev/null 2>&1
  sub=$(create_sub) || fail "イベント購読を作り直せない: $(errtail "$tmp/err")"
  IFS=$'\t' read -r sub_id remaining <<<"$sub"
fi
limit=$((remaining - 60))
if [ -n "${want_timeout:-}" ] && [ "$want_timeout" -lt "$limit" ]; then
  limit=$want_timeout
fi
[ "$limit" -gt 0 ] || fail "タイムアウトが 0 秒以下: $limit"

# --- 待機 ---------------------------------------------------------------------
mkfifo "$tmp/events" || fail "FIFO を作れない"
gh event listen --subscription "$sub_id" --follow --timeout "${limit}s" --jq '.type' \
  >"$tmp/events" 2>"$tmp/listen.err" &
lpid=$!
exec 3<"$tmp/events"

# 接続前の変化は配信されないので、接続を確認してから現状を一度読み直す
i=0
until grep -q 'Listening for events' "$tmp/listen.err" 2>/dev/null; do
  kill -0 "$lpid" 2>/dev/null || fail "listen を開始できない: $(errtail "$tmp/listen.err")"
  i=$((i + 1))
  [ "$i" -lt 120 ] || fail "listen の接続待ちがタイムアウト"
  sleep 0.5
done
log "waiting: $url for=$mode timeout=${limit}s subscription=$sub_id"

evaluate && report_and_exit
while IFS= read -r ev <&3; do
  log "event: $ev"
  evaluate && report_and_exit
done

wait "$lpid"
rc=$?
lpid=""
if [ "$rc" -eq 8 ]; then
  echo "PR $url"
  echo "TIMEOUT waited=${limit}s"
  exit 8
fi
fail "listen が終了した (exit $rc): $(errtail "$tmp/listen.err")"
