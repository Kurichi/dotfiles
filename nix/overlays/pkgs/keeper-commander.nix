{
  lib,
  python3,
  fetchurl,
}:

# Keeper の公式 CLI (https://github.com/Keeper-Security/Commander)。コマンド名は `keeper`
#
# - nixpkgs 未収録。PyPI の公式 wheel を使う（sdist と違いビルド時に setup.py / build.rs が動かない）
# - 依存のうち nixpkgs にない 3 つも同様に wheel で定義する。残りは nixpkgs のものを使う
# - 更新時は version / url / hash を書き換える（組織ポリシーにより公開から 3 日以上経った版を使う）。
#   url と sha256 は https://pypi.org/pypi/<name>/json の .urls に載っている。
#   依存の過不足はビルド時の pythonRuntimeDepsCheck が検出する
let
  python = python3.override {
    self = python;
    packageOverrides = pyFinal: pyPrev: {
      # keepercommander が protobuf<7 を要求する
      protobuf = pyPrev.protobuf6;

      # keeper-secrets-manager-core が urllib3>=2.8.0 を要求する（2.7.0 は CVE-2026-97687 など 3 件の影響を受ける）。
      # nixpkgs の urllib3 が 2.8.0 以上になったら削除する
      urllib3 = pyFinal.buildPythonPackage {
        pname = "urllib3";
        version = "2.8.1";
        format = "wheel";
        src = fetchurl {
          url = "https://files.pythonhosted.org/packages/2a/6c/4df62db7d535c9b55abf7dfc92f86f15234eb82f7f45ce9ffc2be9f70743/urllib3-2.8.1-py3-none-any.whl";
          sha256 = "12e17a1ecf5a4b92c85b50e43c624b039033bf0ffadb98f77cd8e53fa57b0435";
        };
        # requests などが urllib3.optional-dependencies を参照する
        inherit (pyPrev.urllib3) optional-dependencies;
        pythonImportsCheck = [ "urllib3" ];
      };

      # urllib3 の差し替えでテスト用依存まで再ビルドになり、その中の httpcore2（limits 側）と
      # syrupy（textual 側）のテストが不安定で落ちる。どちらも実行時には不要なので、この 2 つはテストを
      # 省いて依存ごと外す。urllib3 の差し替えと一緒に削除する
      limits = pyPrev.limits.overridePythonAttrs (_: { doCheck = false; });
      textual = pyPrev.textual.overridePythonAttrs (_: { doCheck = false; });

      keeper-secrets-manager-core = pyFinal.buildPythonPackage {
        pname = "keeper-secrets-manager-core";
        version = "18.0.0";
        format = "wheel";
        src = fetchurl {
          url = "https://files.pythonhosted.org/packages/ff/63/0084230a9abcf91ac6a2f0ab3351cf2812be937d64684009fd68740ca55b/keeper_secrets_manager_core-18.0.0-py3-none-any.whl";
          sha256 = "c2cb9addd2891e06da519ba678db9efc1b6369af3208efbfe77f04fabdec0ad6";
        };
        dependencies = with pyFinal; [
          certifi
          cryptography
          idna
          requests
          urllib3
        ];
        pythonImportsCheck = [ "keeper_secrets_manager_core" ];
      };

      # Rust 製の拡張モジュール（abi3 wheel）
      keeper-pam-webrtc-rs = pyFinal.buildPythonPackage {
        pname = "keeper-pam-webrtc-rs";
        version = "2.2.14";
        format = "wheel";
        src = fetchurl {
          url = "https://files.pythonhosted.org/packages/3f/e7/7dd8223cc0b03e085fd9be1f65b01c85f072136dfc01eaf8a94e4a295206/keeper_pam_webrtc_rs-2.2.14-cp38-abi3-macosx_11_0_arm64.whl";
          sha256 = "f87376cbfd8609574aaa05c4de92eeb2c7f5c41a449600979b8a9af8112c5492";
        };
        pythonImportsCheck = [ "keeper_pam_webrtc_rs" ];
      };

      # Touch ID 用。wheel は CPython のマイナーバージョン固有なので、python3 が 3.15 になったら差し替える
      pyobjc-framework-LocalAuthentication = pyFinal.buildPythonPackage {
        pname = "pyobjc-framework-LocalAuthentication";
        version = "13.1";
        format = "wheel";
        disabled = pyFinal.pythonOlder "3.14" || pyFinal.pythonAtLeast "3.15";
        src = fetchurl {
          url = "https://files.pythonhosted.org/packages/56/52/5caf0af0a6f18967c948a532e877cb4f41a95e25b0e4531a3c5e1ca09fd2/pyobjc_framework_localauthentication-13.1-cp314-cp314-macosx_10_15_universal2.whl";
          sha256 = "2eda95f9dd748ae79dcb98f7fa542bfb1d88dd9a46117d1df56d1e67a1fb0cf4";
        };
        dependencies = with pyFinal; [
          pyobjc-core
          pyobjc-framework-Cocoa
          pyobjc-framework-Security
        ];
        pythonImportsCheck = [ "LocalAuthentication" ];
      };
    };
  };
in
python.pkgs.buildPythonApplication {
  pname = "keeper-commander";
  version = "18.2.0";
  format = "wheel";

  src = fetchurl {
    url = "https://files.pythonhosted.org/packages/92/cb/58e01cb025ef8f3657189e6932cdc1b0b906282a24e269783b2959666b1e/keepercommander-18.2.0-py3-none-any.whl";
    sha256 = "d193e3958b6bf394052f51d047efdb3d7f6427b901977598b3d5a32ba73a1659";
  };

  dependencies = with python.pkgs; [
    asciitree
    bcrypt
    cbor2
    colorama
    cryptography
    fido2
    flask
    flask-limiter
    fpdf2
    googleapis-common-protos
    keeper-pam-webrtc-rs
    keeper-secrets-manager-core
    keyring
    packaging
    platformdirs
    prompt-toolkit
    protobuf
    psutil
    pycryptodomex
    pydantic
    pyngrok
    pyobjc-framework-LocalAuthentication
    pyperclip
    python-dotenv
    requests
    tabulate
    textual
    tzlocal
    websockets
    zxcvbn
  ];

  pythonImportsCheck = [ "keepercommander" ];

  meta = {
    description = "Command-line and admin tool for Keeper Password Manager";
    homepage = "https://github.com/Keeper-Security/Commander";
    license = lib.licenses.mit;
    sourceProvenance = with lib.sourceTypes; [ fromSource binaryNativeCode ];
    platforms = [ "aarch64-darwin" ];
    mainProgram = "keeper";
  };
}
