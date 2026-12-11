# overlays/default.nix

{ inputs ? { } }: final: prev:

{
  # Chicago95's index.theme has no Inherits= line, so every icon name it lacks
  # (VS Code and most third-party apps) renders blank instead of falling back.
  # Append a fallback chain; papirus-icon-theme is installed alongside it.
  chicago95 = prev.chicago95.overrideAttrs (old: {
    postInstall = (old.postInstall or "") + ''
      sed -i '/^Name=Chicago95$/a Inherits=Papirus-Light,Papirus,hicolor' \
        $out/share/icons/Chicago95/index.theme
    '';
  });

  # nixpkgs trails antigravity-cli releases and packages the dynamically linked
  # glibc build patched with autoPatchelfHook. Its /nix/store PT_INTERP breaks
  # agy's internal sbox (`sbox: exec /proc/self/exe: no such file or directory`).
  # Use Google's static musl build from the official manifest instead. Update:
  #   curl -fsSL "https://storage.googleapis.com/antigravity-public/antigravity-cli/$(curl -fsSL https://storage.googleapis.com/antigravity-public/antigravity-cli/latest)/manifest.json" -o overlays/antigravity-cli-manifest.json
  antigravity-cli =
    let
      manifest = final.lib.importJSON ./antigravity-cli-manifest.json;
      platformKey = {
        x86_64-linux = "linux-x64-musl";
        aarch64-linux = "linux-arm-musl";
        aarch64-darwin = "darwin-arm";
      }.${prev.stdenv.hostPlatform.system};
      entry = manifest.platforms.${platformKey};
    in
    prev.antigravity-cli.overrideAttrs (old: {
      version = manifest.version;
      src = final.fetchurl {
        inherit (entry) url sha512;
      };
      # Static musl binary needs no autoPatchelfHook; patching would re-break sbox.
      nativeBuildInputs = final.lib.optionals (!prev.stdenv.hostPlatform.isLinux) (old.nativeBuildInputs or [ ]);
    });

  # https://github.com/NixOS/nixpkgs/issues/513245
  openldap = prev.openldap.overrideAttrs {
    doCheck = !prev.stdenv.hostPlatform.isi686;
  };

  # transmission 4.1.4 relied on Qt pulling in <QFile> transitively; newer Qt
  # in nixos-26.11 (2026-12-08) does not, so DetailsDialog.cc fails to compile.
  transmission_4-qt = prev.transmission_4-qt.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      sed -i '1i #include <QFile>' qt/DetailsDialog.cc
    '';
  });

  # nixpkgs' python-unrar has pname "python-unrar" but ships a PyPI dist
  # named "unrar" - pythonMetadataCheckPhase can't find "python-unrar" and
  # fails. Pulled in transitively by gamma-launcher. That check is gated by
  # dontCheckPythonMetadata, not doCheck (which only guards the pytest phase).
  pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
    (pySelf: pySuper: {
      python-unrar = pySuper.python-unrar.overrideAttrs { dontCheckPythonMetadata = true; };
    })
  ];
}
