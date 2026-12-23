final: prev: {
  # nixpkgs 未収録のパッケージ
  k1low-mo = final.callPackage ./pkgs/k1low-mo.nix { };
  cloudflare-cf = final.callPackage ./pkgs/cloudflare-cf { };
  keeper-commander = final.callPackage ./pkgs/keeper-commander.nix { };

  # WORKAROUND: nixpkgs の mise が 2026.11.6 のままなので先行して上げる（NixOS/nixpkgs#605148）。
  # 2026.12.2 以降は jdx/mise#16410 により macOS では常に rustls が使われ、
  # TLS 1.3 必須の Sigstore TUF リポジトリにもデフォルト feature のまま繋がる。
  # nixpkgs 側のテスト除外リストは 2026.11.6 用で新しいテストに対応していないため、checkPhase は省略する。
  mise =
    if prev.lib.versionAtLeast prev.mise.version "2026.12.14" then
      throw "nixpkgs の mise が ${prev.mise.version} になったので nix/overlays/default.nix の mise の上書きを削除する"
    else
      prev.mise.overrideAttrs (finalAttrs: _: {
        version = "2026.12.14";
        src = final.fetchFromGitHub {
          owner = "jdx";
          repo = "mise";
          tag = "v${finalAttrs.version}";
          hash = "sha256-zBmhRDnpW9X7lkArPlDBb3zQTD6j+UNNiajjQoatVpU=";
        };
        cargoHash = "sha256-cDW2pkkfT/jGCIxgpEv+yxN3Jw5uNi+rZuAkxKRW1Ts=";
        doCheck = false;
      });

  pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
    (_pyFinal: pyPrev:
      prev.lib.optionalAttrs (pyPrev ? python-lsp-server) {
        # WORKAROUND: upstream python-lsp/python-lsp-server#605
        # pytest teardown が closed stream に log を書きにいって落ちるため
        # checkPhase をスキップする。upstream / nixpkgs 修正後に削除する。
        python-lsp-server = pyPrev.python-lsp-server.overridePythonAttrs (_: {
          doCheck = false;
        });
      }
    )
  ];
}
