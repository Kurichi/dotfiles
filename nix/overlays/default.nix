final: prev: {
  # nixpkgs 未収録のパッケージ
  k1low-mo = final.callPackage ./pkgs/k1low-mo.nix { };
  cloudflare-cf = final.callPackage ./pkgs/cloudflare-cf { };
  keeper-commander = final.callPackage ./pkgs/keeper-commander.nix { };

  # WORKAROUND: jdx/mise#16410 (2026.12.2 で修正)
  # デフォルトの native-tls は macOS では Security.framework を使い TLS 1.3 に繋がらない。
  # Sigstore の TUF リポジトリが TLS 1.3 必須のため、aqua backend の GitHub attestation
  # 検証が trust root を取れず失敗する（mise i で gh / pnpm が入らない）。
  # rustls-native-roots に切り替える（証明書は従来どおり macOS キーチェーンで検証）。
  # テストは nixpkgs 側で --all-features 実行済みで feature 差し替えの影響を受けないため省略する。
  mise =
    if prev.lib.versionAtLeast prev.mise.version "2026.12.2" then
      throw "nixpkgs の mise が ${prev.mise.version} になったので nix/overlays/default.nix の TLS ワークアラウンドを削除する"
    else
      prev.mise.overrideAttrs (_: {
        cargoBuildNoDefaultFeatures = true;
        cargoBuildFeatures = [ "rustls-native-roots" "vfox/vendored-lua" "self_update" ];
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
