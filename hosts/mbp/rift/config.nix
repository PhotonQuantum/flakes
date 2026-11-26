{ pkgs, ... }:
{
  environment.systemPackages = [ pkgs.rift ];

  system.defaults = {
    dock.expose-group-apps = true;
    # rift requires "Displays have separate Spaces".
    spaces.spans-displays = false;
    NSGlobalDomain.NSWindowShouldDragOnGesture = true;
  };
}
