{
  lib,
  stdenvNoCC,
  fetchPnpmDeps,
  pnpmConfigHook,
  pnpm,
  nodejs,
  makeWrapper,
  installShellFiles,
}:

# Cloudflare CLI (https://developers.cloudflare.com/cf/)
#
# - nixpkgs 未収録。npm の `cf` パッケージを、このディレクトリの pnpm-lock.yaml で固定してビルドする
# - 依存の workerd は postinstall を持つが、fetchPnpmDeps / pnpmConfigHook はどちらも
#   --ignore-scripts で動くため実行されない（pnpm-workspace.yaml の allowBuilds も参照）
# - 更新手順（組織ポリシーにより公開から 3 日以上経った版を使う）:
#   1. package.json の cf のバージョンと、下の version を書き換える
#   2. このディレクトリで `pnpm install --lockfile-only` を実行して pnpm-lock.yaml を更新する
#      （minimumReleaseAge により推移的依存も 3 日以上前の版で解決される）
#   3. pnpmDeps.hash を "" にしてビルドし、エラーに出た hash に置き換える
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "cloudflare-cf";
  version = "1.0.0-rc.7";

  # default.nix の編集で依存の再取得が走らないよう、pnpm の入力だけを src にする
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./package.json
      ./pnpm-lock.yaml
      ./pnpm-workspace.yaml
    ];
  };

  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs) pname version src;
    inherit pnpm;
    fetcherVersion = 5;
    hash = "sha256-nHSvDH/zqg/MJ5tID7rdDPeJsU3b0dKAkrXRoi3Pshk=";
  };

  nativeBuildInputs = [
    nodejs
    pnpm
    pnpmConfigHook
    makeWrapper
    installShellFiles
  ];

  dontBuild = true;

  # workerd / sharp の署名済みネイティブバイナリを書き換えない
  dontStrip = true;

  # bin/cf は自身の package.json と ../dist を参照する ESM なので、node_modules ごと置いてその場で実行する
  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib
    cp -r node_modules $out/lib/

    # nixpkgs の wrangler は SSL_CERT_FILE を既定で設定しているが、macOS では Node / workerd とも
    # 未設定で外向き HTTPS が通ることを確認済みのため設定しない（企業プロキシの CA を妨げないため）
    makeWrapper ${lib.getExe nodejs} $out/bin/cf \
      --add-flags $out/lib/node_modules/cf/bin/cf
    ln -s cf $out/bin/cloudflare

    runHook postInstall
  '';

  # 補完スクリプトはバイナリ自身から生成する（実行時に cf を呼び出す動的補完）
  postInstall = lib.optionalString (stdenvNoCC.buildPlatform.canExecute stdenvNoCC.hostPlatform) ''
    export HOME=$TMPDIR
    installShellCompletion --cmd cf \
      --bash <($out/bin/cf complete bash) \
      --fish <($out/bin/cf complete fish) \
      --zsh <($out/bin/cf complete zsh)
  '';

  meta = {
    description = "Cloudflare CLI for the Cloudflare API and Workers development";
    homepage = "https://developers.cloudflare.com/cf/";
    license = with lib.licenses; [
      mit
      asl20
    ];
    sourceProvenance = with lib.sourceTypes; [
      fromSource
      binaryNativeCode # workerd, sharp
    ];
    platforms = [ "aarch64-darwin" ];
    mainProgram = "cf";
  };
})
