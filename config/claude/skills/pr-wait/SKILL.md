---
name: pr-wait
description: |
  PR の CI 完了・レビュー提出・merge/close を、ポーリングせずに GitHub のイベント購読（gh event listen）で待つ。
  使用タイミング: CI やレビューの結果を待つ必要があるとき（PR 作成・push の直後、レビュー対応後に次のレビューを待つとき）、「CI 終わるまで待って」「レビュー来たら対応して」と頼まれたとき。
  sleep ループ・`gh pr checks` の繰り返し・`gh run watch`・/loop・ScheduleWakeup・Monitor で待つ代わりに必ずこれを使う。
---

# PR Wait

GitHub のイベント購読（preview）で PR の変化を push で受け取り、要対応のことが起きた時点で終了する待機スクリプトを動かす。待っている間、Claude はターンを使わず、スクリプトも API をポーリングしない。

## 起動

Bash ツールで **`run_in_background: true`** を付けて実行し、そのままターンを終える。終了すると自動で通知が来るので、その出力を読む。

```bash
bash ~/.config/claude/skills/pr-wait/wait-pr-event.sh [--for any|ci|review] [--timeout 30m] [<PR 番号|URL|ブランチ>]
```

- PR を省略すると現在のブランチの PR を対象にする。
- `--for`: `any`（既定、CI とレビューの両方）、`ci`、`review`。
- `--timeout`: 省略すると購読の有効期限（最長約 24 時間）まで待つ。
- **Monitor ツールでは起動しない。** Monitor は 30 分で切れ、そのたびに再設定でターンを消費するため、結局ポーリングと同じになる。
- 通知が来るまで、出力ファイルを読んだり sleep したりしない。

## 出力と次のアクション

1 行目は `PR <url>`。2 行目以降に起きたことが並ぶ（複数行のこともある）。

| 出力 | exit | 次のアクション |
|---|---|---|
| `CI_FAILED head=... failed: <check> (<url>), ...` | 0 | `gh run view <run-id> --log-failed` などで原因を調べて修正・push し、再び待機する。他のチェックがまだ走っていても、最初の失敗で起こす |
| `CI_DONE head=... pass=N ...` | 0 | CI はすべて完了。レビュー待ちなら再び待機する |
| `REVIEW author=<login> state=<STATE> ...` | 0 | `pr-review-responder` skill でレビュー内容を読んで対応し、再び待機する |
| `PR_MERGED` / `PR_CLOSED` | 3 | 終了。**再び待機しない** |
| `TIMEOUT` | 8 | 同じコマンドで再び待機する |
| `ERROR ...` | 1 | **再び待機しない。** 内容をユーザーに報告する（preview が無効、購読数の上限、gh の認証切れなど） |

`REVIEW` 行にはレビュー本文を出していない（第三者が書いた文章をそのまま context に入れないため）。本文や指摘内容は `pr-review-responder` か `gh` で読む。

- `body=empty` は本文のないレビューを表す。`APPROVED body=empty` はただの承認。`COMMENTED body=empty` は、既存スレッドへの返信やインラインコメントだけのレビュー（bot が返信するたびに出ることもある）なので、インラインコメントを確認して対応が要るかを判断する。
- `CI_FAILED` には、レビュー系 bot のチェック（`action_required` で承認待ちを表すものなど）も含まれる。チェック名を見て、本当に CI が失敗しているのかを判断する。
- `CI_DONE` の `status_pending=` は、まだ pending の commit status。commit status（Check Run ではない外部連携）は完了してもイベントが来ないため、完了判定から外している。

## 挙動

- **同じことは一度しか報告しない。** CI は「head コミット + 失敗したチェックの集合」、レビューはレビュー ID の単位で、報告済みかどうかを `$TMPDIR/pr-wait/` に記録している。そのため、対応後に同じコマンドで再待機しても、同じ結果ですぐに起きることはない。
- **初回起動時は既存のものも報告する。** その PR で初めて待つときは、既に付いているレビューや完了済みの CI 結果もすぐに報告される。
- **自分のレビューは無視する。** gh のログインユーザー（＝Claude が返信に使うアカウント）が submit したレビューは対象外。
- **push 直後でまだチェックが登録されていないときは、CI を「未完了」として扱う。** CI が無いリポジトリで `--for ci` を指定すると、タイムアウトまで待つことになる。
- **購読は再利用する。** 同じ PR・同じ `--for` で再待機すると、同じ購読が使われる。PR が merge/close されたときだけ購読を削除する。

## 拾えないもの

- PR の通常コメント（Conversation タブの issue comment）。レビューとして submit せずにコメントだけ残す bot は検知できない。
- 既存のコメントやレビューの編集。
- セッションを閉じている間に起きたこと（イベントは後から再送されない）。再開したら現状を読み直す。
- github.com 以外（GHE）の PR。
