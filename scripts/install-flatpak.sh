#!/usr/bin/env bash
# Install Flatpak, register Flathub, and add GUI store integration for full desktops.
set -euo pipefail

desktop="${1:-none}"
[[ "$desktop" != none ]] || exit 0

rootfs="${ROOTFS_DIR:-}"
# shellcheck disable=SC1091
source "${rootfs}/etc/os-release"

install_apt() {
    local -a packages=(flatpak)
    case "$desktop" in
        gnome|phosh)
            packages+=(gnome-software gnome-software-plugin-flatpak)
            ;;
        kde|kde-mobile)
            packages+=(plasma-discover plasma-discover-backend-flatpak)
            ;;
    esac
    apt-get install -y --no-install-recommends "${packages[@]}"
}

install_fedora() {
    local -a packages=(flatpak)
    case "$desktop" in
        gnome|phosh)
            packages+=(gnome-software)
            ;;
        kde|kde-mobile)
            packages+=(plasma-discover plasma-discover-flatpak)
            ;;
    esac
    dnf install -y --setopt=install_weak_deps=False "${packages[@]}"
}

install_arch() {
    local -a packages=(flatpak)
    case "$desktop" in
        gnome)
            packages+=(gnome-software)
            ;;
        kde|kde-mobile)
            packages+=(discover)
            ;;
    esac
    pacman -S --noconfirm --needed "${packages[@]}"
}

case "${ID:-}" in
    debian|ubuntu) install_apt ;;
    fedora) install_fedora ;;
    arch|archarm|archlinux) install_arch ;;
    *)
        echo "install-flatpak: unsupported distribution: ${ID:-unknown}" >&2
        exit 1
        ;;
esac

if [[ -z "$rootfs" ]] && command -v flatpak >/dev/null 2>&1; then
    flatpak remote-add --if-not-exists --system flathub https://dl.flathub.org/repo/flathub.flatpakrepo || \
        echo "install-flatpak: warning: failed to register Flathub remote" >&2
fi
