#!/usr/bin/env bash
set -euo pipefail

source "${ROOTFS_DIR:-}/etc/os-release"

configure_zygone_runtime() {
    local root="${ROOTFS_DIR:-}"
    local phoc_dir="${root}/etc/phosh"
    local phoc_ini="${phoc_dir}/phoc.ini"
    local schemas_dir="${root}/usr/share/glib-2.0/schemas"
    local override_file="${schemas_dir}/90-droidspaces-phosh.gschema.override"
    local scale="${PHOC_SCALE_ARG:-${PHOC_SCALE:-2.5}}"

    install -d -m 0755 "$phoc_dir"
    cat > "$phoc_ini" <<EOF
# Droidspaces Zygone Wayland configuration for Phosh (phoc)
# Avoids upstream /usr/share/phosh/phoc.ini forcing 360x720 on WL-1.
# Adjust scale (e.g. 2, 2.5, 3) here or live-test via: wlr-randr --output WL-1 --scale ${scale}
[core]
xwayland=true

[output:WL-1]
scale = ${scale}
EOF
    chmod 0644 "$phoc_ini"

    install -d -m 0755 "$schemas_dir"
    cat > "$override_file" <<'EOF'
[org.gnome.desktop.session:Phosh]
idle-delay=0

[org.gnome.desktop.screensaver:Phosh]
lock-enabled=false
EOF
    chmod 0644 "$override_file"

    if command -v glib-compile-schemas >/dev/null 2>&1 && compgen -G "$schemas_dir/*.gschema.xml" >/dev/null; then
        glib-compile-schemas "$schemas_dir"
    fi
}

configure_environment() {
    local backend="${1:-}"
    local environment_file="${ROOTFS_DIR:-}/etc/environment"
    local assignment key
    local -a assignments=(
        XDG_SESSION_CLASS=user
        XCURSOR_SIZE=48
        XDG_SESSION_TYPE=wayland
        XDG_CURRENT_DESKTOP=Phosh:GNOME
        XDG_SESSION_DESKTOP=phosh
        GDMSESSION=phosh
        'QT_QPA_PLATFORM="wayland;xcb"'
    )

    if [[ "$backend" != zygone-wayland ]]; then
        echo "Phosh 显示后端无效：$backend" >&2
        return 1
    fi

    touch "$environment_file"
    for assignment in "${assignments[@]}"; do
        key="${assignment%%=*}"
        grep -q "^${key}=" "$environment_file" || printf '%s\n' "$assignment" >> "$environment_file"
    done

    configure_zygone_runtime
}

mask_systemd_units() {
    local unit
    for unit in phosh.service ModemManager.service; do
        if [[ -e "/lib/systemd/system/${unit}" || -e "/usr/lib/systemd/system/${unit}" ]]; then
            systemctl --root=/ disable "$unit" >/dev/null 2>&1 || true
            systemctl --root=/ mask "$unit" >/dev/null 2>&1 || true
        fi
    done
}

need_zh_packs() {
    [[ "${ENABLE_zh_tz_ARG:-false}" == true || "${LOCALE_ARG:-}" == zh_* ]]
}

install_apt() {
    local -a packages=(
        dbus-x11 dbus-user-session
        fonts-noto-core fonts-noto-color-emoji
        phosh phoc phosh-mobile-tweaks phosh-plugins
        gnome-session-bin gnome-session-common gnome-settings-daemon gnome-control-center
        feedbackd grim slurp wlr-randr wl-clipboard
        gnome-console nautilus gnome-text-editor eog file-roller gnome-calculator
        gnome-keyring libpam-gnome-keyring polkitd pkexec upower
        pipewire pipewire-alsa pipewire-pulse wireplumber pulseaudio-utils
        mesa-utils vulkan-tools aha clinfo dmidecode glmark2
        wayland-utils xwayland xdg-user-dirs xdg-user-dirs-gtk
        xdg-desktop-portal xdg-desktop-portal-phosh xdg-desktop-portal-gtk
        gstreamer1.0-plugins-base gstreamer1.0-plugins-good
        libcanberra-pulse sound-theme-freedesktop gnome-backgrounds
    )
    if need_zh_packs; then
        packages+=(fonts-noto-cjk)
    fi

    local version_codename="${VERSION_CODENAME:-}"
    version_codename="${version_codename,,}"
    case "${ID:-}:${VERSION_ID:-${version_codename}}" in
        debian:13)
            packages+=(
                evince vkmark
                squeekboard
                phosh-mobile-settings
                adwaita-icon-theme
            )
            if [[ "${ENABLE_chrome_ARG:-true}" != true ]]; then
                packages+=(firefox-esr)
            fi
            ;;
        debian:14*|debian:forky|debian:testing)
            packages+=(
                papers
                phosh-osk-stevia
                phosh-mobile-settings
                adwaita-icon-theme
            )
            if [[ "${ENABLE_chrome_ARG:-true}" != true ]]; then
                packages+=(firefox-esr)
            fi
            ;;
        ubuntu:26.04)
            packages+=(
                evince vkmark
                phosh-osk-stevia
                adwaita-icon-theme
                ubuntu-settings ubuntu-wallpapers
                yaru-theme-gtk yaru-theme-icon yaru-theme-sound
            )
            if need_zh_packs; then
                packages+=(language-pack-gnome-zh-hans language-pack-zh-hans)
            fi
            if apt-cache show phosh-mobile-settings >/dev/null 2>&1; then
                packages+=(phosh-mobile-settings)
            fi
            if [[ "${ENABLE_chrome_ARG:-true}" != true ]] && apt-cache show epiphany-browser >/dev/null 2>&1; then
                packages+=(epiphany-browser)
            fi
            ;;
        *)
            echo "Phosh 不支持当前系统：${ID:-unknown} ${VERSION_ID:-}" >&2
            return 1
            ;;
    esac

    apt-get install -y --no-install-recommends "${packages[@]}"
}

install_fedora() {
    case "${VERSION_ID:-}" in
        43|44|45) ;;
        *)
            echo "Phosh 不支持 Fedora ${VERSION_ID:-unknown}" >&2
            return 1
            ;;
    esac

    local -a packages=(
        dbus-x11 libdisplay-info
        google-noto-sans-fonts google-noto-color-emoji-fonts
        phosh phoc phosh-mobile-settings stevia stevia-phosh-osk-provider
        gnome-session gnome-settings-daemon gnome-control-center
        feedbackd grim slurp wlr-randr wl-clipboard
        gnome-console nautilus gnome-text-editor loupe papers file-roller gnome-calculator
        gnome-keyring gnome-keyring-pam polkit upower
        pipewire pipewire-alsa pipewire-pulseaudio wireplumber pulseaudio-utils
        glx-utils vulkan-tools aha clinfo dmidecode glmark2 vkmark
        wayland-utils xorg-x11-server-Xwayland xdg-user-dirs xdg-user-dirs-gtk
        xdg-desktop-portal xdg-desktop-portal-gtk
        gstreamer1-plugins-base gstreamer1-plugins-good
        libcanberra sound-theme-freedesktop gnome-backgrounds
        adwaita-icon-theme adwaita-cursor-theme
    )
    if need_zh_packs; then
        packages+=(google-noto-sans-cjk-fonts)
    fi
    if [[ "${ENABLE_chrome_ARG:-true}" != true ]]; then
        packages+=(firefox)
    fi
    if dnf -q list --available xdg-desktop-portal-phosh >/dev/null 2>&1; then
        packages+=(xdg-desktop-portal-phosh)
    fi

    dnf install -y --setopt=install_weak_deps=False "${packages[@]}"
}

install_profile() {
    if [[ "${DISPLAY_BACKEND:-}" != zygone-wayland ]]; then
        echo "Phosh 在 ${ID:-unknown} ${VERSION_ID:-} 上仅支持 zygone-wayland 显示后端。" >&2
        return 1
    fi

    case "${ID:-}" in
        debian|ubuntu) install_apt ;;
        fedora) install_fedora ;;
        *) echo "Phosh 不支持当前发行版：${ID:-unknown}" >&2; return 1 ;;
    esac
    mask_systemd_units
}

case "${1:-install}" in
    install) install_profile ;;
    configure-environment) configure_environment "${2:-}" ;;
    *)
        echo "Phosh profile 操作无效：$1" >&2
        exit 1
        ;;
esac
