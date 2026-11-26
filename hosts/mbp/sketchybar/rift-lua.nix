{
  pkgs,
  lib,
  stdenv,
}:

stdenv.mkDerivation {
  inherit (pkgs.generated.riftlua) pname version src;

  # The module resolves Lua symbols from the host interpreter, so compile
  # against the headers of the Lua that sbarlua ships.
  preBuild = ''
    makeFlagsArray+=(
      USE_SYSTEM_LUA=0
      LUA_DIR="$(echo ${pkgs.sbarlua.src}/lua-*)"
      TARGET_ARCH=${stdenv.hostPlatform.darwinArch}
    )
  '';

  buildFlags = [ "bin/rift.so" ];

  installPhase = ''
    install -Dm755 bin/rift.so $out/lib/rift.so
  '';

  meta = {
    description = "Lua Mach IPC client for rift";
    homepage = "https://github.com/acsandmann/rift.lua";
    license = lib.licenses.asl20;
    platforms = lib.platforms.darwin;
  };
}
