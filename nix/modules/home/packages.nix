{ pkgs, llmPkgs, profile, claudeCodePkg, ... }:

{
  home.packages = with pkgs; [
    # CLI tools
    ripgrep
    fd
    bat
    eza
    fzf
    ghq
    jq
    xh
    just
    tree
    tmux
    bitwarden-cli # bw
    gws # Google Workspace CLI
    k1low-mo # mo: Markdown ビューア。nix/overlays/pkgs で定義
    cloudflare-cf # cf: Cloudflare CLI。nix/overlays/pkgs で定義

    # Development
    nodejs
    pnpm
    bun
    uv
    go_1_27
    rustup
    mise
    usage # mise の補完スクリプトが実行時に呼び出す

    # Git tools
    gh
    lazygit
    git-wt

    # AI tools
    claudeCodePkg
    llmPkgs.gemini-cli
    llmPkgs.copilot-cli
    llmPkgs.antigravity-cli # agy
    # codex は ChatGPT.app 同梱版を使う（PATH 追加は programs/fish.nix）
    moreutils

    # Linters
    actionlint
    shellcheck

    # Infrastructure
    terraform
    (google-cloud-sdk.withExtraComponents [ google-cloud-sdk.components.gke-gcloud-auth-plugin ])
    awscli2
    ssm-session-manager-plugin
    proton-pass-cli

    # Build tools
    ninja

    # PDF tools
    pkgs."poppler-utils"

    # Fonts
    nerd-fonts.hack
    nerd-fonts.intone-mono
    noto-fonts-cjk-sans
  ] ++ ((profile.packages or (_: [])) pkgs);
}
