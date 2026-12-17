{ lib, pkgs, ... }:
let
  machine = "raft";
  user = "agent";
  root = "/var/lib/machines/${machine}";
  suite = "trixie";
  mirror = "http://deb.debian.org/debian";
  packages = [
    "systemd"
    "systemd-sysv"
    "dbus"
    "libpam-systemd"
    "sudo"
    "ca-certificates"
    "curl"
    "wget"
    "git"
    "openssh-client"
    "build-essential"
    "python3"
    "python3-venv"
    "unzip"
    "xz-utils"
    "less"
    "vim-tiny"
    "iproute2"
    "iputils-ping"
    "locales"
    "tzdata"
    "bubblewrap"
  ];

  bootstrap = pkgs.writeShellScript "raft-rootfs-bootstrap" ''
    set -eu
    staging=${root}.bootstrap
    # DNS can drop out right after boot while tailscaled reconfigures resolved.
    for attempt in 1 2 3 4 5; do
      rm -rf "$staging"
      if ${pkgs.debootstrap}/bin/debootstrap \
        --keyring=${pkgs.debian-archive-keyring}/share/keyrings/debian-archive-keyring.gpg \
        --variant=minbase \
        --include=${lib.concatStringsSep "," packages} \
        ${suite} "$staging" ${mirror}; then
        break
      fi
      [ "$attempt" -lt 5 ] || exit 1
      sleep 30
    done

    run() { ${pkgs.systemd}/bin/systemd-nspawn --quiet --pipe -D "$staging" "$@"; }
    run /usr/sbin/useradd --create-home --uid 1000 --shell /bin/bash --groups sudo ${user}
    echo '${user} ALL=(ALL) NOPASSWD:ALL' > "$staging/etc/sudoers.d/${user}"
    chmod 0440 "$staging/etc/sudoers.d/${user}"
    # Keeps the user manager, and with it Raft's systemd --user unit, running without a login.
    install -D -m 0644 /dev/null "$staging/var/lib/systemd/linger/${user}"
    echo ${machine} > "$staging/etc/hostname"
    mv "$staging" ${root}
  '';
in
{
  # nspawn mirrors this into the container; with no host zone it deletes the
  # container's /etc/localtime on every start.
  time.timeZone = "America/Toronto";

  systemd.nspawn.${machine}.settings = {
    Exec = {
      Boot = true;
      # Points the container's /etc/localtime at its own tzdata copy of the zone.
      Timezone = "symlink";
      # The microVM is the isolation boundary so we don't need another one here.
      # A shared uid range keeps nested sandboxes (bwrap, rootless containers) simple.
      PrivateUsers = "no";
    };
    Network.Private = false;
  };

  systemd.services."raft-rootfs-bootstrap" = {
    description = "Bootstrap the Debian rootfs for the Raft Computer container";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    before = [ "systemd-nspawn@${machine}.service" ];
    requiredBy = [ "systemd-nspawn@${machine}.service" ];
    unitConfig.ConditionPathExists = "!${root}/etc/os-release";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = bootstrap;
      TimeoutStartSec = "30min";
    };
  };

  systemd.services."systemd-nspawn@${machine}" = {
    overrideStrategy = "asDropin";
    wantedBy = [ "machines.target" ];
    # Leave headroom so an agent OOM stays inside the container and the VM's
    # own services (qga for backups, tailscale, beszel) keep running.
    serviceConfig = {
      MemoryHigh = "85%";
      MemoryMax = "92%";
    };
  };

  zramSwap = {
    enable = true;
    memoryPercent = 50;
  };

  # Tailscale SSH was briefly enabled here and RunSSH persists in tailscaled's
  # prefs; it would bypass sshd's per-key restrictions.
  services.tailscale.extraSetFlags = [ "--ssh=false" ];
}
