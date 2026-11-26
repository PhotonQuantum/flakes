{ lib, pkgs, ... }:
let
  rift = "${pkgs.rift}/Applications/Rift.app/Contents/MacOS/rift";
  sketchybar = lib.getExe pkgs.sketchybar;

  workspaceNames = lib.strings.stringToCharacters "123456789ABCDEF";

  toMain = cmd: [
    cmd
    { binding_mode = "default"; }
  ];
  # BSP has no toggle_stack, so stack the whole focused workspace by switching
  # its layout mode. The BSP tree is saved first and restored on the way back;
  # rift matches windows opened, closed or moved in between.
  toggleStack = pkgs.writeShellScript "rift-toggle-stack" ''
    set -u
    cli=${pkgs.rift}/bin/rift-cli
    state="''${XDG_STATE_HOME:-$HOME/.local/state}/rift-stack"
    mkdir -p "$state"

    IFS=$'\t' read -r name mode < <(
      $cli query workspaces |
        ${lib.getExe pkgs.jq} -r '.[] | select(.is_focused) | [.name, .layout_mode] | @tsv'
    )
    [ -n "''${name:-}" ] || exit 1
    saved="$state/$name.ron"

    if [ "$mode" != stack ]; then
      $cli execute save-layout "$saved" && $cli execute workspace set-layout stack
    elif [ -f "$saved" ]; then
      out=$($cli execute load-layout "$saved" --scope workspace 2>&1)
      rm -f "$saved"
      case "$out" in
        *"Could not restore"*) $cli execute workspace set-layout bsp ;;
      esac
    else
      $cli execute workspace set-layout bsp
    fi
  '';

  osascript = script: {
    exec = [
      "osascript"
      "-e"
      script
    ];
  };

  directions = {
    H = "left";
    J = "down";
    K = "up";
    L = "right";
  };
  perDirection = f: lib.mapAttrs' f directions;

  config = {
    settings = {
      default_disable = false;
      focus_follows_mouse = false;
      mouse_follows_focus = false;
      hot_reload = true;
      # Lets sketchybar reconnect whenever rift (re)starts.
      run_on_start = [ "${sketchybar} --trigger rift_ready" ];

      layout = {
        mode = "bsp";
        stack = {
          stack_offset = 30.0;
          default_orientation = "horizontal";
        };
        gaps = {
          outer = {
            top = 5;
            left = 5;
            bottom = 45;
            right = 5;
          };
          inner = {
            horizontal = 10;
            vertical = 10;
          };
        };
      };

      ui = {
        menu_bar.enabled = false;
        stack_line = {
          thickness = 20.0;
          horiz_placement = "bottom";
        };
      };
    };

    virtual_workspaces = {
      mode = "global";
      default_workspace_count = lib.length workspaceNames;
      workspace_names = workspaceNames;
      default_workspace = 0;
      workspace_rules = [
        {
          workspace = "6";
          display = "left";
        }
      ];
      # rift applies only the most specific matching rule. Every rule carries
      # ax_role so the catch-all below is the least specific; app rules are listed
      # before the tile-capable exception so they win its specificity tie.
      app_rules =
        let
          window = rule: { ax_role = "AXWindow"; } // rule;
          assign =
            workspace: focus: app_id:
            window { inherit app_id workspace focus; };
        in
        map (assign "4" false) [
          "com.tencent.qq"
          "com.tencent.xinWeChat"
          "ru.keepcoder.Telegram"
        ]
        ++ map (assign "5" false) [
          "com.tinyspeck.slackmacgap"
          "com.hnc.Discord"
          "org.zulip.zulip-electron"
          "im.riot.app"
        ]
        ++ map (assign "3" true) [ "com.microsoft.VSCode" ]
        ++ map (assign "2" true) [
          "company.thebrowser.Browser"
          "com.vivaldi.Vivaldi"
        ]
        ++ map window [
          {
            app_name = "Cursor";
            workspace = "3";
            focus = true;
          }
          {
            title_regex = ".+ — 1Password";
            floating = true;
          }
          # AeroSpace treats Xcode's Open Quickly panel as a popup, not a window.
          {
            app_id = "com.apple.dt.Xcode";
            title_regex = "^Open Quickly$";
            manage = false;
          }
          # Windows that can join Split View (SLSWindowTags::FULL_SCREEN_TILE_CAPABLE) tile.
          { window_tags = 144115188075855872; }
          # Everything else (settings panes, calculators, open panels, Stickies) floats.
          { floating = true; }
        ];
    };

    keys = {
      "Alt + W" = "close_window";
      "Alt + Slash" = "toggle_orientation";
      "Alt + Comma" = {
        exec = [ "${toggleStack}" ];
      };
      "Alt + Shift + Minus" = {
        resize_window_shrink = "smart";
      };
      "Alt + Shift + Equal" = {
        resize_window_grow = "smart";
      };
      "Alt + Tab" = "switch_to_last_workspace";
      "Alt + Shift + Tab" = {
        move_workspace_to_display = {
          selector = "right";
          wrap_around = true;
        };
      };
      "Alt + Shift + Semicolon" = {
        binding_mode = "service";
      };
    }
    // perDirection (key: dir: lib.nameValuePair "Alt + ${key}" { move_focus = dir; })
    // perDirection (key: dir: lib.nameValuePair "Alt + Shift + ${key}" { move_node = dir; })
    // lib.listToAttrs (
      lib.imap0 (
        idx: name: lib.nameValuePair "Alt + ${name}" { switch_to_workspace = idx; }
      ) workspaceNames
    )
    // lib.listToAttrs (
      lib.imap0 (
        idx: name:
        lib.nameValuePair "Alt + Shift + ${name}" {
          move_window_to_workspace = {
            workspace = idx;
            follow = true;
          };
        }
      ) workspaceNames
    );

    binding_modes.service = {
      "Escape" = toMain "reload_config";
      "Shift + Enter" = toMain "reload_config";
      "F" = toMain "toggle_window_floating";
      "Alt + Shift + F" = toMain "toggle_fullscreen";
      "Down" = osascript "set volume output volume (output volume of (get volume settings) - 6)";
      "Up" = osascript "set volume output volume (output volume of (get volume settings) + 6)";
      "Shift + Down" = toMain (osascript "set volume output volume 0");
    }
    // perDirection (
      key: dir:
      lib.nameValuePair "Alt + Shift + ${key}" (toMain {
        join_window = dir;
      })
    );
  };
in
{
  xdg.configFile."rift/config.toml".source = (pkgs.formats.toml { }).generate "rift-config" config;

  # Same label as `rift service install`, so `rift service restart` keeps working.
  launchd.agents.rift = {
    enable = true;
    config = {
      Label = "git.acsandmann.rift";
      ProgramArguments = [ rift ];
      EnvironmentVariables = {
        PATH = "/run/current-system/sw/bin:/usr/bin:/bin:/usr/sbin:/sbin";
        RUST_LOG = "error,warn,info";
      };
      RunAtLoad = true;
      KeepAlive = {
        SuccessfulExit = false;
        Crashed = true;
      };
      StandardOutPath = "/tmp/rift_lightquantum.out.log";
      StandardErrorPath = "/tmp/rift_lightquantum.err.log";
      ProcessType = "Interactive";
      LimitLoadToSessionType = "Aqua";
      Nice = -20;
    };
  };

  services.jankyborders = {
    enable = true;
    settings = {
      active_color = "0xccf52891";
      inactive_color = "0xff494d64";
      ax_focus = true;
      hidpi = true;
      width = 7.5;
    };
  };
}
