{ options, pkgs, ... }:
{
  services.tg3-bot = {
    enable = true;
    # FIXME drop once tg3-rs lists zstd in buildInputs; zstd-sys now probes pkg-config
    package = options.services.tg3-bot.package.default.overrideAttrs (old: {
      buildInputs = old.buildInputs ++ [ pkgs.zstd ];
    });
    stateDir = "/mnt/tg3-rs";
    environmentFile = "/var/keys/tg3-rs.env";
    extraEnvironment = {
      RUST_LOG = "info";
    };
  };

  users.users.tg3-bot.uid = 995;
  users.groups.tg3-bot.gid = 994;
}
