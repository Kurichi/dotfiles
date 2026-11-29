## 言語・フレームワーク

特に指示がない限りGo言語を使用してください。

### Go 言語
- APIフレームワークは labstack/echo を使用してください。
- バージョンはその時点での最新安定版を使用してください。
- プロジェクト参加者全員が使用するツールの取得時は `go install` ではなく `go get -tool` を使用してください。
- tool を使用したい時は `go tool tool-name` で使用してください。
- ソースコードの取得は不要な一度限りのコマンドは `go run github.com/xxx/yyy/cmd/yyy` で実行してください。
- コードの定義・参照・型情報の確認には、gopls-lsp plugin 経由の LSP ツール（goToDefinition / findReferences / hover など）を使用してください。

## 使用するコマンド・ツール

### コマンド代替

| 一般的なコマンド | 使用するコマンド |
|------------------|------------------|
| `grep`           | `rg` (ripgrep)   |
| `find`           | `fd`             |
| `ls`             | `eza`            |
| `npm`            | `pnpm`           |
| `npx`            | `pnpx`           |
| `python3`        | `uv run python3` |
| `uv run python something.py` | `uv run something.py` |
| `uv pip install xxx`         | `uv add xxx`          |

### Git コマンド
- ブランチの作成は `git switch` コマンドを使用してください．
- この dotfiles では SSH 署名付きコミットと SSH GitHub remote を使用しているため、`git commit` とリモートブランチ初回の `git push` は最初からサンドボックス外実行（許可要求）で行うこと。サンドボックス内で先に失敗させてから署名鍵/socket のブロックを報告する流れにしないこと。

### GitHub API
- `gh api` でデータを取得する際は、必ず `--jq` フラグで必要なフィールドのみ抽出すること（トークン節約のため）。
- `diff_hunk` のような長大なフィールドは末尾数行のみ切り出すこと。
- 例：PR レビューコメント取得時:
  ```bash
  gh api repos/{owner}/{repo}/pulls/{pr_number}/comments --paginate \
    --jq '.[] | {id, body, user: .user.login, path, line: (.line // .original_line), diff_hunk: ((.diff_hunk // "") | split("\n") | .[-5:] | join("\n")), in_reply_to_id, created_at}'
  ```

## プルリクエスト
- `./.github/PULL_REQUEST_TEMPLATE.md` が存在する場合，それを元にPRを作成してください．

### 作業ワークフロー
- main ブランチのワークツリーに直接変更を加えないこと。main（デフォルト）ブランチ上で起動されていてファイル変更が必要な場合は、最初の変更の前に `EnterWorktree` ツールで作業用 worktree を作成してそこで作業すること（作成されるブランチ名は `worktree-<name>` になるため、`git branch -m` でプロジェクトの命名規則に合わせる。`.git/config` を更新するため最初からサンドボックス外で実行する）。既に linked worktree 内で起動されている場合はそのまま作業する。
- worktree の削除（`ExitWorktree` の `remove`、`git worktree remove`、`git wt -d <branch>` 等）はユーザーの指示がある場合のみ行うこと。
- **作業用 worktree に入った後は `cd` で離れないこと。**
- `/codex:review`（通常の変更）と `/codex:adversarial-review`（セキュリティ・アーキテクチャ変更等）は `disable-model-invocation: true` が設定されており、Claude 自身が自律的に呼び出すことはできない（ユーザーが手動で入力する前提のコマンド）。実装完了後に自動でレビューを走らせたい場合は `/codex:setup --enable-review-gate` で `stopReviewGate`（Stop hook）を有効化しておくこと。これはハーネスレベルで動くため、Claude の判断を介さずターン終了時に自動で diff レビューが走る。
- `stopReviewGate` が有効な場合、レビューが通過したら、ユーザーに確認せず自動的にコミット・プッシュ・PR 作成まで行ってよい。無効な場合は、コミット前にユーザーへ `/codex:review` の実行を促すこと。ただし `git commit` と初回 `git push` は上記の SSH 署名/認証ルールに従い、最初からサンドボックス外実行として扱うこと。

## プランモード

Plan Mode 中は SubAgent も書き込み・実行系ツール（Bash 実行等）を使えないため、`codex exec` を伴う plan-review は ExitPlanMode より前には実行できない。そのため、ユーザーがプランを承認した直後、最初の Edit/Write を行う前に、plan-review スキルを使用して Codex CLI にレビューを依頼すること。問題が指摘された場合は実装を止めて Plan Mode に戻り修正すること。ただし、plan-review スキルの「Skip Condition」に該当する場合はスキップしてよい。
