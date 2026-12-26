#!/usr/bin/env bash
set -euo pipefail

source "${ROOTFS_DIR:-}/etc/os-release"

need_zh_packs() {
    [[ "${ENABLE_zh_tz_ARG:-false}" == true || "${LOCALE_ARG:-}" == zh_* ]]
}

configure_environment() {
    local backend="${1:-}"
    local root="${ROOTFS_DIR:-}"
    local environment_file="${root}/etc/environment"
    local assignment key
    local -a assignments=(
        XDG_SESSION_CLASS=user
        XCURSOR_SIZE=48
        KWIN_IM_SHOW_ALWAYS=1
    )

    case "$backend" in
        anland-wayland)
            assignments+=(
                WAYLAND_DISPLAY=wayland-0
                QT_QPA_PLATFORM=wayland
                ANLAND=1
                ANLAND_SOCKET=/run/display.sock
                ANLAND_DRM_DEVICE=/dev/dri/renderD128
                ANLAND_SKIP_IMPLICIT_SYNC_WAIT=1
            )
            case "$ID" in
                arch|archarm|archlinux)
                    assignments+=(XWAYLAND_GBM_DEVICE=/dev/dri/renderD128)
                    ;;
            esac
            ;;
        zygone-wayland)
            assignments+=(
                'QT_QPA_PLATFORM="wayland;xcb"'
            )
            ;;
        *)
            echo "KDE mobile 显示后端无效：$backend" >&2
            return 1
            ;;
    esac

    touch "$environment_file"
    for assignment in "${assignments[@]}"; do
        key="${assignment%%=*}"
        grep -q "^${key}=" "$environment_file" || printf '%s\n' "$assignment" >> "$environment_file"
    done

    if [[ "${ENABLE_srf_ARG:-false}" != true ]]; then
        local im_desktop=""
        if [[ -f "${root}/usr/share/applications/org.kde.plasma.keyboard.desktop" ]]; then
            im_desktop=/usr/share/applications/org.kde.plasma.keyboard.desktop
        elif [[ -f "${root}/usr/share/applications/com.github.maliit.keyboard.desktop" ]]; then
            im_desktop=/usr/share/applications/com.github.maliit.keyboard.desktop
        fi
        if [[ -n "$im_desktop" ]]; then
            install -d -m 0755 "${root}/etc/xdg"
            cat > "${root}/etc/xdg/kwinrc" <<EOF
[Wayland]
VirtualKeyboardEnabled=true
InputMethod=${im_desktop}
EOF
            chmod 0644 "${root}/etc/xdg/kwinrc"
        fi
    fi
}

install_apt() {
    local -a packages=(
        dbus-x11 x11-xserver-utils fonts-noto-core fonts-noto-color-emoji wayland-utils xwayland xserver-xorg dbus-user-session
        plasma-nano plasma-mobile plasma-mobile-phone
        kwin-wayland pipewire pipewire-alsa pipewire-pulse wireplumber xdg-desktop-portal xdg-desktop-portal-kde powerdevil plasma-pa upower pulseaudio-utils
        konsole dolphin kate kinfocenter mesa-utils vulkan-tools
        systemsettings kde-config-screenlocker kio-extras xdg-user-dirs
        dolphin-plugins ffmpegthumbs kdegraphics-thumbnailers kimageformat6-plugins plasma-settings angelfish
        gstreamer1.0-plugins-base gstreamer1.0-plugins-good sound-theme-freedesktop libcanberra-pulse
        polkit-kde-agent-1 pkexec wl-clipboard ark kcalc libpam-systemd libpam-modules libpam-kwallet5
        breeze-icon-theme plasma-desktoptheme libqt6svg6 qt6-svg-plugins
        qml6-module-org-kde-kirigami qml6-module-qtquick-controls qml6-module-qtquick-layouts qml6-module-qtquick-templates
    )
    if need_zh_packs; then
        packages+=(fonts-noto-cjk)
    fi

    local version_codename="${VERSION_CODENAME:-}"
    version_codename="${version_codename,,}"
    case "${ID:-}:${VERSION_ID:-${version_codename}}" in
        debian:13|debian:14*|debian:forky|debian:testing)
            packages+=(gwenview okular)
            if apt-cache show qmlkonsole >/dev/null 2>&1; then
                packages+=(qmlkonsole)
            fi
            if apt-cache show plasma-keyboard >/dev/null 2>&1; then
                packages+=(plasma-keyboard qt6-virtualkeyboard-plugin qml6-module-qtquick-virtualkeyboard)
            else
                packages+=(maliit-keyboard maliit-framework)
            fi
            ;;
        ubuntu:26.04)
            packages+=(qt6-translations-l10n)
            if need_zh_packs; then
                packages+=(language-pack-kde-zh-hans language-pack-zh-hans)
            fi
            if apt-cache show qmlkonsole >/dev/null 2>&1; then
                packages+=(qmlkonsole)
            fi
            if apt-cache show kclock >/dev/null 2>&1; then
                packages+=(kclock)
            fi
            if apt-cache show plasma-keyboard >/dev/null 2>&1; then
                packages+=(plasma-keyboard qt6-virtualkeyboard-plugin qml6-module-qtquick-virtualkeyboard)
            else
                packages+=(maliit-keyboard maliit-framework maliit-server-qt6)
            fi
            ;;
        *)
            echo "KDE mobile 不支持当前系统：${ID:-unknown} ${VERSION_ID:-${VERSION_CODENAME:-}}" >&2
            return 1
            ;;
    esac

    apt-get install -y --no-install-recommends "${packages[@]}"
    apt-get purge -y --auto-remove modemmanager || true
}

install_fedora() {
    local settings_package=systemsettings
    case "${VERSION_ID:-}" in
        43|44) ;;
        45) settings_package=plasma-systemsettings ;;
        *) echo "KDE mobile 不支持 Fedora ${VERSION_ID:-}" >&2; return 1 ;;
    esac

    local -a packages=(
        dbus-x11 xrandr xset xrdb xhost google-noto-sans-fonts google-noto-emoji-color-fonts xorg-x11-server-Xorg xorg-x11-server-Xwayland wayland-utils
        plasma-nano plasma-mobile
        kwin pipewire pipewire-alsa pipewire-pulseaudio wireplumber xdg-desktop-portal xdg-desktop-portal-kde powerdevil plasma-pa upower pulseaudio-utils
        konsole dolphin kate kinfocenter glx-utils vulkan-tools wl-clipboard ark kcalc
        "$settings_package" kscreenlocker kio-extras xdg-user-dirs
        dolphin-plugins ffmpegthumbs kdegraphics-thumbnailers kf6-kimageformats plasma-settings angelfish
        gstreamer1-plugins-base gstreamer1-plugins-good sound-theme-freedesktop libcanberra-gtk3
        polkit-kde-agent-1 plasma-workspace breeze-icon-theme plasma-breeze qt6-qtsvg
        kf6-kirigami qt6-qtquickcontrols2 qt6-qtdeclarative
    )
    if need_zh_packs; then
        packages+=(google-noto-cjk-fonts glibc-langpack-zh)
    fi
    if dnf -q list --available plasma-keyboard >/dev/null 2>&1; then
        packages+=(plasma-keyboard qt6-qtvirtualkeyboard)
        if dnf -q list --available kcm-plasma-keyboard >/dev/null 2>&1; then
            packages+=(kcm-plasma-keyboard)
        fi
    else
        packages+=(maliit-keyboard maliit-framework)
    fi

    dnf install -y --setopt=install_weak_deps=False "${packages[@]}"
    dnf remove -y ModemManager || true
}

install_arch() {
    local -a packages=(
        xorg-xrandr noto-fonts noto-fonts-emoji plasma-desktop plasma-workspace
        plasma-mobile plasma-settings plasma-camera plasma-keyboard plasma-nano
        kwin qt6-wayland qt6-svg qt6-virtualkeyboard wayland-utils xorg-xwayland xorg-server
        pipewire pipewire-alsa pipewire-pulse wireplumber xdg-desktop-portal xdg-desktop-portal-kde powerdevil plasma-pa upower
        kscreen ark konsole qmlkonsole dolphin kate kinfocenter mesa-utils libpulse vulkan-tools wl-clipboard kcalc
        aha clinfo dmidecode kfind filelight glmark2 vkmark
        systemsettings kscreenlocker kio-extras xdg-user-dirs
        dolphin-plugins ffmpegthumbs kdegraphics-thumbnailers kimageformats
        plasma-browser-integration angelfish kclock libcanberra
        gstreamer gst-plugins-base gst-plugins-good sound-theme-freedesktop polkit-kde-agent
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
        *) echo "KDE mobile 不支持当前发行版：$ID" >&2; return 1 ;;
    esac
}

case "${1:-install}" in
    install) install_profile ;;
    configure-environment) configure_environment "${2:-}" ;;
    *) echo "KDE mobile profile 操作无效：$1" >&2; exit 1 ;;
esac
