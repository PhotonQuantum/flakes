{
  pkgs,
  lib,
  stdenvNoCC,
}:

stdenvNoCC.mkDerivation {
  inherit (pkgs.generated.rift) pname version src;

  sourceRoot = ".";

  # The signed app bundle keeps Accessibility permission across upgrades, so it
  # must not be touched.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/Applications $out/bin
    cp -R Rift.app $out/Applications/
    ln -s $out/Applications/Rift.app/Contents/MacOS/rift $out/bin/rift
    install -Dm755 rift-cli -t $out/bin
    install -Dm644 rift.default.toml -t $out/share/rift
    runHook postInstall
  '';

  meta = {
    description = "Tiling window manager for macOS";
    homepage = "https://github.com/acsandmann/rift";
    license = lib.licenses.asl20;
    mainProgram = "rift";
    platforms = lib.platforms.darwin;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
