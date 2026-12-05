# deskmeat: thermal, fan and display tuning

Settings that live outside the Nix config (BIOS, LACT, monitor OSD) and get
lost on a CMOS reset, a board or GPU swap, or a LACT config wipe. Measured
2026-12-05. Re-check with `hosts/deskmeat-thermal-test.sh` after changes.

Hardware: Ryzen 9 5950X on ASRock X570M Pro4 (BIOS P5.81), ASUS RX 9070 XT
(Navi 48), Fractal Define 7 Mini, AOC Q27G3XMN on DisplayPort.

## BIOS: fans

ASRock UEFI, Advanced > H/W Monitor (FAN-Tastic Tuning). Each header:
Fan Control Mode = Customize, temperature source = CPU. Fan Step Up/Down a
few seconds so short spikes do not rev the fans.

| Header | Fan | 40 C | 60 C | 72 C | 85 C |
|---|---|---|---|---|---|
| CHA_FAN3/WP (bottom edge, rearmost) | front lower 120 mm Noctua NF-A12x25 G2, feeds the GPU | 30% | 35% | 65% | 100% |
| CHA_FAN2/WP (bottom edge) | front upper 140 mm Noctua | 20% | 25% | 50% | 80% |
| CPU_FAN1 + CPU_FAN2/WP | CPU cooler, 2x NF-A12x25 | 20% | 25% | 60% | 100% |
| CHA_FAN1/WP (top left, by the I/O) | rear 120 mm NF-A12x25 exhaust | 20% | 25% | 50% | 80% |

Noctua PWM fans keep their minimum speed below 20% duty, so the low floors
cannot stall them. Idle with these curves: 350-560 rpm. The CHA_FAN headers
follow the motherboard sensor (SYSTIN), not the CPU, so the case fans stay
near their floor even under full load; the results below were measured
that way.

Intakes stay ahead of the exhaust (positive pressure, filtered). The BIOS
cannot see GPU temperature, hence the higher floor on the front lower fan.

CoolerControl (`programs.coolercontrol.enable` in hosts/deskmeat.nix) takes
CHA_FAN3 over from the BIOS while its service runs. Its curve lives in the app
(/etc/coolercontrol), so re-enter it after a reinstall:
profile "GPU intake", type Graph, source = higher of GPU junction and CPU Tctl
(a Mix profile with Max), applied to nct6798 fan1 (CHA_FAN3):

| Temperature | <=60 C | 70 C | 80 C | 90 C |
|---|---|---|---|---|
| CHA_FAN3 duty | 30% | 40% | 60% | 85% |

When the service is not running, the BIOS curve above applies again.

Linux reads the fans via `nct6775` (NCT6798D, in `boot.kernelModules`):
`sensors` or /sys/class/hwmon/*/name = nct6798. fan1 behaves like the bottom
Noctua (about 54% duty); fan2/fan3 follow the CPU; fan4/fan5 the board sensor.
This mapping is inferred from duty and temperature source, not tested by
stopping fans one by one.

## BIOS: PCIe and boot

| Setting | Value |
|---|---|
| CSM | Disabled |
| Above 4G Decoding | Enabled |
| Re-Size BAR Support | Enabled |
| PCIe slot speed | Auto (runs Gen4 x16, the X570 maximum) |
| Wake on LAN | PCIE Devices Power On / Deep Sleep disabled |
| ASPM | default (Linux sets `pcie_aspm=off`) |

Check from Linux: ReBAR is on when the GPU's BAR0 is the full VRAM (16 GB)
instead of 256 MB:
`awk '{printf "%.0f MB\n",(strtonum($2)-strtonum($1)+1)/1048576}' /sys/bus/pci/devices/0000:0c:00.0/resource | head -1`

## GPU: LACT

| Setting | Value |
|---|---|
| Power cap | 285 W (stock about 316 W; 280 W measured below) |
| Voltage offset | -50 mV (-100 crashed; -70 passed FurMark but was borderline) |
| Zero RPM | on |
| Fan control | stock (PMFW) |

These are declared in `services.lact.settings` in hosts/deskmeat.nix, so a
rebuild restores them. LACT keys settings by PCI address (here 0c:00.0); after
a board swap or slot move, update the key there (`lspci | grep VGA`).

## Monitor: AOC Q27G3XMN (SDR desktop)

From TFTCentral's review:
- Picture mode sRGB (clamped gamut, about dE 1.9 on retail firmware; gamma
  and colour temperature are locked in this mode).
- Brightness for about 120 cd/m2 in normal room light; the panel spans about
  81 to 657 cd/m2, so this is near the low end of the slider. Adjust by eye.
- Local dimming off for desktop work (affects accuracy); Strong is the best
  mode for films and games.
- Overdrive Medium, at 180 Hz and with VRR.
- HDR off for SDR desktop use.

## Results (10 min per phase, steady state = last minute)

| Run | CPU Tctl | GPU junction | GPU power | GPU fan |
|---|---|---|---|---|
| CPU stress, old (louder) fan defaults | 65 C | - | - | - |
| CPU stress, first BIOS curves | 71 C | - | - | - |
| FurMark, stock GPU | 58 C | 90 C | 316 W | 3063 rpm |
| CPU + FurMark, stock GPU | 79 C (peak 80) | 89 C (peak 91) | 298 W | 3148 rpm |
| FurMark, 280 W / -70 mV | 53 C | 86 C | 279 W | 2420 rpm |
| CPU stress, quiet curves (2026-12-05 evening) | 74 C | - | - | - |
| FurMark, 285 W / -50 mV, quiet curves | 60 C | 88 C | 285 W | 2686 rpm |
| CPU + FurMark, 285 W / -50 mV, quiet curves | 82 C | 88 C | 287 W | 2795 rpm |

CPU throttles at 90 C, the GPU junction around 110 C. The undervolt run had
no amdgpu errors or resets in the kernel log. FurMark segfaults on exit in
every run, stock settings included; that is a FurMark bug, not the GPU.

Rerun: `hosts/deskmeat-thermal-test.sh` from a terminal in the niri session
(about 40 min, FurMark takes the screen; needs nct6775 loaded). Log goes to
~/thermal-<date>.log.
