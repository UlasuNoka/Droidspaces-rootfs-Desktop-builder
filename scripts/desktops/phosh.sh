#!/usr/bin/env bash
set -euo pipefail

source "${ROOTFS_DIR:-}/etc/os-release"

configure_zygone_runtime() {
    local root="${ROOTFS_DIR:-}"
    local phoc_dir="${root}/etc/phosh"
    local phoc_ini="${phoc_dir}/phoc.ini"
    local schemas_dir="${root}/usr/share/glib-2.0/schemas"
    local override_file="${schemas_dir}/90-droidspaces-phosh.gschema.override"

    install -d -m 0755 "$phoc_dir"
    cat > "$phoc_ini" <<'EOF'
# Droidspaces Zygone Wayland configuration for Phosh (phoc)
# Avoids upstream /usr/share/phosh/phoc.ini forcing 360x720 on WL-1.
# Adjust scale (e.g. 2, 2.5, 3) here or live-test via: wlr-randr --output WL-1 --scale 2
[core]
xwayland=true

[output:WL-1]
scale = 2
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

install_apt() {
    if [[ "${DISPLAY_BACKEND:-}" != zygone-wayland ]]; then
        echo "Phosh 在 $ID ${VERSION_ID:-} 上仅支持 zygone-wayland 显示后端。" >&2
        return 1
    fi

    local -a packages=(
        dbus-x11 dbus-user-session
        fonts-noto-core fonts-noto-cjk fonts-noto-color-emoji
        phosh phoc phosh-mobile-tweaks phosh-plugins
        gnome-session-bin gnome-session-common gnome-settings-daemon gnome-control-center
        feedbackd slurp wlr-randr
        gnome-console nautilus gnome-text-editor eog evince file-roller gnome-calculator
        gnome-keyring libpam-gnome-keyring polkitd upower
        pipewire pipewire-alsa pipewire-pulse wireplumber pulseaudio-utils
        mesa-utils vulkan-tools aha clinfo dmidecode glmark2 vkmark
        wayland-utils xwayland xdg-user-dirs
        xdg-desktop-portal xdg-desktop-portal-phosh xdg-desktop-portal-gtk
        gstreamer1.0-plugins-base gstreamer1.0-plugins-good
        libcanberra-pulse sound-theme-freedesktop gnome-backgrounds
    )

    case "$ID:$VERSION_ID" in
        debian:13)
            packages+=(
                squeekboard
                phosh-mobile-settings
                adwaita-icon-theme
            )
            ;;
        ubuntu:26.04)
            packages+=(
                phosh-osk-stevia
                ubuntu-settings ubuntu-wallpapers
                yaru-theme-gtk yaru-theme-icon yaru-theme-sound
                language-pack-gnome-zh-hans language-pack-zh-hans
            )
            if apt-cache show phosh-mobile-settings >/dev/null 2>&1; then
                packages+=(phosh-mobile-settings)
            fi
            ;;
        *)
            echo "Phosh 不支持当前系统：$ID $VERSION_ID" >&2
            return 1
            ;;
    esac

    apt-get install -y --no-install-recommends "${packages[@]}"

    if [[ -e /lib/systemd/system/phosh.service || -e /usr/lib/systemd/system/phosh.service ]]; then
        systemctl --root=/ disable phosh.service >/dev/null 2>&1 || true
        systemctl --root=/ mask phosh.service >/dev/null 2>&1 || true
    fi
}

install_profile() {
    case "$ID" in
        debian|ubuntu) install_apt ;;
        *) echo "Phosh 不支持当前发行版：$ID" >&2; return 1 ;;
    esac
}

case "${1:-install}" in
    install) install_profile ;;
    configure-environment) configure_environment "${2:-}" ;;
    *)
        echo "Phosh profile 操作无效：$1" >&2
        exit 1
        ;;
esac
