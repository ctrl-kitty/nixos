{
  appimageTools,
  fetchurl,
  lib,
}:
let
  pname = "learnharness";
  version = "0.9.3";
  src = fetchurl {
    url = "https://github.com/amosblomqvist/learnharness/releases/download/v${version}/LearnHarness-${version}-x86_64.AppImage";
    hash = "sha256-iJwRAax6dotveQITTmVx9EjIIDgmb7hH/qlxtmFfJ6I=";
  };
  contents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapAppImage {
  inherit pname version;
  src = contents;
  extraInstallCommands = ''
    install -Dm444 ${contents}/learnharness.desktop "$out/share/applications/learnharness.desktop"
    substituteInPlace "$out/share/applications/learnharness.desktop" \
      --replace-fail 'Exec=AppRun --no-sandbox' 'Exec=learnharness'
    install -Dm444 ${contents}/learnharness.png "$out/share/icons/hicolor/512x512/apps/learnharness.png"
  '';

  meta = {
    description = "AI-assisted lessons, practice, and a personal knowledge graph";
    homepage = "https://learnharness.ai";
    license = lib.licenses.agpl3Only;
    mainProgram = pname;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
}
