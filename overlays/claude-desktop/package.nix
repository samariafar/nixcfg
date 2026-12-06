# Official Claude Desktop Linux beta, repackaged from Anthropic's own apt
# repository (downloads.claude.ai). Not in nixpkgs yet.
#
# Adapted from github:poeck/claude-desktop-nix-flake (MIT, © 2026 Paul Koeck).
# Vendored rather than used as a flake input because upstream stopped tracking
# new releases (stuck at 2.9939.4) and lacks libpipewire, which the 18.x
# native binding links against. Bump with `make claude-desktop-update`.
#
# The installPhase patches Cowork's VM code to find OVMF firmware and
# virtiofsd in the Nix store instead of /usr/share and /usr/libexec. Those
# perl substitutions match minified JS and `die` loudly if a release renames
# things — check them first when an update fails to build.
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  asar,
  autoPatchelfHook,
  makeWrapper,
  wrapGAppsHook3,
  alsa-lib,
  at-spi2-core,
  cairo,
  cups,
  dbus,
  expat,
  fontconfig,
  freetype,
  gdk-pixbuf,
  glib,
  gtk3,
  libayatana-appindicator,
  libcap_ng,
  libdrm,
  libgbm,
  libGL,
  libnotify,
  libpulseaudio,
  libsecret,
  libseccomp,
  libuuid,
  libva,
  libxkbcommon,
  libx11,
  libxscrnsaver,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxi,
  libxrandr,
  libxrender,
  libxtst,
  libxcb,
  mesa,
  nspr,
  nss,
  OVMF,
  pango,
  perl,
  pipewire,
  qemu,
  systemd,
  trash-cli,
  vulkan-loader,
  wayland,
  xdg-utils,
}:

let
  runtimeLibs = [
    alsa-lib
    at-spi2-core
    cairo
    cups
    dbus
    expat
    fontconfig
    freetype
    gdk-pixbuf
    glib
    gtk3
    libayatana-appindicator
    libcap_ng
    libdrm
    libgbm
    libGL
    libnotify
    libpulseaudio
    libsecret
    libseccomp
    libuuid
    libva
    libxkbcommon
    mesa
    nspr
    nss
    pango
    pipewire
    stdenv.cc.cc.lib
    systemd
    vulkan-loader
    wayland
    libx11
    libxscrnsaver
    libxcomposite
    libxcursor
    libxdamage
    libxext
    libxfixes
    libxi
    libxrandr
    libxrender
    libxtst
    libxcb
  ];

  runtimeBins = [
    glib
    qemu
    trash-cli
    xdg-utils
  ];
in
stdenv.mkDerivation (finalAttrs: {
  pname = "claude-desktop";
  version = "18.35363.2";

  src = fetchurl {
    url = "https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/claude-desktop_${finalAttrs.version}_amd64.deb";
    hash = "sha256-Uk8SNfPVtJvNc1FWne91xXRBVdgdtPHC0FxC6U9A6kA=";
  };

  nativeBuildInputs = [
    dpkg
    asar
    autoPatchelfHook
    makeWrapper
    perl
    wrapGAppsHook3
  ];

  buildInputs = runtimeLibs;

  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  dontWrapGApps = true;

  unpackPhase = ''
    runHook preUnpack
    dpkg-deb --fsys-tarfile "$src" | tar --extract --file - --no-same-permissions
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib" "$out/share"
    cp -a usr/lib/claude-desktop "$out/lib/"
    cp -a usr/share/applications usr/share/icons usr/share/doc "$out/share/"

    for desktopFile in "$out/share/applications/"*.desktop; do
      substituteInPlace "$desktopFile" \
        --replace-fail "Exec=claude-desktop" "Exec=$out/bin/claude-desktop"
    done

    asarRoot="$(mktemp -d)"
    asar extract "$out/lib/claude-desktop/resources/app.asar" "$asarRoot"
    vmChunk="$(grep -l -F '/usr/share/OVMF/OVMF_CODE_4M.fd' "$asarRoot"/.vite/build/*.js || true)"
    if [[ ! -f "$vmChunk" ]]; then
      echo "Could not identify Claude Desktop VM code chunk" >&2
      exit 1
    fi

    FIRMWARE_CODE_PATH="${OVMF.fd}/FV/OVMF_CODE.fd" \
    VIRTIOFSD_PATH="$out/lib/claude-desktop/resources/virtiofsd" \
    perl -0pi -e '
      s{([A-Za-z0-9_\$]+)=process\.arch==="arm64"\?\["/usr/share/AAVMF/AAVMF_CODE\.fd"\]:\["/usr/share/OVMF/OVMF_CODE_4M\.fd","/usr/share/OVMF/OVMF_CODE\.fd"\]}{$1=["$ENV{FIRMWARE_CODE_PATH}"]} or die "failed to patch firmware path\n";
      s{([A-Za-z0-9_\$]+)=\["/usr/libexec/virtiofsd","/usr/bin/virtiofsd"\]}{$1=["$ENV{VIRTIOFSD_PATH}"]} or die "failed to patch virtiofsd path\n";
    ' "$vmChunk"

    rm "$out/lib/claude-desktop/resources/app.asar"
    asar pack --unpack "*.node" "$asarRoot" "$out/lib/claude-desktop/resources/app.asar"

    runHook postInstall
  '';

  preFixup = ''
    gappsWrapperArgs+=(
      --prefix PATH : ${lib.makeBinPath runtimeBins}
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibs}
      --set-default ELECTRON_OZONE_PLATFORM_HINT auto
    )
  '';

  postFixup = ''
    makeWrapper "$out/lib/claude-desktop/claude-desktop" "$out/bin/claude-desktop" \
      "''${gappsWrapperArgs[@]}"
  '';

  meta = {
    description = "Official Claude Desktop Linux beta";
    homepage = "https://claude.ai";
    changelog = "https://code.claude.com/docs/en/desktop-linux";
    license = lib.licenses.unfree;
    mainProgram = "claude-desktop";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
