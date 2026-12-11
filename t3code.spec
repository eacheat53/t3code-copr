%global debug_package %{nil}
%global _debugsource_packages 0
%global __strip /bin/true
%global __brp_check_rpaths %{nil}
%global _build_id_links none
%global __provides_exclude_from ^/opt/%{name}/.*$
%global __requires_exclude_from ^/opt/%{name}/.*$

%global upstream_tag v0.1.15
%global package_version 0.1.15
%global sha256_x86_64 ae074f49116a0312f14274bbed140e36e91fd1fb4d3ff68795970fe9c27333a9
%global sha256_aarch64 398d741f3c6aaa5b6eb3a09fcd5ef12a1fc0a29e0d7990c1a3d2f9f54e5c4fbf

Name:           t3code
Version:        %{package_version}
Release:        1%{?dist}
Summary:        Desktop control surface for local coding agents

License:        MIT
URL:            https://github.com/pingdotgg/t3code
Source0:        https://github.com/pingdotgg/t3code/releases/download/v0.1.15/T3-Code-x86_64.AppImage#/%{name}-%{version}-x86_64.AppImage
Source1:        https://github.com/pingdotgg/t3code/releases/download/v0.1.15/T3-Code-arm64.AppImage#/%{name}-%{version}-aarch64.AppImage
Source2:        https://raw.githubusercontent.com/pingdotgg/t3code/%{upstream_tag}/LICENSE#/%{name}-%{version}-LICENSE
Source3:        https://raw.githubusercontent.com/pingdotgg/t3code/%{upstream_tag}/apps/desktop/resources/linux/com.t3tools.t3code.metainfo.xml#/%{name}-%{version}-com.t3tools.t3code.metainfo.xml

ExclusiveArch:  x86_64 aarch64

BuildRequires:  desktop-file-utils
Requires:       alsa-lib
Requires:       at-spi2-core
Requires:       bash
Requires:       cairo
Requires:       cups-libs
Requires:       dbus-libs
Requires:       expat
Requires:       glib2
Requires:       gtk3
Requires:       hicolor-icon-theme
Requires:       libX11
Requires:       libXScrnSaver
Requires:       libXcomposite
Requires:       libXcursor
Requires:       libXdamage
Requires:       libXext
Requires:       libXfixes
Requires:       libXi
Requires:       libXrandr
Requires:       libXtst
Requires:       libdrm
Requires:       libnotify
Requires:       libsecret
Requires:       libxcb
Requires:       libxkbcommon
Requires:       mesa-libgbm
Requires:       nspr
Requires:       nss
Requires:       pango
Requires:       systemd-libs
Requires:       xdg-utils

%description
T3 Code is a minimal desktop GUI for local coding agents (Codex, Claude Code,
and more), repackaged into an RPM from the official Linux AppImage release.

%prep
rm -rf squashfs-root
%ifarch aarch64
appimage=%{SOURCE1}
checksum=%{sha256_aarch64}
%else
appimage=%{SOURCE0}
checksum=%{sha256_x86_64}
%endif
echo "$checksum  $appimage" | sha256sum -c -
cp -p "$appimage" ./t3code.AppImage
cp -p %{SOURCE2} ./LICENSE
chmod +x ./t3code.AppImage
./t3code.AppImage --appimage-extract >/dev/null
test -x squashfs-root/AppRun
test -f squashfs-root/chrome-sandbox

%build
# Upstream ships prebuilt Electron/Node/Rust binaries inside the AppImage.

%install
install -dm0755 %{buildroot}/opt/%{name}
cp -a squashfs-root/. %{buildroot}/opt/%{name}/
chmod -R u=rwX,go=rX %{buildroot}/opt/%{name}
# Tell T3 Code's updater that the system package manager owns updates for this install.
echo rpm > %{buildroot}/opt/%{name}/resources/package-type

install -dm0755 %{buildroot}%{_bindir}
cat <<'LAUNCHER' > %{buildroot}%{_bindir}/t3code
#!/bin/sh
# AppRun computes APPDIR but doesn't export it; T3 Code server needs APPDIR to scrub AppImage libs from agent shells.
exec env APPDIR=/opt/%{name} /opt/%{name}/AppRun "$@"
LAUNCHER
chmod 0755 %{buildroot}%{_bindir}/t3code
ln -s t3code %{buildroot}%{_bindir}/t3-code-desktop

for icon in squashfs-root/usr/share/icons/hicolor/*/apps/t3code.png; do
  size_dir="${icon%/apps/t3code.png}"
  size="${size_dir##*/}"
  install -Dpm0644 "$icon"     %{buildroot}%{_datadir}/icons/hicolor/${size}/apps/t3code.png
done

install -dm0755 %{buildroot}%{_datadir}/applications
cat <<'DESKTOP' > %{buildroot}%{_datadir}/applications/t3code.desktop
[Desktop Entry]
Name=T3 Code
Comment=Desktop control surface for local coding agents
Exec=t3code %U
TryExec=t3code
Terminal=false
Type=Application
Icon=t3code
StartupWMClass=com.t3tools.T3Code
Categories=Development;
MimeType=x-scheme-handler/t3code;
DESKTOP
install -Dpm0644 %{SOURCE3} %{buildroot}%{_metainfodir}/com.t3tools.t3code.metainfo.xml

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/t3code.desktop

%files
%license LICENSE
/opt/%{name}
%attr(4755,root,root) /opt/%{name}/chrome-sandbox
%{_bindir}/t3code
%{_bindir}/t3-code-desktop
%{_datadir}/applications/t3code.desktop
%{_datadir}/icons/hicolor/*/apps/t3code.png
%{_metainfodir}/com.t3tools.t3code.metainfo.xml

%changelog
* Fri Dec 11 2026 Automation <actions@github.com> - 0.1.15-1
- Repackage upstream v0.1.15
