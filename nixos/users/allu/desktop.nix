{ config, pkgs, lib, ... }:

{
  # Empty decoration-layout strips close/minimize/maximize from GTK
  # client-side title bars (niri's prefer-no-csd already asks for SSD, but
  # not every app honors it - this catches the GTK ones that don't).
  gtk = {
    gtk3.extraConfig."gtk-decoration-layout" = ":";
    gtk4.extraConfig."gtk-decoration-layout" = ":";
  };

  programs = {
    foot = {
      enable = true;
      settings = {
        main = {
          font = "Aporetic Serif Mono:size=10";
          font-bold = "Aporetic Serif Mono:size=10";
          font-italic = "Aporetic Serif Mono:size=10";
          font-bold-italic = "Aporetic Serif Mono:size=10";
          # default is 700x500; doubled in both directions
          initial-window-size-pixels = "1400x1000";
        };
      };
    };

    brave = {
      enable = true;
      commandLineArgs = [ "--enable-features=UseOzonePlatform --ozone-platform=wayland" ];
    };

    zed-editor = {
      enable = true;
      extensions = [ "marksman" ];
      extraPackages = [ pkgs.marksman ];
      # Stylix injects theme ("Base16 Humanoid light") and buffer/UI fonts;
      # mutableUserSettings defaults to true so in-app edits still work.
      userSettings = {
        disable_ai = true;
        auto_update = false;
        telemetry = {
          diagnostics = false;
          metrics = false;
        };
        vim_mode = true;
        vim = {
          use_system_clipboard = "always";
          use_smartcase_find = true;
        };
        soft_wrap = "editor_width";
        show_whitespaces = "trailing";
        format_on_save = "on";
        gutter.line_numbers = false;
        minimap.show = "never";
        toolbar.breadcrumbs = false;
        tab_bar.show = false;
        file_scan_exclusions = [
          "**/.git"
          "**/node_modules"
          "**/*data*"
          "**/.micromamba"
          "**/.pixi"
          "**/*.html"
        ];
        terminal = {
          font_family = "Aporetic Serif Mono";
          font_size = 13;
          blinking = "on";
        };
        languages.Markdown.language_servers = [ "marksman" ];
        lsp.marksman.binary.path = "${pkgs.marksman}/bin/marksman";
      };
      userKeymaps = [
        {
          context = "vim_mode == normal && !menu";
          bindings = {
            "space space" = "tab_switcher::Toggle";
            "space w v" = "pane::SplitRight";
            "space w s" = "pane::SplitDown";
            "space w b" = "workspace::ToggleLeftDock";
            "space w q" = "pane::CloseActiveItem";
            "space o t" = "workspace::NewCenterTerminal";
            "space f f" = "file_finder::Toggle";
            "space f d" = "project_panel::ToggleFocus";
            "space s d" = "pane::DeploySearch";
            "space s s" = "buffer_search::Deploy";
          };
        }
        {
          context = "vim_mode == visual && !menu";
          bindings = {
            "space s s" = "buffer_search::Deploy";
          };
        }
        {
          context = "Workspace";
          bindings = {
            "alt-x" = "command_palette::Toggle";
            "ctrl-w q" = "pane::CloseActiveItem";
            "ctrl-w v" = "pane::SplitRight";
            "ctrl-w s" = "pane::SplitDown";
            "ctrl-w b" = "workspace::ToggleLeftDock";
            "ctrl-w h" = "workspace::ActivatePaneLeft";
            "ctrl-w j" = "workspace::ActivatePaneDown";
            "ctrl-w k" = "workspace::ActivatePaneUp";
            "ctrl-w l" = "workspace::ActivatePaneRight";
            "ctrl-w w" = "tab_switcher::Toggle";
            "ctrl-w t" = "workspace::NewCenterTerminal";
          };
        }
      ];
    };
  };

  services = {
    # Bar, launcher, notifications, OSD, lockscreen, idle, nightlight,
    # polkit, and clipboard are handled by Noctalia (confs/noctalia.toml).
    tailscale-systray.enable = true;
  };

  home = {
    packages = with pkgs; [
      imv # lightweight Wayland-native photo viewer
      zathura # lightweight vim-keys PDF viewer (bundles mupdf backend)
      chafa file # used by lf-previewer to render image previews
      kdePackages.dolphin # fallback GUI file manager (Luciole is primary via Mod+F and FileChooser portal)
      kdePackages.ark # archive handling; registers Dolphin's extract/compress menu
      kdePackages.kio-extras # kio backends: mtp:/ (phones), network shares, trash
      kdePackages.kdegraphics-thumbnailers kdePackages.ffmpegthumbs # thumbnails
      kdePackages.plasma-integration # KDE Qt platform theme; makes kdeglobals authoritative
      papirus-icon-theme # fallback target for Chicago95's Inherits= chain
      p7zip # 7z format backend for ark
    ];

    pointerCursor = {
      enable = true;
      gtk.enable = true;
      x11.enable = true;
      package = pkgs.bibata-cursors;
      name = "Bibata-Modern-Ice";
      size = 16;
    };

    file = {
      ".local/bin/move_conditional.sh" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          direction="$1"
          is_floating=$(niri msg --json focused-window | jq '.is_floating')
          
          if [ "$is_floating" = "true" ]; then
            niri msg action "move-window-to-workspace-''${direction}"
          else
            niri msg action "move-window-''${direction}-or-to-workspace-''${direction}"
          fi
        '';
      };

      # Window sequencer for niri: one remembered size (width height) per app-id,
      # applied to every new window whether it tiles or floats, plus the last
      # floating position. Windows opening on workspace 2 get floated; every
      # other workspace tiles, stacking a new window under the column on its
      # left when both heights fit the output.
      # Started from niri.kdl (spawn-sh-at-startup).
      ".local/bin/niri-autostack" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          # Keep in sync with niri.kdl layout: gaps between tiles, and whatever
          # vertical space is left outside the column (0: struts cancel the gaps).
          gaps=16
          outer=0
          float_ws=2 # windows opening on this workspace index get floated; all others tile
          default_size="50% 60%" # width height for an app with no remembered size
          state="''${XDG_STATE_HOME:-$HOME/.local/state}/niri-autostack-sizes"
          mkdir -p "$(dirname "$state")"
          # size: app-id -> "W H [X Y]" (W is - when only a tiled height is known,
          # X Y is the last floating position)
          # tracked: windows whose resizes get remembered (not dialogs)
          declare -A app size tracked
          [[ -r $state ]] && source "$state"

          where() { # <window id> <wanted height> -> skip | float | stack | tile
            jq -rn --argjson id "$1" --arg h "$2" --argjson idx "$float_ws" \
              --argjson gaps "$gaps" --argjson outer "$outer" \
              --argjson w "$(niri msg --json windows)" \
              --argjson ws "$(niri msg --json workspaces)" \
              --argjson outs "$(niri msg --json outputs)" '
                ($w[] | select(.id == $id)) as $new
                | $new.layout.pos_in_scrolling_layout as $pos
                | if $new.is_floating or $pos == null then "skip" else
                    ($ws[] | select(.id == $new.workspace_id)) as $wsp
                    | if $wsp.idx == $idx then "float" else
                        $outs[$wsp.output].logical.height as $H
                        | (if $h | endswith("%")
                           then ($h | rtrimstr("%") | tonumber) * $H / 100
                           else $h | tonumber end) as $want
                        | [$w[] | select(.workspace_id == $new.workspace_id
                            and .layout.pos_in_scrolling_layout[0] == $pos[0] - 1)
                            | .layout.tile_size[1]] as $left
                        | ($new.layout.tile_size[1] - $new.layout.window_size[1]) as $deco
                        | if ($left | length) > 0
                            and ($left | add) + $want + $deco + $gaps * ($left | length) + $outer <= $H
                          then "stack" else "tile" end
                      end
                  end'
          }

          niri msg --json event-stream | jq --unbuffered -r '
            (.WindowsChanged.windows[]? | select(.app_id)
              | "seen \(.id) \(.is_floating) \(.app_id)"),
            (.WindowOpenedOrChanged.window | select(.app_id) | "open \(.id) \(.app_id)"),
            (.WindowLayoutsChanged.changes[]?
              | "size \(.[0]) \(.[1].pos_in_scrolling_layout != null) \(.[1].window_size[0]) \(.[1].window_size[1]) \(.[1].tile_pos_in_workspace_view // [] | join(" "))"),
            (.WindowClosed | select(.) | "close \(.id)")' |
          while read -r ev id arg; do
            case $ev in
              seen) # windows from before this script started; floating ones may be dialogs
                read -r floating a <<< "$arg"
                app[$id]=$a
                [[ $floating == false ]] && tracked[$id]=1 ;;
              close) unset "app[$id]" "tracked[$id]" ;;
              size)
                a=''${app[$id]}
                [[ $a && ''${tracked[$id]} ]] || continue
                read -r tiled w h x y <<< "$arg"
                # a tiled window's width belongs to its column and it has no
                # position, so keep the old ones
                [[ $tiled == true ]] && { read -r w _ x y <<< "''${size[$a]}"; w=''${w:--}; }
                new="$w $h''${x:+ $x $y}"
                if [[ ''${size[$a]} != "$new" ]]; then
                  size[$a]=$new
                  declare -p size > "$state"
                fi ;;
              open) # also fires on title changes etc; only act on first sight
                [[ ''${app[$id]} ]] && continue
                app[$id]=$arg
                read -r w h x y <<< "''${size[$arg]:-$default_size}"
                mode=$(where "$id" "$h")
                [[ $mode == skip || -z $mode ]] && continue
                tracked[$id]=1
                [[ $mode == float ]] && niri msg action move-window-to-floating --id "$id"
                [[ $mode == stack ]] && niri msg action consume-or-expel-window-left --id "$id"
                # a stacked window takes the width of its column
                [[ $mode != stack && $w != - ]] && niri msg action set-window-width --id "$id" "$w"
                niri msg action set-window-height --id "$id" "$h"
                [[ $mode == float && $x ]] && niri msg action move-floating-window --id "$id" -x "$x" -y "$y" ;;
            esac
          done
        '';
      };

      # shortcut: Noctalia 5.6 lacks built-in color-pick, drop when nixpkgs hits 5.7+
      ".local/bin/pick-color" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          # hyprpicker -a copies the picked hex straight to the clipboard
          color=$(hyprpicker -a)
          [ -n "$color" ] && notify-send "Color picked" "$color"
        '';
      };

      ".local/bin/lf-previewer" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          # lf calls this as: lf-previewer <path> <preview-width> <preview-height> <x> <y>
          file="$1"
          width="$2"
          height="$3"

          case "$(file --mime-type -Lb "$file")" in
            image/*)
              chafa --format=sixels --size="$width"x"$height" "$file"
              ;;
            *)
              bat --color=always --style=numbers --line-range=:500 "$file" 2>/dev/null || cat "$file"
              ;;
          esac
        '';
      };

      ".local/bin/keep-awake" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          # Exit 0 (veto the idle suspend) while a text login is open (SSH or
          # another VT) or a detached tmux session is left running jobs.
          for s in $(loginctl list-sessions --no-legend | awk '$6 == "user" {print $1}'); do
            [[ $(loginctl show-session "$s" -p Type --value) == tty ]] && exit 0
          done
          tmux list-sessions -F '#{session_attached}' 2>/dev/null | grep -qx 0
        '';
      };
    };
  };

  # KDE apps take their icon theme from kdeglobals, which stylix's KDE target
  # does not write; it only covers fonts and colours. KConfig cascades, so this
  # minimal file overrides just [Icons] and leaves the rest coming from the
  # stylix-kde-config dir on XDG_CONFIG_DIRS. Nix-managed means read-only -
  # fine here since nothing running writes kdeglobals without a Plasma session.
  # Font sizes come from stylix so a family change there still propagates here;
  # only the point size is overridden, since Qt renders these a shade larger
  # than the GTK side at the same nominal size.
  # Compositor and shell configs: live here so headless hosts stay clean.
  xdg.configFile."niri/config.kdl".source = ./confs/niri.kdl;
  xdg.configFile."noctalia/config.toml".source = ./confs/noctalia.toml;
  xdg.configFile."noctalia/palettes/Deskmeat.json".source = ./confs/noctalia-palette.json;
  xdg.configFile."luciole/config.toml".text = ''
    schema_version = 1

    [browser]
    color_scheme = "auto"
    density = "compact"
    compact_menus = true
    corner_radius_scale = 0.0
    always_show_tab_bar = false
    list_icon_size = 16
    grid_icon_size = 48
    miller_icon_size = 16
    chooser_list_icon_size = 16
    chooser_grid_icon_size = 48
    sidebar_width = 168
    preview_width = 240
    terminal_command = "foot"
  '';
  xdg.configFile."luciole/colors.toml".source = ./confs/luciole-colors.toml;

  xdg.configFile."kdeglobals".text =
    let
      f = config.stylix.fonts;
      kdeFont = name: size: "${name},${toString size},-1,5,50,0,0,0,0,0";
      ui = f.sizes.applications - 1;
    in ''
      [Icons]
      Theme=Chicago95

      [General]
      font[$i]=${kdeFont f.sansSerif.name ui}
      menuFont[$i]=${kdeFont f.sansSerif.name ui}
      toolBarFont[$i]=${kdeFont f.sansSerif.name ui}
      smallestReadableFont[$i]=${kdeFont f.sansSerif.name (ui - 1)}
      fixed[$i]=${kdeFont f.monospace.name ui}
    '';

  # Qt widget style. Stylix's qt target pins style.name = "kvantum"; the Win9x
  # look wants Qt's own built-in Windows style (shipped in qtbase, no package),
  # so that target is off here and qt is configured directly. Costs stylix's
  # Qt colour theming - the Windows style brings its own grey palette anyway.
  stylix.targets.qt.enable = false;
  # platformTheme "kde" loads KDEPlasmaPlatformTheme6.so from
  # plasma-integration, which is what actually reads kdeglobals for fonts,
  # icons and colours. The previous "qtct" resolved to QT_QPA_PLATFORMTHEME=
  # qt5ct, a plugin no Qt6 app can load, so Dolphin silently fell back to
  # Qt's built-in defaults and ignored kdeglobals entirely.
  qt = {
    enable = true;
    platformTheme.name = "kde";
    style.name = "Windows";
  };

  xdg = {
    # No xdg.mimeApps here on purpose: it makes mimeapps.list a read-only
    dataFile = {
      "applications/pick-color.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=Color Picker
        Comment=Pick a color from the screen and copy its hex code
        Exec=pick-color
        Icon=gtk-color-picker
        Categories=Utility;
        Terminal=false
      '';

      "applications/monitor-layout.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=Monitor Layout
        Comment=Arrange and configure connected displays
        Exec=wdisplays
        Icon=video-display
        Categories=Settings;
        Terminal=false
      '';

      "applications/font-viewer.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=Font Viewer
        Comment=Preview installed fonts
        Exec=foot -e fontpreview
        Icon=preferences-desktop-font
        Categories=Utility;
        Terminal=false
      '';

      # plain foot; foot.desktop exists too but is named "Foot", this keeps the
      # two terminal entries next to each other in fuzzel
      "applications/foot-plain.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=Terminal
        Comment=Open a foot terminal
        Exec=foot
        Icon=utilities-terminal
        Categories=System;
        Terminal=false
      '';

      # same session tmux attaches/creates as the `tux` shell alias
      "applications/foot-tmux.desktop".text = ''
        [Desktop Entry]
        Type=Application
        Name=Terminal (tmux)
        Comment=Open a foot terminal attached to the main tmux session
        Exec=foot -e ${pkgs.tmux}/bin/tmux new-session -A -s main
        Icon=utilities-terminal
        Categories=System;
        Terminal=false
      '';
    };
  };
}
