# hosts/desktop.nix
# The "full desktop" layer: everything that assumes a screen, sound,
# bluetooth, and real spinning hardware. Imported by the graphical hosts
# (deskmeat, oldlenno) alongside base.nix; headless hosts (wsl-nix) import
# base.nix only. Theming for this layer is hosts/stylix.nix, kept separate
# since it is toggled/tweaked independently.
{ config, lib, pkgs, inputs, ... }:

let
  luciole = inputs.luciole.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  # Binary cache for Luciole (avoids local C++23 + glycin/gdk-pixbuf rebuilds).
  nix.settings = {
    extra-substituters = [ "https://noctalia.cachix.org" ];
    extra-trusted-public-keys = [ "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4=" ];
  };
  # The home router's DHCP hands out the search domain ts.net, and its DNS
  # answers <name>.ts.net with an OpenDNS block page; nix then resolved
  # github.com.ts.net and failed every fetch with a certificate error.
  networking.resolvconf.extraConfig = "domain_blacklist='ts.net'";

  environment = {
    # GTK apps with a native file chooser (Firefox family, GTK3/4 apps) go
    # through the portal, so they get the same KDE dialog as everything else.
    sessionVariables.GTK_USE_PORTAL = "1";
    systemPackages = with pkgs; [
      # Spinning disks
      hd-idle
      # Default terminal
      foot
      # Media & Files
      vlc ffmpeg fdupes exfatprogs
      # gparted's launcher runs `xhost +SI:localuser:root` so the pkexec'd root
      # process may open the (Xwayland) display; without xhost it dies with
      # "Authorization required, but no authorization protocol specified".
      xhost
      # Other GUI
      luciole
      transmission_4-qt keepassxc gimp3-with-plugins
      eduvpn-client openvpn libreoffice-qt thunderbird
    ];
    pathsToLink = [
      "/share/applications"
      "/share/wayland-sessions"
      "/share/xdg-desktop-portal"
    ];
  };

  fonts.packages = with pkgs; [
    # Font packs for compatibility
    unifont corefonts vista-fonts noto-fonts liberation_ttf
    # Pretty symbol packs, often used as fallback symbols
    font-awesome material-icons powerline-symbols
    # Some fonts
    aporetic ibm-plex vt323 fixedsys-excelsior
    hack-font source-code-pro
    merriweather merriweather-sans
  ];

  xdg.mime.defaultApplications = {
    "inode/directory" = "dev.noctalia.luciole.desktop";
  };

  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      luciole
      xdg-desktop-portal-gnome
      xdg-desktop-portal-gtk
    ];
    # XDG_CURRENT_DESKTOP=niri, so niri-portals.conf applies. Override
    # FileChooser to use Luciole first (with GTK fallback); mkForce because the
    # niri module pins FileChooser to gtk itself.
    config.niri."org.freedesktop.impl.portal.FileChooser" = lib.mkForce [ "luciole" "gtk" ];
  };

  # Setuid pkexec wrapper in /run/wrappers/bin. polkitd itself already runs
  # (udisks/blueman activate it), but without this pkexec on PATH is the
  # plain store binary: "pkexec must be setuid root". gparted's launcher and
  # anything else escalating through polkit need it; polkit-gnome (in
  # users/allu/desktop.nix) supplies the password dialog.
  security.polkit.enable = true;

  ## Bluetooth
  hardware.bluetooth.enable = true;

  services = {
    displayManager.noctalia-greeter = {
      enable = true;
      passwordlessSyncUsers = [ "allu" ];
      cursorTheme = {
        package = pkgs.bibata-cursors;
        name = "Bibata-Modern-Ice";
      };
      settings = {
        appearance = {
          scheme = "Synced";
          theme_mode = "light";
          corner_radius_scale = 0.0;
          wallpaper = {
            path = "color:#2c5150";
            fill_color = "#2c5150";
            blur = 0.0;
            tint = 0.0;
          };
          palette = {
            primary = "#e78a4e";
            on_primary = "#1e1e1e";
            secondary = "#3d3d3d";
            on_secondary = "#f8f8f2";
            tertiary = "#2c5150";
            on_tertiary = "#e8f0ea";
            error = "#c60c30";
            on_error = "#f8f8f2";
            surface = "#e8f0ea";
            on_surface = "#364c40";
            surface_variant = "#f2f6f3";
            on_surface_variant = "#4f6659";
            outline = "#364c40";
            shadow = "#000000";
            hover = "#d8d8d8";
            on_hover = "#1e1e1e";
          };
        };
        cursor.size = 16;
        keyboard = {
          layout = "ee";
          variant = "us";
        };
      };
    };
    blueman.enable = true;
    # Keyboard layout only. Xorg never runs under niri, but graphical-desktop
    # still writes 00-keyboard.conf from these, which is where niri reads it.
    xserver = {
      xkb.layout = "ee";
      xkb.variant = "us";
    };
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };
    udisks2.enable = true; # removable-media mount backend Dolphin drives via solid
    # gvfs: kept for the libmtp udev rules it installs (phones over USB, which
    # Dolphin reaches as mtp:/ through kio-extras) and for trash/network in
    # GTK apps' file dialogs. Also flips programs.fuse on.
    gvfs.enable = true;
  };

  ## Extras
  systemd.services = {
    # Spin down HDDs after 5 minutes
    hd-idle = {
      description = "External HD spin down daemon";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "simple";
        ExecStart = "${pkgs.hd-idle}/bin/hd-idle -i 300";
      };
    };
  };
}
