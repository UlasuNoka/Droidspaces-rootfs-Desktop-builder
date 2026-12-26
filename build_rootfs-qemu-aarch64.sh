#!/bin/bash
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_DIR/scripts/lib/desktop-config.sh"
source "$REPO_DIR/scripts/lib/anland-build.sh"
source "$REPO_DIR/scripts/lib/rootfs-config.sh"

: "${VERSION:=dev}"
TARGET_ARCH="aarch64"     # 产物命名使用的目标架构
PLATFORM="linux/arm64"    # Docker buildx 的平台参数

ENABLE_binfmt="false"
DESKTOP_AUTOSTART="false"
ENABLE_nosnap="true"
ENABLE_systemd257="false"
ENABLE_chrome="true"
ENABLE_flatpak="true"
ENABLE_mission_center="true"
ENABLE_usb_manager="false"
ENABLE_zh_tz="false"
PulseAudio="none"
DISPLAY_BACKEND_INPUT="zygone-wayland"
TIMEZONE="${TIMEZONE:-Europe/Kyiv}"
LOCALE="${LOCALE:-en_US.UTF-8}"
PHOC_SCALE="${PHOC_SCALE:-2.5}"
GNOME_REFRESH_RATE="${GNOME_REFRESH_RATE:-60}"
TIMEZONE_SET=false
LOCALE_SET=false
# Parse build flags (-i Dockerfile/target, -v version, etc.)
while getopts "i:v:K:L:B:P:C:F:M:U:t:l:p:r:a:b:c:d:e:f:g:h:n:S:u:A:" opt; do
  case $opt in
    i) DOCKERFILE="$OPTARG" ;;
    v) VERSION="$OPTARG" ;;
    K) DESKTOP_INPUT="$OPTARG" ;;
    L) DESKTOP_AUTOSTART="$OPTARG" ;;
    B) DISPLAY_BACKEND_INPUT="$OPTARG" ;;
    P) PulseAudio="$OPTARG" ;;
    t) TIMEZONE="$OPTARG"; TIMEZONE_SET=true ;;
    l) LOCALE="$OPTARG"; LOCALE_SET=true ;;
    p) PHOC_SCALE="$OPTARG" ;;
    r) GNOME_REFRESH_RATE="$OPTARG" ;;
    g) ENABLE_zh_tz="$OPTARG" ;;
    a) ENABLE_binfmt="$OPTARG" ;;
    b) ENABLE_yj="$OPTARG" ;;
    c) ENABLE_mesa="$OPTARG" ;;
    d) ENABLE_kfgj="$OPTARG" ;;
    e) ENABLE_zip="$OPTARG" ;;
    f) ENABLE_docker="$OPTARG" ;;
    h) ENABLE_srf="$OPTARG" ;;
    n) ENABLE_nosnap="$OPTARG" ;;
    S) ENABLE_systemd257="$OPTARG" ;;
    C) ENABLE_chrome="$OPTARG" ;;
    F) ENABLE_flatpak="$OPTARG" ;;
    M) ENABLE_mission_center="$OPTARG" ;;
    U) ENABLE_usb_manager="$OPTARG" ;;
    u) USERNAME="$OPTARG" ;;
    A) LEGACY_ANLAND_INPUT="$OPTARG" ;;
    *) echo "Usage: $0 -i <target|template.Dockerfile> -K <none|KDE|'KDE mobile'|GNOME|Phosh|'Anland Next'|Niri|Hyprland|Mango|Denial> [-B <x11|anland-wayland|zygone-wayland>] [-t <tz>] [-l <locale>] [-p <phoc_scale>] [-r <gnome_refresh_rate>] [-F true|false] [-M true|false] [-U true|false]" >&2; exit 1 ;;
  esac
done

: "${USERNAME:=UlasuNoka}"
: "${ANLAND_RELEASE_REPOSITORY:=Goldzxcbug/droidspaces-package}"
: "${ANLAND_PACKAGE_REVISION:=}"

if [[ ! "$TIMEZONE" =~ ^[A-Za-z0-9_+/.-]+$ || "$TIMEZONE" == *..* ]]; then
  echo "Error: invalid timezone '$TIMEZONE'." >&2
  exit 1
fi
case "$LOCALE" in
  en_US.UTF-8|uk_UA.UTF-8|zh_CN.UTF-8) ;;
  *) echo "Error: unsupported locale '$LOCALE'." >&2; exit 1 ;;
esac
if [[ ! "$PHOC_SCALE" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
  echo "Error: invalid phoc scale '$PHOC_SCALE'." >&2
  exit 1
fi
if [[ ! "$GNOME_REFRESH_RATE" =~ ^[0-9]+(\.[0-9]+)?$ ]] ||
   ! LC_ALL=C awk -v r="$GNOME_REFRESH_RATE" 'BEGIN { exit !(r >= 30 && r <= 240) }'; then
  echo "Error: invalid GNOME refresh rate '$GNOME_REFRESH_RATE' (expected 30-240)." >&2
  exit 1
fi
if [[ "$LOCALE" == "zh_CN.UTF-8" ]]; then
  ENABLE_zh_tz="true"
elif [[ "$ENABLE_zh_tz" == "true" ]]; then
  [[ "$TIMEZONE_SET" == true ]] || TIMEZONE="Asia/Shanghai"
  [[ "$LOCALE_SET" == true ]] || LOCALE="zh_CN.UTF-8"
fi

if ! DESKTOP="$(desktop_normalize "${DESKTOP_INPUT:-}")"; then
  echo "错误：-K 桌面名称无效。" >&2
  exit 1
fi
if [[ -n "${LEGACY_ANLAND_INPUT:-}" ]]; then
  case "$LEGACY_ANLAND_INPUT" in
    true) DISPLAY_BACKEND_INPUT="anland-wayland" ;;
    false) DISPLAY_BACKEND_INPUT="x11" ;;
    *) echo "错误：旧参数 -A 只支持 true 或 false。" >&2; exit 1 ;;
  esac
fi
if ! DISPLAY_BACKEND="$(display_backend_normalize "$DISPLAY_BACKEND_INPUT")"; then
  echo "错误：-B 只支持 x11、anland-wayland 或 zygone-wayland。" >&2
  exit 1
fi
case "$DESKTOP_AUTOSTART" in true|false) ;; *) echo "错误：-L 只支持 true 或 false。" >&2; exit 1 ;; esac
case "$ENABLE_systemd257" in
  true)
    case "$DESKTOP" in
      kde)
        echo "提示：systemd 257 已启用，普通 KDE 位于验证支持白名单中。"
        ;;
      none)
        DISPLAY_BACKEND="x11"
        DESKTOP_AUTOSTART="false"
        ;;
      *)
        echo "提示：systemd 257 尚不支持 $DESKTOP，强制使用 none 桌面并关闭桌面自启动。"
        DESKTOP="none"
        DISPLAY_BACKEND="x11"
        DESKTOP_AUTOSTART="false"
        ;;
    esac
    ;;
  false) ;;
  *) echo "错误：-S 只支持 true 或 false。" >&2; exit 1 ;;
esac

case "$ENABLE_chrome" in true|false) ;; *) echo "错误：-C 只支持 true 或 false。" >&2; exit 1 ;; esac
case "$ENABLE_flatpak" in true|false) ;; *) echo "Error: -F must be true or false." >&2; exit 1 ;; esac
case "$ENABLE_mission_center" in true|false) ;; *) echo "Error: -M must be true or false." >&2; exit 1 ;; esac
case "$ENABLE_usb_manager" in true|false) ;; *) echo "Error: -U must be true or false." >&2; exit 1 ;; esac
if [[ "$DESKTOP" == none ]]; then
  DISPLAY_BACKEND="x11"
fi
if [[ "$DISPLAY_BACKEND" == x11 && "$DESKTOP" == phosh ]]; then
  DISPLAY_BACKEND="zygone-wayland"
fi
# 校验：检查是否传递了构建目标或 Dockerfile 模板文件
if [ -z "$DOCKERFILE" ]; then
    echo "错误：必须使用 -i 参数指定构建目标或模板文件。"
    exit 1
fi

resolve_target_dockerfile "$DOCKERFILE" "$REPO_DIR"
PREFIX="$RESOLVED_TARGET"
DOCKERFILE="$RESOLVED_DOCKERFILE"
FEDORA_VERSION="$RESOLVED_FEDORA_VERSION"

# 校验：检查解析后的 Dockerfile 文件在本地是否存在
if [ ! -f "$DOCKERFILE" ]; then
    echo "错误：找不到模板文件 '$DOCKERFILE'。"
    exit 1
fi

if [[ "$DISPLAY_BACKEND" == x11 ]]; then
  case "$PREFIX:$DESKTOP" in
    Debian-Testing:kde|Debian-Testing:kde-mobile|Debian-Testing:gnome)
      DISPLAY_BACKEND="zygone-wayland"
      ;;
    Fedora-45:kde|Arch:kde|*:kde-mobile|*:gnome|*:anland-next|*:niri|*:hyprland|*:mango|*:denial)
      DISPLAY_BACKEND="anland-wayland"
      ;;
  esac
fi
if [[ "$DISPLAY_BACKEND" == anland-wayland || "$DISPLAY_BACKEND" == zygone-wayland ]]; then
  PulseAudio="none"
fi
ANLAND_PACKAGE_FAMILY="$(anland_package_family "$DESKTOP" "$DISPLAY_BACKEND" || true)"
ZYGONE_PACKAGE_FAMILY="$(zygone_package_family "$PREFIX" "$DESKTOP" "$DISPLAY_BACKEND" || true)"

if ! desktop_target_supported "$PREFIX" "$DESKTOP"; then
  echo "错误：$PREFIX 不支持桌面 $DESKTOP。" >&2
  exit 1
fi
if ! desktop_backend_supported "$PREFIX" "$DESKTOP" "$DISPLAY_BACKEND"; then
  echo "错误：$PREFIX 不支持 $DESKTOP/$DISPLAY_BACKEND 组合。" >&2
  exit 1
fi
if [[ "$DESKTOP" == none && "$DESKTOP_AUTOSTART" == true ]]; then
  echo "错误：桌面为 none 时不能启用桌面自启动。" >&2
  exit 1
fi

echo "========================================================="
echo " Build Target   : $PREFIX"
echo " Dockerfile     : $DOCKERFILE"
echo " Version        : $VERSION"
echo " Platform       : $PLATFORM"
echo " Username       : $USERNAME"
echo " Timezone/Locale: $TIMEZONE / $LOCALE"
echo " Desktop        : $DESKTOP (autostart: $DESKTOP_AUTOSTART)"
echo " Display Backend: $DISPLAY_BACKEND (phoc scale: $PHOC_SCALE, gnome refresh: ${GNOME_REFRESH_RATE}Hz)"
echo " Flatpak        : $ENABLE_flatpak | Mission Center: $ENABLE_mission_center | USB Manager: $ENABLE_usb_manager"
echo " Chrome         : $ENABLE_chrome | nosnap: $ENABLE_nosnap | binfmt: $ENABLE_binfmt"
echo " Hardware/NAT   : ${ENABLE_yj:-false} | systemd 257: $ENABLE_systemd257"
echo "========================================================="

# Fetch and verify TUI scripts and installers for this build.
mkdir -p -- "$REPO_DIR/.build" || exit 1
TUI_DIR="$(mktemp -d "$REPO_DIR/.build/tui.XXXXXXXX")" || exit 1
trap 'rm -rf -- "$TUI_DIR"; rm -f -- "$TUI_DIR.lock"' EXIT
if ! bash "$REPO_DIR/scripts/sync-tui.sh" --output "$TUI_DIR" \
    --source "${DROIDSPACES_TUI_SOURCE:-git}"; then
  exit 1
fi

if [ -n "$ANLAND_PACKAGE_FAMILY" ]; then
  if ! anland_prepare_release "$ANLAND_PACKAGE_FAMILY" "$ANLAND_RELEASE_REPOSITORY" "$ANLAND_PACKAGE_REVISION"; then
    exit 1
  fi
  ANLAND_RELEASE_TAG="$ANLAND_RESOLVED_RELEASE_TAG"
  ANLAND_PACKAGE_REVISION="$ANLAND_RESOLVED_REVISION"
  echo " Anland ${ANLAND_PACKAGE_FAMILY^^} package Release: $ANLAND_RELEASE_REPOSITORY @ $ANLAND_RELEASE_TAG"
elif [ -n "$ZYGONE_PACKAGE_FAMILY" ]; then
  if ! zygone_prepare_release "$ZYGONE_PACKAGE_FAMILY" "$ANLAND_RELEASE_REPOSITORY" "$ANLAND_PACKAGE_REVISION"; then
    exit 1
  fi
  ANLAND_RELEASE_TAG="$ANLAND_RESOLVED_RELEASE_TAG"
  ANLAND_PACKAGE_REVISION="$ANLAND_RESOLVED_REVISION"
  echo " Zygone ${ZYGONE_PACKAGE_FAMILY^^} package Release: $ANLAND_RELEASE_REPOSITORY @ $ANLAND_RELEASE_TAG"
else
  ANLAND_PACKAGE_REVISION="disabled"
fi

# 1. Cross-arch QEMU/binfmt setup
echo "Initializing QEMU/binfmt support..."
docker run --privileged --rm tonistiigi/binfmt --install all > /dev/null 2>&1

# 2. Buildx builder setup
if ! docker buildx inspect droidspaces-builder >/dev/null 2>&1; then
    echo "Creating buildx builder: droidspaces-builder"
    docker buildx create --name droidspaces-builder --driver docker-container --use
else
    echo "Using existing buildx builder: droidspaces-builder"
    docker buildx use droidspaces-builder
fi

docker buildx inspect --bootstrap || echo "Warning: bootstrap failed, continuing..."

set -e

# 3. Core build pipeline
TEMP_TAR="custom-${PREFIX}-${DESKTOP}-rootfs.tar"
if [ "$DESKTOP" = "none" ]; then
  DISPLAY_LABEL="CLI"
else
  DISPLAY_LABEL="$(display_backend_label "$DISPLAY_BACKEND")"
fi
FINAL_NAME="${PREFIX}-${DESKTOP}-${DISPLAY_LABEL}-Droidspaces-rootfs-${TARGET_ARCH}-${VERSION}.tar.xz"

echo "Running Docker Buildx ($PLATFORM cross-arch mode)..."

EXTRA_BUILD_ARGS=()
if [ -n "$FEDORA_VERSION" ]; then
  EXTRA_BUILD_ARGS+=(--build-arg "FEDORA_VERSION=$FEDORA_VERSION")
fi
if [ -n "${USER_PASSWORD:-}" ]; then
  EXTRA_BUILD_ARGS+=(--secret "id=user_password,env=USER_PASSWORD")
fi

docker buildx build \
  --build-context "droidspaces-tui=$TUI_DIR" \
  --platform "$PLATFORM" \
  --target export \
  --output type=tar,dest="$TEMP_TAR" \
  "${EXTRA_BUILD_ARGS[@]}" \
  --build-arg DESKTOP="$DESKTOP" \
  --build-arg DESKTOP_AUTOSTART="$DESKTOP_AUTOSTART" \
  --build-arg DISPLAY_BACKEND="$DISPLAY_BACKEND" \
  --build-arg PulseAudio="$PulseAudio" \
  --build-arg TIMEZONE_ARG="$TIMEZONE" \
  --build-arg LOCALE_ARG="$LOCALE" \
  --build-arg PHOC_SCALE_ARG="$PHOC_SCALE" \
  --build-arg GNOME_REFRESH_RATE_ARG="$GNOME_REFRESH_RATE" \
  --build-arg ENABLE_zh_tz_ARG="$ENABLE_zh_tz" \
  --build-arg ENABLE_binfmt_ARG="$ENABLE_binfmt" \
  --build-arg ENABLE_yj_ARG="$ENABLE_yj" \
  --build-arg ENABLE_mesa_ARG="$ENABLE_mesa" \
  --build-arg ENABLE_kfgj_ARG="$ENABLE_kfgj" \
  --build-arg ENABLE_zip_ARG="$ENABLE_zip" \
  --build-arg ENABLE_docker_ARG="$ENABLE_docker" \
  --build-arg ENABLE_srf_ARG="$ENABLE_srf" \
  --build-arg ENABLE_nosnap_ARG="$ENABLE_nosnap" \
  --build-arg ENABLE_systemd257_ARG="$ENABLE_systemd257" \
  --build-arg ENABLE_chrome_ARG="$ENABLE_chrome" \
  --build-arg ENABLE_flatpak_ARG="$ENABLE_flatpak" \
  --build-arg ENABLE_mission_center_ARG="$ENABLE_mission_center" \
  --build-arg ENABLE_usb_manager_ARG="$ENABLE_usb_manager" \
  --build-arg ANLAND_RELEASE_REPOSITORY="$ANLAND_RELEASE_REPOSITORY" \
  --build-arg ANLAND_PACKAGE_REVISION="$ANLAND_PACKAGE_REVISION" \
  --build-arg USERNAME="$USERNAME" \
  -f "$DOCKERFILE" \
  .

echo "Writing container.config and compressing RootFS..."
package_rootfs_with_config "$TEMP_TAR" "$FINAL_NAME" "$DESKTOP" "$DISPLAY_BACKEND" \
  "${PulseAudio:-none}" "${ENABLE_docker:-false}" "${ENABLE_mesa:-false}" "${ENABLE_zh_tz:-false}"

echo "========================================================="
echo " Build completed: $FINAL_NAME"
echo "========================================================="
