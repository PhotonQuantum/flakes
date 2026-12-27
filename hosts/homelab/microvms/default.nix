{
  inputs,
  lib,
  pkgs,
  ...
}:
let
  homelabSecrets = import ../../../secrets/homelab.nix;
  homeAssistantThreadRadio = homelabSecrets.usbDevices.homeAssistantThreadRadio;
  inventory = import ./inventory.nix { inherit inputs lib; };
  inherit (inventory)
    vmLib
    volumePath
    certDefaults
    resolvedGroups
    resolvedMachines
    vmTopology
    allMachineConfigs
    ;
  volumeDirs = lib.unique (
    lib.concatMap (
      machine:
      lib.optionals (machine.dataVolumeResolved != null) [
        (builtins.dirOf machine.dataVolumeResolved.hostImagePath)
      ]
      ++ lib.optionals (machine.tailscale.enable or false) [
        "${volumePath}/${machine.name}"
      ]
    ) allMachineConfigs
  );
in
{
  imports = [
    ./backup.nix
    (import ./acme.nix {
      inherit
        lib
        certDefaults
        resolvedMachines
        volumePath
        ;
    })
    (import ./network {
      inherit
        lib
        homelabSecrets
        resolvedGroups
        resolvedMachines
        ;
    })
  ];

  systemd.tmpfiles.rules = map (dir: "v ${dir} 0770 microvm kvm - -") volumeDirs ++ [
    # Each VM boot opens a new journal that is never archived, so journal-remote's
    # own MaxUse vacuuming never removes any.
    "e /var/log/journal/remote - - - m:30d"
  ];

  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTR{idVendor}=="${lib.removePrefix "0x" homeAssistantThreadRadio.vendorId}", ATTR{idProduct}=="${lib.removePrefix "0x" homeAssistantThreadRadio.productId}", GROUP="kvm", MODE="0660"
  '';

  services.journald.remote = {
    enable = true;
    settings.Remote = {
      SplitMode = "host";
      MaxUse = "5G";
      KeepFree = "10G";
    };
  };

  systemd.services.systemd-journal-remote.serviceConfig.ExecStart = lib.mkForce [
    ""
    "${pkgs.systemd}/lib/systemd/systemd-journal-remote --output=/var/log/journal/remote/"
  ];

  systemd.sockets.systemd-journal-remote.listenStreams = lib.mkForce [
    ""
    "vsock::19534"
  ];

  microvm = {
    autostart = builtins.attrNames resolvedMachines;
    vms = builtins.listToAttrs (
      map (
        machine:
        vmLib.mkVmEntry {
          spec = machine;
          inherit vmTopology;
        }
      ) allMachineConfigs
    );
  };
}
