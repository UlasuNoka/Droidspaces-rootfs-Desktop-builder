#!/usr/bin/env bash
set -euo pipefail

# shellcheck disable=SC1091
source "${ROOTFS_DIR:-}/etc/os-release"

compile_zygone_touch_shim() {
    local -a specs=("$@")
    local shim_src shim_so
    local i
    local compiler=''

    ((${#specs[@]} >= 2 && ${#specs[@]} % 2 == 0)) || {
        echo "compile_zygone_touch_shim 参数无效，需要成对提供源码与目标 .so" >&2
        return 1
    }

    for ((i = 0; i < ${#specs[@]}; i += 2)); do
        shim_src="${specs[i]}"
        shim_so="${specs[i + 1]}"
        [[ -f "$shim_src" ]] || {
            echo "缺少 mutter-devkit touch shim 源码：$shim_src" >&2
            return 1
        }
        install -d -m 0755 "$(dirname "$shim_so")"
    done

    if command -v gcc >/dev/null 2>&1; then
        compiler=gcc
    elif command -v cc >/dev/null 2>&1; then
        compiler=cc
    fi

    if [[ -n "$compiler" ]] &&
       printf '#include <dlfcn.h>\n#include <errno.h>\n' | "$compiler" -E - >/dev/null 2>&1; then
        for ((i = 0; i < ${#specs[@]}; i += 2)); do
            shim_src="${specs[i]}"
            shim_so="${specs[i + 1]}"
            "$compiler" -shared -fPIC -O2 -Wall -Wextra -o "$shim_so" "$shim_src" -ldl
        done
    else
        (
            set -euo pipefail
            local -a missing_pkgs=()
            local pkg

            case "$ID" in
                debian|ubuntu)
                    export DEBIAN_FRONTEND=noninteractive
                    for pkg in gcc libc6-dev; do
                        dpkg-query -W -f='${Status}\n' "$pkg" 2>/dev/null | grep -q 'install ok installed' || missing_pkgs+=("$pkg")
                    done
                    # shellcheck disable=SC2329
                    cleanup_compiler() {
                        if ((${#missing_pkgs[@]} > 0)); then
                            apt-get purge -y "${missing_pkgs[@]}" || true
                            apt-get autoremove -y --purge || true
                        fi
                        apt-get clean || true
                        rm -rf /var/lib/apt/lists/*
                    }
                    trap cleanup_compiler EXIT
                    if ((${#missing_pkgs[@]} > 0)); then
                        apt-get update
                        apt-get install -y --no-install-recommends "${missing_pkgs[@]}"
                    fi
                    ;;
                fedora)
                    for pkg in gcc glibc-devel; do
                        rpm -q "$pkg" >/dev/null 2>&1 || missing_pkgs+=("$pkg")
                    done
                    # shellcheck disable=SC2329
                    cleanup_compiler() {
                        if ((${#missing_pkgs[@]} > 0)); then
                            dnf remove -y "${missing_pkgs[@]}" || true
                        fi
                        dnf clean all || true
                        rm -rf /var/cache/dnf
                    }
                    trap cleanup_compiler EXIT
                    if ((${#missing_pkgs[@]} > 0)); then
                        dnf install -y --setopt=install_weak_deps=False "${missing_pkgs[@]}"
                    fi
                    ;;
                arch|archarm|archlinux)
                    for pkg in gcc; do
                        pacman -Q "$pkg" >/dev/null 2>&1 || missing_pkgs+=("$pkg")
                    done
                    # shellcheck disable=SC2329
                    cleanup_compiler() {
                        if ((${#missing_pkgs[@]} > 0)); then
                            pacman -Rns --noconfirm "${missing_pkgs[@]}" || true
                        fi
                        rm -rf /var/cache/pacman/pkg/*
                    }
                    trap cleanup_compiler EXIT
                    if ((${#missing_pkgs[@]} > 0)); then
                        pacman -S --noconfirm --needed "${missing_pkgs[@]}"
                    fi
                    ;;
                *)
                    echo "无法为当前发行版自动安装编译器：$ID" >&2
                    exit 1
                    ;;
            esac

            if command -v gcc >/dev/null 2>&1; then
                compiler=gcc
            elif command -v cc >/dev/null 2>&1; then
                compiler=cc
            else
                echo "临时安装编译器后仍未找到 gcc/cc" >&2
                exit 1
            fi

            for ((i = 0; i < ${#specs[@]}; i += 2)); do
                shim_src="${specs[i]}"
                shim_so="${specs[i + 1]}"
                "$compiler" -shared -fPIC -O2 -Wall -Wextra -o "$shim_so" "$shim_src" -ldl
            done
        )
    fi

    for ((i = 0; i < ${#specs[@]}; i += 2)); do
        shim_so="${specs[i + 1]}"
        [[ -s "$shim_so" ]] || {
            echo "编译 mutter-devkit touch shim 失败：$shim_so" >&2
            return 1
        }
        chmod 0755 "$shim_so"
    done
}

configure_zygone_runtime() {
    local rootfs="${ROOTFS_DIR:-}"
    rootfs="${rootfs%/}"
    local dropin_dir dropin_file
    local shell_template_unit="${rootfs}/usr/lib/systemd/user/org.gnome.Shell@.service"
    local shell_wayland_unit="${rootfs}/usr/lib/systemd/user/org.gnome.Shell@wayland.service"

    if [[ -x "${rootfs}/usr/libexec/mutter-devkit" || -x "${rootfs}/usr/lib/mutter-devkit" ]]; then
        local shim_src="${rootfs}/usr/local/share/droidspaces/zygone/mdk-touch-shim.c"
        local shim_so="${rootfs}/usr/local/lib/droidspaces/libmdk-touch-shim.so"
        local queue_fix_src="${rootfs}/usr/local/share/droidspaces/zygone/mutter-touch-queue-fix.c"
        local queue_fix_so="${rootfs}/usr/local/lib/droidspaces/libmutter-touch-queue-fix.so"
        local refresh_fix_src="${rootfs}/usr/local/share/droidspaces/zygone/mutter-virtual-refresh-fix.c"
        local refresh_fix_so="${rootfs}/usr/local/lib/droidspaces/libmutter-virtual-refresh-fix.so"
        local exec_start

        if [[ -f "$shell_template_unit" ]]; then
            dropin_dir="${rootfs}/etc/systemd/user/org.gnome.Shell@.service.d"
            exec_start='/usr/bin/gnome-shell --mode=%i --devkit'
        elif [[ -f "$shell_wayland_unit" ]]; then
            dropin_dir="${rootfs}/etc/systemd/user/org.gnome.Shell@wayland.service.d"
            exec_start='/usr/bin/gnome-shell --devkit'
        else
            echo "检测到 mutter-devkit，但未找到 org.gnome.Shell@.service 或 org.gnome.Shell@wayland.service" >&2
            return 1
        fi

        if [[ -z "$rootfs" ]]; then
            compile_zygone_touch_shim \
                "$shim_src" "$shim_so" \
                "$queue_fix_src" "$queue_fix_so" \
                "$refresh_fix_src" "$refresh_fix_so"
        fi

        local refresh_rate="${GNOME_REFRESH_RATE_ARG:-${MUTTER_VIRTUAL_REFRESH_RATE:-60}}"
        if [[ ! "$refresh_rate" =~ ^[0-9]+(\.[0-9]+)?$ ]] ||
           ! LC_ALL=C awk -v r="$refresh_rate" 'BEGIN { exit !(r >= 30 && r <= 240) }'; then
            refresh_rate=60
        fi

        dropin_file="${dropin_dir}/10-zygone-devkit.conf"
        install -d -m 0755 "$dropin_dir"
        cat > "$dropin_file" <<EOF
[Service]
Environment=LD_PRELOAD=/usr/local/lib/droidspaces/libmdk-touch-shim.so:/usr/local/lib/droidspaces/libmutter-touch-queue-fix.so:/usr/local/lib/droidspaces/libmutter-virtual-refresh-fix.so
Environment=MUTTER_VIRTUAL_REFRESH_RATE=${refresh_rate}
ExecStart=
ExecStart=${exec_start}
EOF
        chmod 0644 "$dropin_file"
    elif [[ -f "$shell_wayland_unit" ]]; then
        dropin_dir="${rootfs}/etc/systemd/user/org.gnome.Shell@wayland.service.d"
        dropin_file="${dropin_dir}/10-zygone-nested.conf"
        install -d -m 0755 "$dropin_dir"
        cat > "$dropin_file" <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/bin/gnome-shell --nested --wayland
EOF
        chmod 0644 "$dropin_file"
    elif [[ -f "$shell_template_unit" ]]; then
        echo "检测到 GNOME 50+ (org.gnome.Shell@.service)，但缺少 mutter-devkit 可执行文件" >&2
        return 1
    else
        echo "未找到 GNOME Shell systemd 用户单元（org.gnome.Shell@.service 或 org.gnome.Shell@wayland.service）" >&2
        return 1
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
        XDG_CURRENT_DESKTOP=GNOME
        XDG_SESSION_DESKTOP=gnome
        GNOME_SHELL_SESSION_MODE=gnome
    )

    case "$backend" in
        anland-wayland)
            assignments+=(
                WAYLAND_DISPLAY=wayland-anland
                GNOME_WAYLAND_DISPLAY=wayland-anland
                QT_QPA_PLATFORM=wayland
                ANLAND=1
                ANLAND_SOCKET=/run/display.sock
                ANLAND_DRM_DEVICE=/dev/dri/renderD128
            )
            ;;
        zygone-wayland)
            assignments+=(
                'QT_QPA_PLATFORM="wayland;xcb"'
            )
            ;;
        *)
            echo "GNOME 显示后端无效：$backend" >&2
            return 1
            ;;
    esac

    touch "$environment_file"
    for assignment in "${assignments[@]}"; do
        key="${assignment%%=*}"
        grep -q "^${key}=" "$environment_file" || printf '%s\n' "$assignment" >> "$environment_file"
    done

    if [[ "$backend" == zygone-wayland ]]; then
        configure_zygone_runtime
    fi
}

need_zh_packs() {
    [[ "${ENABLE_zh_tz_ARG:-false}" == true || "${LOCALE_ARG:-}" == zh_* ]]
}

install_apt() {
    local -a packages=(
        dbus-x11 dbus-user-session libdisplay-info-bin
        fonts-noto-core fonts-noto-color-emoji
        gnome-shell gnome-session gnome-control-center gnome-settings-daemon mutter
        gnome-terminal gnome-text-editor nautilus gnome-tweaks
        gnome-keyring libpam-gnome-keyring polkitd pkexec upower
        pipewire pipewire-alsa pipewire-pulse wireplumber pulseaudio-utils
        mesa-utils vulkan-tools aha clinfo dmidecode glmark2
        wayland-utils wl-clipboard xwayland xdg-user-dirs xdg-user-dirs-gtk xdg-desktop-portal-gnome xdg-desktop-portal-gtk
        adwaita-icon-theme file-roller gnome-calculator gnome-disk-utility
        gstreamer1.0-plugins-base gstreamer1.0-plugins-good
        libcanberra-pulse sound-theme-freedesktop
    )
    if need_zh_packs; then
        packages+=(fonts-noto-cjk)
    fi

    local version_codename="${VERSION_CODENAME:-}"
    version_codename="${version_codename,,}"
    case "${ID:-}:${VERSION_ID:-${version_codename}}" in
        debian:13)
            packages+=(vkmark evince eog desktop-base gnome firefox-esr gnome-music)
            ;;
        debian:14*|debian:forky|debian:testing)
            packages+=(papers loupe desktop-base gnome-backgrounds)
            if [[ "${ENABLE_chrome_ARG:-true}" != true ]]; then
                packages+=(firefox-esr)
            fi
            if [[ "${DISPLAY_BACKEND:-}" == zygone-wayland ]]; then
                packages+=(mutter-dev-bin)
            fi
            ;;
        ubuntu:26.04)
            packages+=(
                vkmark evince eog
                ubuntu-settings ubuntu-wallpapers
                yaru-theme-gnome-shell yaru-theme-gtk yaru-theme-icon yaru-theme-sound
            )
            if need_zh_packs; then
                packages+=(language-pack-gnome-zh-hans language-pack-zh-hans)
            fi
            if [[ "${DISPLAY_BACKEND:-}" == zygone-wayland ]]; then
                packages+=(mutter-dev-bin)
            fi
            ;;
        *)
            echo "GNOME 不支持当前系统：${ID:-unknown} ${VERSION_ID:-${VERSION_CODENAME:-}}" >&2
            return 1
            ;;
    esac

    apt-get install -y --no-install-recommends "${packages[@]}"

    if [[ "${ID:-}:${VERSION_ID:-}" == debian:13 ]]; then
        systemctl --root=/ disable gdm3.service display-manager.service
        systemctl --root=/ mask gdm3.service display-manager.service
        # Debian 13 的 gnome 元包通过 gnome-core 硬依赖 gnome-system-monitor；
        # 保留元包避免破坏依赖链，改为隐藏其桌面入口（由 Mission Center 替代）。
        install -d -m 0755 /usr/local/share/applications
        local monitor_desktop matched=0
        for monitor_desktop in org.gnome.SystemMonitor.desktop gnome-system-monitor.desktop; do
            if [[ -f "/usr/share/applications/$monitor_desktop" ]]; then
                cat > "/usr/local/share/applications/$monitor_desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=System Monitor
Hidden=true
NoDisplay=true
EOF
                chmod 0644 "/usr/local/share/applications/$monitor_desktop"
                matched=1
            fi
        done
        if [[ "$matched" -eq 0 ]]; then
            cat > /usr/local/share/applications/org.gnome.SystemMonitor.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=System Monitor
Hidden=true
NoDisplay=true
EOF
            chmod 0644 /usr/local/share/applications/org.gnome.SystemMonitor.desktop
        fi
    fi
}

install_arch() {
    local -a packages=(
        noto-fonts noto-fonts-emoji
        gnome-shell gnome-session gnome-control-center gnome-settings-daemon mutter
        gnome-terminal gnome-text-editor nautilus gnome-tweaks
        gnome-keyring polkit upower
        pipewire pipewire-alsa pipewire-pulse wireplumber
        mesa-utils vulkan-tools aha clinfo dmidecode glmark2 vkmark
        wayland-utils wl-clipboard xorg-xwayland xdg-user-dirs xdg-user-dirs-gtk xdg-desktop-portal-gnome xdg-desktop-portal-gtk
        adwaita-icon-theme file-roller evince eog gnome-calculator gnome-disk-utility gst-plugins-base gst-plugins-good
        libcanberra sound-theme-freedesktop gnome-backgrounds
    )
    if need_zh_packs; then
        packages+=(noto-fonts-cjk)
    fi
    if [[ "${ENABLE_chrome_ARG:-true}" != true ]]; then
        packages+=(firefox)
    fi
    if [[ "${DISPLAY_BACKEND:-}" == zygone-wayland ]]; then
        packages+=(mutter-devkit)
    fi

    pacman -S --noconfirm --needed "${packages[@]}"
}

install_profile() {
    case "$ID" in
        debian|ubuntu) install_apt ;;
        fedora) install_fedora ;;
        arch|archarm|archlinux) install_arch ;;
        *) echo "GNOME 不支持当前发行版：$ID" >&2; return 1 ;;
    esac
}

install_fedora() {
    case "${VERSION_ID:-}" in
        43|44|45) ;;
        *) echo "GNOME 不支持 Fedora ${VERSION_ID:-}" >&2; return 1 ;;
    esac

    local -a packages=(
        dbus-x11 libdisplay-info
        google-noto-sans-fonts google-noto-color-emoji-fonts
        gnome-shell gnome-session gnome-control-center gnome-settings-daemon mutter
        gnome-terminal gnome-text-editor nautilus gnome-tweaks
        gnome-keyring gnome-keyring-pam polkit upower pipewire pipewire-alsa pipewire-pulseaudio wireplumber
        glx-utils vulkan-tools pulseaudio-utils aha clinfo dmidecode glmark2 vkmark
        wayland-utils wl-clipboard xorg-x11-server-Xwayland xdg-user-dirs xdg-user-dirs-gtk
        xdg-desktop-portal-gnome xdg-desktop-portal-gtk
        adwaita-icon-theme adwaita-cursor-theme
        file-roller papers loupe gnome-calculator gnome-disk-utility
        gstreamer1-plugins-base gstreamer1-plugins-good libcanberra sound-theme-freedesktop
        gnome-backgrounds
    )
    if need_zh_packs; then
        packages+=(google-noto-sans-cjk-fonts)
    fi
    if [[ "${ENABLE_chrome_ARG:-true}" != true ]]; then
        packages+=(firefox)
    fi
    if [[ "${DISPLAY_BACKEND:-}" == zygone-wayland ]]; then
        packages+=(mutter-devkit)
    fi

    dnf install -y --setopt=install_weak_deps=False "${packages[@]}"
}

case "${1:-install}" in
    install) install_profile ;;
    configure-environment) configure_environment "${2:-}" ;;
    *)
        echo "GNOME profile 操作无效：$1" >&2
        exit 1
        ;;
esac
