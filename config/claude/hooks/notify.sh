#!/usr/bin/env bash
set -euo pipefail

# Claude Code Notification/Stop hook
# stdin の JSON から message (無ければ引数のデフォルト値) を取り出し、
# Claude Code が動いている端末へ OSC 1337 SetUserVar で送る。
# WezTerm 側の wezterm.on("user-var-changed", ...) がこれを拾って toast 通知を表示する。
# toast のタイトルは Claude Code が pane タイトルにセットするセッションの話題を WezTerm 側で使うため、
# ここでは端末タイトル (OSC 0) を書き換えない。

USER_VAR_NAME="CLAUDE_CODE_NOTIFY"
DEFAULT_MESSAGE="${1:-入力を待っています}"

INPUT=$(cat) || INPUT='{}'
MESSAGE=$(printf '%s' "$INPUT" | jq -r '.message // empty' 2>/dev/null || true)
[ -z "$MESSAGE" ] && MESSAGE="$DEFAULT_MESSAGE"

# 制御文字を除去(改行等は単語の連結を防ぐためスペースに置換)。
# 後段で nonce との区切りに使うタブもここで消える
sanitize() {
  printf '%s' "$1" | tr '\000-\037\177' ' ' | tr -s ' '
}
MESSAGE=$(sanitize "$MESSAGE")

# Claude Code は hook を制御端末なしで起動するため /dev/tty は開けない (ENXIO)。
# プロセスツリーを遡って tty を持つ祖先 (= claude 本体) を探し、その端末デバイスに直接書き込む。
find_tty() {
  local pid=$$ tty
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    tty=$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ') || return 1
    if [ -n "$tty" ] && [ "$tty" != "??" ]; then
      printf '/dev/%s' "$tty"
      return 0
    fi
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ') || return 1
    case "$pid" in '' | 0 | 1) return 1 ;; esac
  done
  return 1
}

# claude -p や scheduled routine 等、端末を持たない実行では通知しない
TTY=$(find_tty) || exit 0
[ -w "$TTY" ] || exit 0

# 同じメッセージが続いても WezTerm 側でイベントが確実に発火するよう "<nonce>\t" を前置する。
# GNU base64 は 76 桁で折り返すため改行を除去する
PAYLOAD=$(printf '%s-%s\t%s' "$(date +%s)" "$$" "$MESSAGE" | base64 | tr -d '\n')
{ printf '\033]1337;SetUserVar=%s=%s\007' "$USER_VAR_NAME" "$PAYLOAD" >"$TTY"; } 2>/dev/null || true

exit 0
