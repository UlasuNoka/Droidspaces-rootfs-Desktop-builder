#!/usr/bin/env bash
set -euo pipefail

source "${ROOTFS_DIR:-}/etc/os-release"

configure_environment() {
    local backend="${1:-}"
    local environment_file="${ROOTFS_DIR:-}/etc/environment"
    local assignment key
    # 只放 anland 这条链路真正读或发布的变量：ANLAND_RUNTIME_DIR 是宿主
    # runtime dir 的容器视角（droidspaces 绑定挂载到 /run/anland），三个 GPU
    # 变量是 kgsl/freedreno 路径，XDG_SESSION_TYPE 由会话转发给应用。
    # WAYLAND_DISPLAY 故意不写：会话会检查 $ANLAND_RUNTIME_DIR/$WAYLAND_DISPLAY
    # 处的宿主 socket，再把应用侧的 wayland-anland 链接发布出去，写死任一种
    # 都会把会话弄坏。
    local -a assignments=(
        XDG_SESSION_CLASS=user
        XDG_SESSION_TYPE=wayland
        ANLAND_RUNTIME_DIR=/run/anland
        DISPLAY=:0
        QT_QPA_PLATFORM=wayland
    )
    if [[ "${ENABLE_mesa_ARG:-false}" == true ]]; then
        assignments+=(
            MESA_LOADER_DRIVER_OVERRIDE=kgsl
            GALLIUM_DRIVER=kgsl
            FD_FORCE_KGSL=1
        )
    fi

    [[ "$backend" == anland-wayland ]] || {
        echo "Anland Next 显示后端无效：$backend" >&2
        return 1
    }

    touch "$environment_file"
    for assignment in "${assignments[@]}"; do
        key="${assignment%%=*}"
        if [[ "$key" == QT_QPA_PLATFORM ]] && grep -q "^${key}=" "$environment_file"; then
            sed -i "s|^${key}=.*|${assignment}|" "$environment_file"
        else
            grep -q "^${key}=" "$environment_file" || printf '%s\n' "$assignment" >> "$environment_file"
        fi
    done
}

need_zh_packs() {
    [[ "${ENABLE_zh_tz_ARG:-false}" == true || "${LOCALE_ARG:-}" == zh_* ]]
}

install_apt() {
    local -a packages=(
        dbus-x11 x11-xserver-utils fonts-noto-core fonts-noto-color-emoji qt6-wayland breeze-icon-theme wl-clipboard pipewire pipewire-alsa pipewire-pulse
        wireplumber ark upower konsole dolphin kate kinfocenter mesa-utils pulseaudio-utils vulkan-tools
        dbus-user-session clinfo dmidecode wayland-utils kfind filelight
        glmark2 vkmark kio-extras xdg-user-dirs dolphin-plugins ffmpegthumbs kdegraphics-thumbnailers
        kimageformat6-plugins libcanberra-pulse gstreamer1.0-plugins-base gstreamer1.0-plugins-good
        sound-theme-freedesktop
    )
    if need_zh_packs; then
        packages+=(fonts-noto-cjk)
    fi
    case "${ID:-}:${VERSION_ID:-}" in
        debian:13) ;;
        ubuntu:26.04)
            packages+=(libpam-systemd libpam-modules libpam-kwallet5 qt6-translations-l10n)
            if need_zh_packs; then
                packages+=(language-pack-kde-zh-hans language-pack-zh-hans)
            fi
            ;;
        *)
            echo "Anland Next 不支持当前系统：${ID:-unknown} ${VERSION_ID:-}" >&2
            return 1
            ;;
    esac
    apt-get install -y --no-install-recommends "${packages[@]}"
}

install_fedora() {
    case "${VERSION_ID:-}" in
        43|44|45) ;;
        *) echo "Anland Next 不支持 Fedora ${VERSION_ID:-}" >&2; return 1 ;;
    esac

    local -a packages=(
        dbus-x11 xrandr xset xrdb xhost google-noto-sans-fonts google-noto-emoji-color-fonts pipewire pipewire-alsa
        pipewire-pulseaudio wireplumber ark upower konsole dolphin kate kinfocenter qt6-qtwayland breeze-icon-theme wl-clipboard glx-utils pulseaudio-utils
        vulkan-tools clinfo dmidecode wayland-utils kfind
        filelight glmark2 vkmark kio-extras xdg-user-dirs dolphin-plugins ffmpegthumbs kdegraphics-thumbnailers
        kf6-kimageformats libcanberra-gtk3 gstreamer1-plugins-base gstreamer1-plugins-good sound-theme-freedesktop
    )
    if need_zh_packs; then
        packages+=(google-noto-cjk-fonts)
    fi
    dnf install -y --setopt=install_weak_deps=False "${packages[@]}"
}

install_arch() {
    local -a packages=(
        xorg-xrandr noto-fonts noto-fonts-emoji qt6-wayland breeze-icon-theme wl-clipboard pipewire pipewire-alsa pipewire-pulse wireplumber ark upower konsole
        dolphin kate kinfocenter mesa-utils libpulse vulkan-tools clinfo dmidecode wayland-utils kfind
        filelight glmark2 vkmark kio-extras xdg-user-dirs dolphin-plugins ffmpegthumbs kdegraphics-thumbnailers
        kimageformats libcanberra gstreamer gst-plugins-base gst-plugins-good sound-theme-freedesktop
    )
    if need_zh_packs; then
        packages+=(noto-fonts-cjk)
    fi
    pacman -S --noconfirm --needed "${packages[@]}"
}

install_profile() {
    case "$ID" in
        debian|ubuntu) install_apt ;;
        fedora) install_fedora ;;
        arch|archarm|archlinux) install_arch ;;
        *) echo "Anland Next 不支持当前发行版：$ID" >&2; return 1 ;;
    esac
}

case "${1:-install}" in
    install) install_profile ;;
    configure-environment) configure_environment "${2:-}" ;;
    *)
        echo "Anland Next profile 操作无效：$1" >&2
        exit 1
        ;;
esac
