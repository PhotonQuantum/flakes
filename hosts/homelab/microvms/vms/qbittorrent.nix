{ lib, pkgs, ... }:
let
  apiKeyPlaceholder = "__QBITTORRENT_API_KEY__";
  apiKeyFile = "/var/keys/qbittorrent-api-key";
  passwordPlaceholder = "__QBITTORRENT_PASSWORD_PBKDF2__";
  passwordFile = "/var/keys/qbittorrent-password-pbkdf2";
  configFile = "/config/qBittorrent/config/qBittorrent.conf";
  serverConfig = {
    AutoRun = {
      enabled = false;
      program = "";
    };

    # 374 torrents all announcing at once flooded the home router's NAT table,
    # dropping new connections LAN-wide.
    BitTorrent.Session = {
      QueueingSystemEnabled = true;
      MaxActiveTorrents = 50;
      MaxActiveUploads = 45;
      MaxActiveDownloads = 5;
      MaxConnections = 300;
      MaxConnectionsPerTorrent = 50;
      ConnectionSpeed = 10;
    };

    LegalNotice.Accepted = true;

    Network.PortForwardingEnabled = true;

    Preferences = {
      Connection = {
        PortRangeMin = 6881;
      };
      Downloads = {
        SavePath = "/downloads/";
        TempPath = "/downloads/incomplete/";
      };
      General.Locale = "en";
      WebUI = {
        Address = "127.0.0.1";
        APIKey = apiKeyPlaceholder;
        Password_PBKDF2 = "@ByteArray(${passwordPlaceholder})";
        ServerDomains = "*";
      };
    };
  };
  patchApiKey = pkgs.writeShellScript "qbittorrent-patch-api-key" ''
    ${pkgs.replace-secret}/bin/replace-secret ${lib.escapeShellArg apiKeyPlaceholder} ${lib.escapeShellArg apiKeyFile} ${lib.escapeShellArg configFile}
  '';
  patchPassword = pkgs.writeShellScript "qbittorrent-patch-password" ''
    ${pkgs.replace-secret}/bin/replace-secret ${lib.escapeShellArg passwordPlaceholder} ${lib.escapeShellArg passwordFile} ${lib.escapeShellArg configFile}
  '';
  removeStaleLock = pkgs.writeShellScript "qbittorrent-remove-stale-lock" ''
    ${pkgs.coreutils}/bin/rm -f /config/qBittorrent/config/lockfile
  '';
in
{
  imports = [
    (import ./caddy-proxy.nix { upstream = "http://127.0.0.1:8080"; })
  ];

  boot.kernelModules = [ "tcp_bbr" ];
  boot.kernel.sysctl = {
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
  };

  users = {
    users.media = {
      description = "media user";
      uid = 955;
      isSystemUser = true;
      group = "media";
      useDefaultShell = true;
    };
    groups.media = {
      name = "media";
      gid = 955;
      members = [ "media" ];
    };
  };

  systemd.tmpfiles.rules = [
    "d /config 0750 media media - -"
    "d /downloads 0750 media media - -"
    "d /downloads/incomplete 0750 media media - -"
    "d /Media 0750 media media - -"
  ];

  services.qbittorrent = {
    enable = true;
    user = "media";
    group = "media";
    profileDir = "/config";
    webuiPort = 8080;
    torrentingPort = 6881;
    openFirewall = false;
    extraArgs = [ "--confirm-legal-notice" ];
    inherit serverConfig;
  };

  systemd.services.qbittorrent.serviceConfig.ExecStartPre = lib.mkAfter [
    "${patchPassword}"
    "${patchApiKey}"
    "${removeStaleLock}"
  ];

  networking.firewall = {
    allowedTCPPorts = [ 6881 ];
    allowedUDPPorts = [ 6881 ];
  };
}
