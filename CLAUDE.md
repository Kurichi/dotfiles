# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## リポジトリ概要

macOS (Apple Silicon) 用のdotfilesリポジトリ。nix-darwinとhome-managerで宣言的に管理。

## よく使うコマンド

```bash
# 自動判定で適用（hostname からプロファイルを自動選択）
nix run .#switch

# 手動指定
sudo darwin-rebuild switch --flake .#personal  # or .#work

# テストビルド（適用せずにビルドのみ、hostname で自動判定）
nix run .#build

# flake inputs を更新
nix run .#update
```

## アーキテクチャ

### Nix設定の構造

```
flake.nix                     # エントリーポイント（inputs, darwinConfigurations, apps）
nix/
├── hosts/                    # プロファイルデータ（personal/work）
│   ├── personal.nix          # personal マシン設定（username, hostname, git, homebrew, packages）
│   └── work.nix              # work マシン設定
├── modules/
│   ├── darwin/               # macOS システム設定
│   │   ├── default.nix       # imports集約 + nix/nixpkgs設定
│   │   ├── system.nix        # Dock, Finder, セキュリティ, ネットワーク等
│   │   └── homebrew.nix      # Homebrew casks, masApps
│   └── home/                 # ユーザー設定
│       ├── default.nix       # imports集約
│       ├── packages.nix      # パッケージ定義
│       ├── dotfiles.nix      # 環境変数
│       ├── launchd.nix       # 自動起動アプリ
│       └── programs/         # プログラムごとのモジュール
│           ├── default.nix   # imports集約
│           ├── git.nix       # Git設定
│           ├── fish.nix      # Fish shell設定
│           ├── fzf.nix       # fzf設定
│           ├── direnv.nix    # direnv設定
│           ├── zoxide.nix    # zoxide設定（z コマンド）
│           ├── neovim.nix    # Neovim設定（config/nvimをリンク）
│           ├── vscode.nix    # VSCode拡張機能・設定
│           ├── wezterm.nix   # WezTerm設定（config/weztermをリンク）
│           └── llm-agents.nix # Claude Code/Gemini CLI設定
└── overlays/
    ├── default.nix           # overlay集約（ワークアラウンド + カスタムパッケージ登録）
    └── pkgs/                 # nixpkgs 未収録パッケージ（k1low-mo, cloudflare-cf, keeper-commander）
```

### アプリケーション設定の構造

```
config/
├── nvim/                 # Neovim設定（lazy.nvimプラグインマネージャー使用）
│   ├── init.lua          # エントリーポイント
│   └── lua/
│       ├── options.lua   # Neovimオプション
│       ├── keymaps.lua   # キーバインド
│       ├── plugins/      # プラグイン定義
│       └── lang/         # 言語固有設定
├── wezterm/              # WezTermターミナル設定
│   ├── wezterm.lua       # メイン設定
│   └── keybinds.lua      # キーバインド
├── fish/functions/       # Fish shell関数
└── claude/               # Claude Code設定
    ├── CLAUDE.md         # グローバルClaude指示（~/.config/claude/にリンク）
    ├── commands/         # カスタムコマンド
    └── skills/           # カスタムスキル
```

### パッケージ管理の階層

1. **nixpkgs**: 大部分のCLIツール（`nix/modules/home/packages.nix`で定義）
2. **overlays**: カスタムパッケージ（`nix/overlays/`で定義）
3. **Homebrew casks**: Nixで提供されていないGUIアプリ（`nix/modules/darwin/homebrew.nix`）。CLI ツール（brews）は置かない
4. **Mac App Store**: masAppsで管理（`nix/modules/darwin/homebrew.nix`）
5. **llm-agents flake**: Claude Code等のAIツール

## 注意事項

- `config/` 配下の設定は `~/.config/` にシンボリックリンクされる

## タスク実行時のワークフロー

- main ブランチのワークツリーに直接変更を加えないこと
- main ブランチ上で起動されていてファイル変更が必要な場合は、最初の変更の前に `EnterWorktree` ツールで作業用 worktree（`.claude/worktrees/` 配下）を作成し、`git branch -m` でブランチ名を下記の命名規則に合わせてから作業すること（`.git/config` を更新するため `git branch -m` は最初からサンドボックス外で実行する）
- worktree の削除はユーザーの指示がある場合のみ行うこと
- **作業用 worktree に入った後は `cd` で離れないこと**

### ブランチ命名規則

- 新機能: `feature/説明` (例: `feature/add-auth`)
- バグ修正: `fix/説明` (例: `fix/login-bug`)
- リファクタ: `refactor/説明`
- ドキュメント: `docs/説明`