#!/usr/bin/env bash
set -euo pipefail

UPSTREAM_REPO="pingdotgg/t3code"
GITHUB_API_HEADERS=(-H "Accept: application/vnd.github+json")
if [[ -n "${GITHUB_TOKEN:-}" ]]; then
  GITHUB_API_HEADERS+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
fi

# Matches a non-draft release that already has both x86_64 and arm64 AppImages with SHA-256 digests.
JQ_HAS_COMPLETE_APPIMAGES='
  .draft == false
  and ([.assets[] | select((.name | test("^T3-Code(-Nightly|-[0-9].*)?-x86_64\\.AppImage$")) and ((.digest // "") | test("^sha256:[0-9a-f]{64}$")))] | length) >= 1
  and ([.assets[] | select((.name | test("^T3-Code(-Nightly|-[0-9].*)?-arm64\\.AppImage$")) and ((.digest // "") | test("^sha256:[0-9a-f]{64}$")))] | length) >= 1
'

fetch_release_json() {
  local channel="$1"
  if [[ "$channel" == "stable" ]]; then
    local latest_json
    latest_json="$(curl -fsSL "${GITHUB_API_HEADERS[@]}" \
      "https://api.github.com/repos/${UPSTREAM_REPO}/releases/latest")"
    if jq -e ".prerelease == false and (.tag_name | test(\"^v[0-9]+\\\\.[0-9]+\\\\.[0-9]+$\")) and (${JQ_HAS_COMPLETE_APPIMAGES})" <<<"$latest_json" >/dev/null; then
      printf '%s\n' "$latest_json"
      return 0
    fi
    curl -fsSL "${GITHUB_API_HEADERS[@]}" \
      "https://api.github.com/repos/${UPSTREAM_REPO}/releases?per_page=30" | jq -e "
      [.[] | select(.prerelease == false and (.tag_name | test(\"^v[0-9]+\\\\.[0-9]+\\\\.[0-9]+$\")) and (${JQ_HAS_COMPLETE_APPIMAGES}))] | .[0]
    "
  else
    curl -fsSL "${GITHUB_API_HEADERS[@]}" \
      "https://api.github.com/repos/${UPSTREAM_REPO}/releases?per_page=30" | jq -e "
      [.[] | select((.tag_name | test(\"^v[0-9]+\\\\.[0-9]+\\\\.[0-9]+-nightly\\\\.\")) and (${JQ_HAS_COMPLETE_APPIMAGES}))] | .[0]
    "
  fi
}

extract_asset() {
  local rel_json="$1"
  local upstream_arch="$2"
  jq -er --arg arch "$upstream_arch" '
    [
      .assets[]
      | select((.name | test("^T3-Code(-Nightly|-[0-9].*)?-" + $arch + "\\.AppImage$")) and ((.digest // "") | test("^sha256:[0-9a-f]{64}$")))
    ]
    | .[0]
    | [.browser_download_url, (.digest | sub("^sha256:"; ""))]
    | @tsv
  ' <<<"$rel_json"
}

generate_one_spec() {
  local channel="$1"
  local pkgname desktop_name comment_text desktop_file icon_name bin_name alt_bin_name

  if [[ "$channel" == "stable" ]]; then
    pkgname="t3code"
    desktop_name="T3 Code"
    comment_text="Desktop control surface for local coding agents"
    desktop_file="t3code.desktop"
    icon_name="t3code"
    bin_name="t3code"
    alt_bin_name="t3-code-desktop"
  else
    pkgname="t3code-nightly"
    desktop_name="T3 Code Nightly"
    comment_text="Nightly desktop control surface for local coding agents"
    desktop_file="t3code-nightly.desktop"
    icon_name="t3code-nightly"
    bin_name="t3code-nightly"
    alt_bin_name="t3-code-nightly-desktop"
  fi

  local rel_json tag raw_ver rpm_ver spec_file tmp_spec
  local asset_x86_64_url sha256_x86_64 asset_aarch64_url sha256_aarch64
  rel_json="$(fetch_release_json "$channel")"
  tag="$(jq -r '.tag_name' <<<"$rel_json")"
  if [[ -z "$tag" || "$tag" == "null" ]]; then
    echo "Failed to resolve latest ${channel} tag from ${UPSTREAM_REPO}" >&2
    return 1
  fi

  IFS=$'\t' read -r asset_x86_64_url sha256_x86_64 <<<"$(extract_asset "$rel_json" "x86_64")"
  IFS=$'\t' read -r asset_aarch64_url sha256_aarch64 <<<"$(extract_asset "$rel_json" "arm64")"

  raw_ver="${tag#v}"
  # RPM treats '~' as pre-release (lower than final release), so 0.1.12~nightly.* < 0.1.12
  rpm_ver="${raw_ver//-nightly./~nightly.}"
  spec_file="${pkgname}.spec"
  tmp_spec="$(mktemp "${spec_file}.XXXXXX")"

  local metainfo_source="" metainfo_install="" metainfo_file=""
  if [[ "$channel" == "stable" ]]; then
    metainfo_source="Source3:        https://raw.githubusercontent.com/${UPSTREAM_REPO}/%{upstream_tag}/apps/desktop/resources/linux/com.t3tools.t3code.metainfo.xml#/%{name}-%{version}-com.t3tools.t3code.metainfo.xml"
    metainfo_install=$'\ninstall -Dpm0644 %{SOURCE3} %{buildroot}%{_metainfodir}/com.t3tools.t3code.metainfo.xml'
    metainfo_file=$'\n%{_metainfodir}/com.t3tools.t3code.metainfo.xml'
  fi

  cat <<EOF > "$tmp_spec"
%global debug_package %{nil}
%global _debugsource_packages 0
%global __strip /bin/true
%global __brp_check_rpaths %{nil}
%global _build_id_links none
%global __provides_exclude_from ^/opt/%{name}/.*$
%global __requires_exclude_from ^/opt/%{name}/.*$

%global upstream_tag ${tag}
%global package_version ${rpm_ver}
%global sha256_x86_64 ${sha256_x86_64}
%global sha256_aarch64 ${sha256_aarch64}

Name:           ${pkgname}
Version:        %{package_version}
Release:        1%{?dist}
Summary:        ${comment_text}

License:        MIT
URL:            https://github.com/${UPSTREAM_REPO}
Source0:        ${asset_x86_64_url}#/%{name}-%{version}-x86_64.AppImage
Source1:        ${asset_aarch64_url}#/%{name}-%{version}-aarch64.AppImage
Source2:        https://raw.githubusercontent.com/${UPSTREAM_REPO}/%{upstream_tag}/LICENSE#/%{name}-%{version}-LICENSE
${metainfo_source:+${metainfo_source}
}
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
echo "\$checksum  \$appimage" | sha256sum -c -
cp -p "\$appimage" ./t3code.AppImage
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
cat <<'LAUNCHER' > %{buildroot}%{_bindir}/${bin_name}
#!/bin/sh
# AppRun computes APPDIR but doesn't export it; T3 Code server needs APPDIR to scrub AppImage libs from agent shells.
exec env APPDIR=/opt/%{name} /opt/%{name}/AppRun "\$@"
LAUNCHER
chmod 0755 %{buildroot}%{_bindir}/${bin_name}
ln -s ${bin_name} %{buildroot}%{_bindir}/${alt_bin_name}

for icon in squashfs-root/usr/share/icons/hicolor/*/apps/t3code.png; do
  size_dir="\${icon%/apps/t3code.png}"
  size="\${size_dir##*/}"
  install -Dpm0644 "\$icon" \
    %{buildroot}%{_datadir}/icons/hicolor/\${size}/apps/${icon_name}.png
done

install -dm0755 %{buildroot}%{_datadir}/applications
cat <<'DESKTOP' > %{buildroot}%{_datadir}/applications/${desktop_file}
[Desktop Entry]
Name=${desktop_name}
Comment=${comment_text}
Exec=${bin_name} %U
TryExec=${bin_name}
Terminal=false
Type=Application
Icon=${icon_name}
StartupWMClass=com.t3tools.T3Code
Categories=Development;
MimeType=x-scheme-handler/t3code;
DESKTOP${metainfo_install}

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/${desktop_file}

%files
%license LICENSE
/opt/%{name}
%attr(4755,root,root) /opt/%{name}/chrome-sandbox
%{_bindir}/${bin_name}
%{_bindir}/${alt_bin_name}
%{_datadir}/applications/${desktop_file}
%{_datadir}/icons/hicolor/*/apps/${icon_name}.png${metainfo_file}

%changelog
* $(LC_ALL=C date "+%a %b %d %Y") Automation <actions@github.com> - ${rpm_ver}-1
- Repackage upstream ${tag}
EOF

  mv "$tmp_spec" "$spec_file"
  echo "Generated ${spec_file} for upstream ${tag} (RPM version: ${rpm_ver})"
}

generate_one_spec "stable"
generate_one_spec "nightly"
