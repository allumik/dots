# hosts/deskmeat.nix
# The main home workstation. Monolithic: hardware, networking, services,
# packages, and user wiring all live here; shared config is in base.nix
# (imported) and stylix.nix (imported, theming).
{ config, lib, pkgs, inputs, modulesPath, ... }:

let
  # https://github.com/NixOS/nixpkgs/issues/475732 for python314
  py-env = pkgs.python314.withPackages (ps: with ps; [
    pip setuptools
    numpy numba pandas scipy scikit-learn
    matplotlib ipykernel
    # torch: not here. torchWithRocm drags in ~12GB of ROCm (rocfft,
    # miopen, composable_kernel, hipblaslt) that is re-fetched on every
    # nixpkgs bump. Use a container or pixi for GPU torch, as below.
    west # for zmk
  ]);

  # minimal R tidyverse env, use pixi for other stuff
  r-env = pkgs.rWrapper.override { packages = with pkgs.rPackages; [
    # basic dev env with parallel support
    languageserver tidyverse foreach doParallel BiocParallel openssl
    # support for common files and libs
    quarto readxl jsonlite dotenv
  ]; };

  pkgs_list = with pkgs; [
    # GUI Apps
    veracrypt gparted scarlett2 alsa-scarlett-gui qdigidoc
    digikam audacity omnissa-horizon-client calibre

    # desktop stuff
    nirius chameleos waycorner udiskie xwayland-satellite swaybg wdisplays hyprpicker fontpreview
    playerctl brightnessctl

    # Gaming
    winetricks wineWow64Packages.stable wineWow64Packages.fonts
    lutris protonup-qt
    discord gamma-launcher

    # Containers
    fuse3 fuse-overlayfs quickemu podman-tui podman-compose

    # Other Tools
    openconnect wl-clipboard gdrive3 pandoc quarto texliveSmall wakeonlan nextflow
    nixfmt nixd html-tidy shellcheck-minimal isort ispell # some spell~swords~checker functionality
    typst typstyle # latex reborn
    beets # music library manager
    dfu-util # for the keyboard gods
    vmtouch # `vmtouch -t <file>`: read a file once so it lands in RAM and the bcache
    claude-code bubblewrap nix-bubblewrap # yes...
    # Electron picks its credential store from XDG_CURRENT_DESKTOP; "niri" is
    # unknown to it, so it falls back to plain-text "basic" and warns that the
    # sign-in won't be saved. Force libsecret so it uses gnome-keyring.
    ((inputs.claude-desktop.packages.x86_64-linux.default.override {
      commandLineArgs = "--password-store=gnome-libsecret";
    }).overrideAttrs (old: {
      # The Code tab runs a CLI the app downloads itself, and its updater polls
      # the `stable` release pointer, weeks behind `latest` (new models need a
      # newer CLI: "Update to 2.1.280+ to use Opus 5.5"). Point it at `latest`.
      # Same length, so the asar's file offsets stay valid; the grep fails the
      # build if a new app version no longer has the string.
      postInstall = (old.postInstall or "") + ''
        asar=$out/lib/claude-desktop/resources/app.asar
        grep -q -F '/stable`' "$asar"
        sed -i 's|/stable`|/latest`|' "$asar"
      '';
    }))

    # AMD ROCm thingies - use docker containers for more up to date support
    rocmPackages.amdsmi rocmPackages.rocm-core rocmPackages.rocm-device-libs nvtopPackages.amd

    # DEV ENV from above
    py-env r-env
  ];
in
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix") # hardware detection helper
    ./base.nix # Shared headless config: nix/locale/CLI tools/ssh/gc
    ./desktop.nix # The graphical layer: fonts, portals, pipewire, bluetooth, GUI apps
    ./stylix.nix # Unified GTK/Qt/fuzzel/waybar theming
    ../users/jane.nix # Jane's account, ephemeral credentials
  ];

  ## Nixpkgs platform / config
  nixpkgs.hostPlatform = "x86_64-linux";

  ## Bootloader
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Kernel modules and initrd
  boot.kernelPackages = pkgs.linuxPackages_zen; # zen's current bzImage output is broken upstream; normal might be more stable for network anyway
  boot.kernelModules = [ "amdgpu" "kvm-amd" "drivetemp" "nct6775" ]; # drivetemp: SATA drive temps; nct6775: board fans (NCT6798D)
  # X570M Pro4: ahci/sd_mod for the SATA drives (Ultra 3D, Exos), usb_storage for
  # a rescue stick. Compare against `nixos-generate-config --show-hardware-config`.
  boot.initrd.availableKernelModules = [ "nvme" "xhci_pci" "ahci" "usb_storage" "usbhid" "sd_mod" ];
  boot.consoleLogLevel = 3; # suppress kernel INFO spam on the console tuigreet draws on

  # Filesystems and Swap
  fileSystems."/" = { device = "/dev/disk/by-uuid/fae35e59-edc7-41b1-9d8c-8cc5bead8d11"; fsType = "ext4"; };
  fileSystems."/boot" = { device = "/dev/disk/by-uuid/D63B-498A"; fsType = "vfat"; options = [ "fmask=0022" "dmask=0022" "nofail" ]; };

  # Primary SATA Storage (SD Ultra 3D)
  fileSystems."/mnt/data_main" = {
    device = "/dev/disk/by-uuid/f0b1c5e8-5227-44d3-bd01-ec7b7b655205";
    fsType = "ext4";
    options = [ "users" "nofail" "relatime" "x-gvfs-show" "exec" ];
  };

  # Secondary SATA Storage (Crucial BX500)
  fileSystems."/mnt/data_extra" = {
    device = "/dev/disk/by-uuid/00c47e7d-748e-4cf8-b6f7-0a1dd14b9fdc";
    fsType = "ext4";
    options = [ "users" "nofail" "relatime" "x-gvfs-show" "exec" ];
  };

  # Exos 12 TB HDD (was VeraCrypt until 2026-11): ext4 on /dev/bcache0, with the Exos as
  # backing device and Optane p2 as a writethrough cache. UUID fixed with `mkfs.ext4 -U`.
  fileSystems."/mnt/data_big" = {
    device = "/dev/disk/by-uuid/a91f5142-5ce7-469d-a396-870aa7bf1497";
    fsType = "ext4";
    # noatime: reading a file never writes, so a movie served from cache leaves the HDD asleep
    options = [ "users" "nofail" "noatime" "x-gvfs-show" "exec" ];
  };

  # Cache every read of data_big on the Optane, so a movie read once (vmtouch -t) plays
  # from the cache while the Exos sleeps. By default bcache skips sequential reads (>4 MB)
  # and bypasses the cache when it is slow; both off. sysfs forgets this, so set it every boot.
  systemd.services.bcache-tune = {
    wantedBy = [ "multi-user.target" ];
    after = [ "local-fs.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      for d in /sys/block/bcache*/bcache; do
        [ -e "$d" ] || continue
        echo 0 > "$d/sequential_cutoff"
        [ -e "$d/cache" ] || continue
        echo 0 > "$d/cache/congested_read_threshold_us"
        echo 0 > "$d/cache/congested_write_threshold_us"
      done
    '';
  };

  # Swap on the Optane 900P p1. By UUID: the two NVMe controllers renumber. The
  # UUID is fixed with `mkswap -U` at creation. No hibernation (see nohibernate below).
  swapDevices = [ { device = "/dev/disk/by-uuid/f6f6db79-91a7-40b8-b250-adc01fdf90cc"; } ];
  # High on purpose: swap on the Optane is faster than rereading file cache from any other drive.
  boot.kernel.sysctl = { "vm.swappiness" = 100; };
  boot.kernelParams = [
    "zswap.enabled=1" # enables zswap
    "zswap.max_pool_percent=25" # max share of RAM for zswap; small, since the Optane behind it is fast
    "zswap.compressor=lz4"
    "zswap.shrinker_enabled=1" # whether to shrink the pool proactively on high memory pressure
    # iwl*: only act on Intel Wi-Fi. The X570M Pro4 has none on board; drop these
    # four lines unless the new Wi-Fi adapter is an Intel AX200/AX210.
    "iwlwifi.disable_11ax=1"
    "iwlwifi.uapsd_disable=1" # Disable U-APSD to improve stability on some APs
    "iwlwifi.optout_pm=1"
    "iwlmvm.power_scheme=1"
    "pcie_aspm=off"
    # SATA link power saving off (default is med_power_with_dipm): the SanDisk
    # data_main stalled 52 s on writes with it on, aborting ext4's journal (2026-11-07).
    "ahci.mobile_lpm_policy=1"
    # No hibernation and no resume at boot: sleep is suspend-to-RAM only, which keeps
    # the NIC powered for wake-on-LAN. systemd then reports CanHibernate=na.
    "nohibernate"
    "quiet" # also tells systemd to suppress its own unit status lines, not just the kernel
  ];

  # Hardware Support
  hardware = {
    graphics = {
      enable = true;
      package = pkgs.mesa;
      extraPackages = with pkgs; [
        rocmPackages.clr
        rocmPackages.clr.icd
      ];
    };
    amdgpu.overdrive.enable = true;
    enableRedistributableFirmware = true;
    cpu.amd.updateMicrocode = true; # nixos-generate-config default; was missing from the inline hardware config
    keyboard.qmk.enable = true; # for the planck keyboard with vial
    bluetooth = {
      enable = true;
      settings = { General = { Enable = "Source, Sink, Media, Socket"; Experimental = true; }; Policy = { AutoEnable = true; }; };
    };
  };

  environment.sessionVariables.NIXOS_OZONE_WL = "1";
  environment.systemPackages = pkgs_list;

  ## Networking
  networking.hostName = "deskmeat";
  # Trust the Tailscale interface in the firewall
  networking.firewall.trustedInterfaces = [ "tailscale0" ];
  # Wake-on-LAN Configuration
  # enp5s0 = the X570M Pro4's onboard Intel I211, MAC a8:a1:59:12:db:92 (the
  # router's WoL target). Was enp2s0 on the previous board.
  networking.interfaces.enp5s0.wakeOnLan.enable = true;
  networking.firewall.allowedUDPPorts = [ 9 ];
  networking.networkmanager = {
    enable = true;
    wifi.powersave = false; # set it to false just to be sure that it works
    plugins = with pkgs; [ networkmanager-openvpn networkmanager-openconnect ];
  };

  ## Program Settings and Services
  programs = {
    # Drives CHA_FAN3 (front lower intake, feeds the GPU) from the GPU junction
    # temperature, which the BIOS cannot see. Curve is set in the CoolerControl
    # app (stored in /etc/coolercontrol, not here); see hosts/deskmeat-tuning.md.
    # Every other fan stays on its BIOS curve.
    coolercontrol.enable = true;
    niri.enable = true;
    mtr.enable = true;
    virt-manager.enable = true;
    kdeconnect.enable = true;
    steam.enable = true;
    singularity = {
      enable = true; # turn off before ChatGPT 6 is released
      enableFakeroot = true;
      package = pkgs.apptainer;
    };
  };

  security.rtkit.enable = true; # realtime scheduling for pipewire

  services = {
    scx-loader = {
      enable = true;
      config.default_sched = "scx_bpfland"; # https://wiki.cachyos.org/configuration/sched-ext/
    };

    # Remote desktop: Moonlight clients stream from here.
    # capSysAdmin required for KMS capture under niri (Wayland, non-wlroots).
    sunshine = {
      enable = true;
      capSysAdmin = true;
      openFirewall = true;
      # Only KMS capture: probing the portal backend pops a "Share Screen"
      # dialog at every login.
      settings.capture = "kms";
    };

    fstrim.enable = true; # To trim SSD blocks
    flatpak.enable = true;
    # GPU tuning, see hosts/deskmeat-tuning.md. Declared here because LACT keys
    # settings by PCI address and silently fell back to defaults after the board
    # swap. With settings set, /etc/lact/config.yaml is read-only: tune in the
    # GUI only for testing, then copy the values here.
    lact = {
      enable = true;
      settings = {
        version = 7;
        daemon = { log_level = "info"; admin_group = "wheel"; disable_clocks_cleanup = false; };
        apply_settings_timer = 5;
        gpus."1002:7550-1043:061A-0000:0c:00.0" = { # ASUS RX 9070 XT
          fan_control_enabled = false;
          pmfw_options.zero_rpm = true;
          power_cap = 285.0; # stock ~316 W
          performance_level = "auto";
          voltage_offset = -50; # -100 crashed, -70 was borderline
        };
        current_profile = null;
        auto_switch_profiles = false;
      };
    };
    tailscale = {
      enable = true;
      # extraUpFlags = [ "--ssh" ];
    };
    pcscd = {
      enable = true; # smard card reader support
      plugins = [ pkgs.ccid ];
    };
    # login manager
    greetd = {
      enable = true;
      settings = {
        default_session = {
          command = "${pkgs.tuigreet}/bin/tuigreet --time --cmd ${config.programs.niri.package}/bin/niri-session";
          user = "greeter";
        };
      };
    };
    gnome.gnome-keyring.enable = true; # secret service

    # Always-on RNNoise denoiser wrapping just the C270 webcam mic. 
    # Creates a "Noise Canceling Source" as the input instead of the raw webcam.
    pipewire.extraConfig.pipewire."99-webcam-denoise" = {
      "context.modules" = [
        {
          name = "libpipewire-module-filter-chain";
          args = {
            "node.description" = "Noise Canceling Source";
            "media.name" = "Noise Canceling Source";
            # pipewire's SPA-JSON treats dotted keys as literal flat strings, not
            # nested paths - Nix's `filter.graph = {...}` auto-nests instead, which
            # the filter-chain module can't find ("missing filter.graph property").
            "filter.graph" = {
              nodes = [
                {
                  type = "ladspa";
                  name = "rnnoise";
                  plugin = "${pkgs.rnnoise-plugin}/lib/ladspa/librnnoise_ladspa.so";
                  label = "noise_suppressor_mono";
                  control."VAD Threshold (%)" = 50.0;
                }
              ];
            };
            "capture.props" = {
              "node.name" = "capture.webcam_denoise";
              "node.passive" = true;
              "target.object" = "alsa_input.usb-046d_C270_HD_WEBCAM_200901010001-02.mono-fallback";
            };
            "playback.props" = {
              "node.name" = "rnnoise_source";
              "media.class" = "Audio/Source";
            };
          };
        }
      ];
    };
  };

  systemd = {
    # NixOS otherwise injects a stripped PATH via Environment= on the niri.service
    # unit which shadows the imported user-manager PATH. Disabling the default
    # lets niri inherit the full PATH set up by niri-session.
    user.services.niri.enableDefaultPath = false;

    # `tailscale set` writes to tailscaled.state (not Nix-managed), so it
    # wouldn't survive a reinstall. Reapply on every boot instead.
    services.tailscale-accept-dns-off = {
      description = "Disable Tailscale MagicDNS override";
      after = [ "tailscaled.service" ];
      wants = [ "tailscaled.service" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig.Type = "oneshot";
      script = "${pkgs.tailscale}/bin/tailscale set --accept-dns=false";
    };
  };

  virtualisation = {
    podman = {
      enable = true;
      autoPrune.enable = true;
      dockerCompat = true;
      defaultNetwork.settings.dns_enabled = true;
    };
    libvirtd.enable = true;
    spiceUSBRedirection.enable = true; # Enable USB devices connecting to QEMU spice
  };

  ## User accounts
  users.users.allu = {
    isNormalUser = true; # dunno man
    description = "Alvin Meltsov";
    extraGroups = [ "networkmanager" "wheel" "docker" "libvirtd" "podman" "input" "uinput" ]; # input/uinput: Sunshine input injection
  };
  home-manager.users = {
    # jane: see ../users/jane.nix

    # brave/foot/tailscale-systray etc. are all configured in
    # users/allu/confs/desktop.nix and theme.nix - this used to also carry
    # Plasma-specific power/lock config (programs.plasma.powerdevil/
    # kscreenlocker) from when this host ran Plasma, which doesn't apply to
    # niri and doesn't exist without plasma-manager imported.
    allu = {
      imports = [ ../users/allu/home.nix ../users/allu/desktop.nix ];

      # Two-way sync of ~/Drive with a "Drive" folder on Google Drive.
      # One-time manual setup after switching (not declarable - OAuth):
      #   rclone config          # create a remote named "gdrive", type drive
      #   rclone bisync ~/Drive gdrive:Drive --resync   # establish baseline
      # After that the timer below keeps them in sync unattended.
      home.packages = [ pkgs.rclone ];
      home.file."Drive/.keep".text = "";

      systemd.user.services.rclone-drive-bisync = {
        Unit.Description = "Bisync ~/Drive with Google Drive";
        Service = {
          Type = "oneshot";
          ExecStart = "${pkgs.rclone}/bin/rclone bisync %h/Drive gdrive3:Documents --resilient";
        };
      };

      systemd.user.timers.rclone-drive-bisync = {
        Unit.Description = "Periodic Google Drive bisync";
        Timer = {
          OnBootSec = "5m";
          OnUnitActiveSec = "10m";
        };
        Install.WantedBy = [ "timers.target" ];
      };
    };
  };
}
