# shellcheck shell=bash
# The UI_*/U_*/DET_* variables set here are read by the scripts that source it.
# shellcheck disable=SC2034
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Neelampalli Charan Balaji
#
# functions/detect.sh — what this machine is. Sourced, never executed.
# Read-only: nothing here changes the system or needs root.
#
#   detect_system      fills the DET_* variables below
#   detect_summary     a human-readable summary (welcome screen, report)
#   detect_gpu_packages  extra, optional packages that suit the GPUs found
#
# GPU policy: drivers are never installed or replaced here. Only userspace
# helpers for a driver that is ALREADY in use are suggested, and all of them
# are optional ("?") — skipped quietly if your repositories don't have them.

detect_system() {
    DET_OS="unknown"; DET_OS_ID="unknown"; DET_OS_VERSION="0"
    if [ -r /etc/os-release ]; then
        # shellcheck source=/dev/null
        DET_OS="$(. /etc/os-release; echo "${PRETTY_NAME:-${NAME:-unknown}}")"
        # shellcheck source=/dev/null
        DET_OS_ID="$(. /etc/os-release; echo "${ID:-unknown}")"
        # shellcheck source=/dev/null
        DET_OS_VERSION="$(. /etc/os-release; echo "${VERSION_ID:-0}")"
    fi
    DET_KERNEL="$(uname -r)"
    DET_ARCH="$(uname -m)"

    DET_CPU="$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo 2>/dev/null | head -n1)"
    [ -n "$DET_CPU" ] || DET_CPU="$(lscpu 2>/dev/null | sed -n 's/^Model name:[[:space:]]*//p' | head -n1)"
    DET_CPU="${DET_CPU:-unknown} ($(nproc 2>/dev/null || echo '?') threads)"

    local kb_total kb_avail
    kb_total="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null)"
    kb_avail="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null)"
    DET_RAM_MB=$(( ${kb_total:-0} / 1024 ))
    DET_RAM="$(awk -v t="${kb_total:-0}" -v a="${kb_avail:-0}" 'BEGIN { printf "%.1f GiB total, %.1f GiB available", t/1048576, a/1048576 }')"

    # GPUs: vendor from the PCI ID, the driver actually bound to it.
    DET_GPUS=(); DET_GPU_VENDORS=""
    local dev class vendor driver name
    for dev in /sys/bus/pci/devices/*; do
        class="$(cat "$dev/class" 2>/dev/null)"
        case "$class" in 0x0300*|0x0302*|0x0380*) ;; *) continue ;; esac
        vendor="$(cat "$dev/vendor" 2>/dev/null)"
        driver="$(basename "$(readlink -f "$dev/driver" 2>/dev/null)" 2>/dev/null)"
        [ "$driver" = driver ] || [ -z "$driver" ] && driver="none"
        name=""
        # "00:02.0 VGA compatible controller: Intel … (rev 04)" -> "Intel …"
        command -v lspci >/dev/null 2>&1 && name="$(lspci -s "$(basename "$dev")" 2>/dev/null | cut -d: -f3- | sed 's/^ *//; s/ (rev [0-9a-f]*)$//')"
        case "$vendor" in
            0x10de) DET_GPU_VENDORS+=" nvidia"; name="${name:-NVIDIA GPU}" ;;
            0x1002) DET_GPU_VENDORS+=" amd"; name="${name:-AMD GPU}" ;;
            0x8086) DET_GPU_VENDORS+=" intel"; name="${name:-Intel GPU}" ;;
            *) name="${name:-GPU $vendor}" ;;
        esac
        DET_GPUS+=("$name [driver: $driver]")
    done
    [ ${#DET_GPUS[@]} -gt 0 ] || DET_GPUS=("none detected")
    DET_NVIDIA_DRIVER=0
    [ -d /sys/module/nvidia ] && DET_NVIDIA_DRIVER=1

    # Display resolution: Hyprland's view when running, else the DRM modes.
    DET_RES=""
    if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && command -v hyprctl >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
        DET_RES="$(hyprctl -j monitors 2>/dev/null | python3 -I -c 'import json,sys
try: print(", ".join("%s %dx%d@%.0fHz" % (m["name"], m["width"], m["height"], m["refreshRate"]) for m in json.load(sys.stdin)))
except Exception: pass' 2>/dev/null)"
    fi
    if [ -z "$DET_RES" ]; then
        local c
        for c in /sys/class/drm/card*-*; do
            [ "$(cat "$c/status" 2>/dev/null)" = connected ] || continue
            local conn="${c##*/}"; conn="${conn#card*-}"   # card1-eDP-1 -> eDP-1
            DET_RES+="${DET_RES:+, }$conn $(head -n1 "$c/modes" 2>/dev/null)"
        done
    fi
    DET_RES="${DET_RES:-unknown}"

    DET_DESKTOP="${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-none (TTY)}}${XDG_SESSION_TYPE:+ ($XDG_SESSION_TYPE)}"
    DET_HYPRLAND="not installed"
    command -v Hyprland >/dev/null 2>&1 && DET_HYPRLAND="$(Hyprland --version 2>/dev/null | head -n1 | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1)"
    [ -n "$DET_HYPRLAND" ] || DET_HYPRLAND="installed (version unknown)"
    DET_WAYBAR="not installed"
    command -v waybar >/dev/null 2>&1 && DET_WAYBAR="$(waybar --version 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1 | tr -d v)"
    if [ -e "$HOME/.config/waybar" ] && [[ "$(readlink -f "$HOME/.config/waybar" 2>/dev/null)" != "${REPO_DIR:-/nonexistent}"/* ]]; then
        DET_WAYBAR+=" — your own config at ~/.config/waybar (backed up before replacing)"
    fi
    DET_QUICKSHELL="not installed"
    if command -v qs >/dev/null 2>&1 || command -v quickshell >/dev/null 2>&1; then
        DET_QUICKSHELL="$( (qs --version 2>/dev/null || quickshell --version 2>/dev/null) | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1)"
        DET_QUICKSHELL="${DET_QUICKSHELL:-installed}"
    fi
    DET_DM="$(basename "$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || true)" .service)"
    [ -n "$DET_DM" ] && [ "$DET_DM" != display-manager ] || DET_DM="none"

    detect_hardware

    local kb_free
    kb_free="$(df -Pk "$HOME" 2>/dev/null | awk 'NR==2 {print $4}')"
    DET_DISK_FREE_MB=$(( ${kb_free:-0} / 1024 ))
    DET_DISK="$(awk -v k="${kb_free:-0}" 'BEGIN { printf "%.1f GiB free in your home", k/1048576 }')"
}

# hw_is_laptop: a portable machine — the DMI chassis type says so, or it has
# a system battery. Cheap and read-only: components.sh uses it to put the
# laptop component in the Recommended preset. AETHER_FORCE_LAPTOP=0/1 overrides.
hw_is_laptop() {
    case "${AETHER_FORCE_LAPTOP:-}" in 1) return 0 ;; 0) return 1 ;; esac
    local t ps
    t="$(cat /sys/class/dmi/id/chassis_type 2>/dev/null || true)"
    # 8 portable, 9 laptop, 10 notebook, 11 hand held, 14 sub notebook,
    # 30 tablet, 31 convertible, 32 detachable
    case "$t" in 8|9|10|11|14|30|31|32) return 0 ;; esac
    for ps in /sys/class/power_supply/*; do
        [ "$(cat "$ps/type" 2>/dev/null)" = Battery ] && [ "$(cat "$ps/scope" 2>/dev/null)" != Device ] && return 0
    done
    return 1
}

# detect_hardware: the parts that differ from one laptop to the next.
detect_hardware() {
    DET_LAPTOP=0; hw_is_laptop && DET_LAPTOP=1
    DET_CHASSIS="desktop"; [ "$DET_LAPTOP" -eq 1 ] && DET_CHASSIS="laptop"
    DET_VENDOR="$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || true)"
    DET_MODEL="$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)"
    case "$DET_MODEL" in "To be filled"*|"System Product Name"|"Default string") DET_MODEL="" ;; esac
    DET_CPU_VENDOR="other"
    case "$(sed -n 's/^vendor_id[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo 2>/dev/null | head -n1)" in
        GenuineIntel) DET_CPU_VENDOR=intel ;;
        AuthenticAMD) DET_CPU_VENDOR=amd ;;
    esac
    [ "$DET_ARCH" = aarch64 ] && DET_CPU_VENDOR=arm
    DET_BATTERY=0; local ps
    for ps in /sys/class/power_supply/*; do
        [ "$(cat "$ps/type" 2>/dev/null)" = Battery ] && [ "$(cat "$ps/scope" 2>/dev/null)" != Device ] && DET_BATTERY=1
    done
    DET_BACKLIGHT=0; compgen -G '/sys/class/backlight/*' >/dev/null && DET_BACKLIGHT=1
    DET_TOUCHPAD=0
    grep -qiE '^N: Name=.*(touchpad|trackpad|glidepoint)' /proc/bus/input/devices 2>/dev/null && DET_TOUCHPAD=1
    DET_TOUCHSCREEN=0
    grep -iE '^N: Name=.*(touchscreen|touch screen|wacom|elan.*touch)' /proc/bus/input/devices 2>/dev/null \
        | grep -qviE 'touchpad|trackpad|mouse|pen' && DET_TOUCHSCREEN=1
    # Fingerprint readers: the USB vendors that make them (Goodix, Validity/
    # Synaptics, Elan's MoC, FPC, EgisTec, Upek/AuthenTec).
    DET_FINGERPRINT=0
    local v
    for v in /sys/bus/usb/devices/*/idVendor; do
        case "$(cat "$v" 2>/dev/null)" in 27c6|138a|06cb|10a5|1c7a|147e|08ff|04f3)
            # 06cb/04f3 also make touchpads: count them only with the right product class.
            case "$(cat "$v" 2>/dev/null)" in
                06cb|04f3) grep -qiE 'fingerprint|fprint' "${v%/idVendor}/product" 2>/dev/null || [ "$(cat "${v%/idVendor}/bDeviceClass" 2>/dev/null)" = ff ] && DET_FINGERPRINT=1 ;;
                *) DET_FINGERPRINT=1 ;;
            esac ;;
        esac
    done
    DET_ALS=0   # ambient light sensor / accelerometer (convertibles)
    compgen -G '/sys/bus/iio/devices/iio:device*' >/dev/null && DET_ALS=1
    DET_WIFI=0; compgen -G '/sys/class/net/*/wireless' >/dev/null && DET_WIFI=1
    DET_BLUETOOTH_HW=0; compgen -G '/sys/class/bluetooth/hci*' >/dev/null && DET_BLUETOOTH_HW=1
    # Hybrid graphics: an integrated GPU plus a discrete one (Optimus, PRIME).
    DET_HYBRID=0
    local n_gpu; n_gpu="$(wc -w <<< "$DET_GPU_VENDORS")"
    [ "${n_gpu:-0}" -ge 2 ] && DET_HYBRID=1
    DET_HW_FEATURES=""
    [ "$DET_BATTERY" -eq 1 ] && DET_HW_FEATURES+=" battery"
    [ "$DET_BACKLIGHT" -eq 1 ] && DET_HW_FEATURES+=" backlight"
    [ "$DET_TOUCHPAD" -eq 1 ] && DET_HW_FEATURES+=" touchpad"
    [ "$DET_TOUCHSCREEN" -eq 1 ] && DET_HW_FEATURES+=" touchscreen"
    [ "$DET_FINGERPRINT" -eq 1 ] && DET_HW_FEATURES+=" fingerprint"
    [ "$DET_ALS" -eq 1 ] && DET_HW_FEATURES+=" sensors"
    [ "$DET_WIFI" -eq 1 ] && DET_HW_FEATURES+=" wifi"
    [ "$DET_BLUETOOTH_HW" -eq 1 ] && DET_HW_FEATURES+=" bluetooth"
    [ "$DET_HYBRID" -eq 1 ] && DET_HW_FEATURES+=" hybrid-graphics"
    DET_HW_FEATURES="${DET_HW_FEATURES# }"
    return 0
}

detect_summary() {
    local g
    printf '%-14s %s\n' "System" "$DET_OS ($DET_ARCH)" "Kernel" "$DET_KERNEL" "CPU" "$DET_CPU" "Memory" "$DET_RAM"
    printf '%-14s %s\n' "Machine" "$DET_CHASSIS${DET_VENDOR:+ — $DET_VENDOR}${DET_MODEL:+ $DET_MODEL}"
    printf '%-14s %s\n' "Hardware" "${DET_HW_FEATURES:-nothing special detected}"
    for g in "${DET_GPUS[@]}"; do printf '%-14s %s\n' "GPU" "$g"; done
    printf '%-14s %s\n' "Display" "$DET_RES" "Desktop" "$DET_DESKTOP" "Hyprland" "$DET_HYPRLAND" \
        "Waybar" "$DET_WAYBAR" "Quickshell" "$DET_QUICKSHELL" "Login manager" "$DET_DM" "Disk" "$DET_DISK"
}

detect_gpu_packages() {
    case "$DET_GPU_VENDORS" in
        *nvidia*) if [ "$DET_NVIDIA_DRIVER" -eq 1 ]; then echo "?egl-wayland"; echo "?libva-nvidia-driver|nvidia-vaapi-driver"; fi ;;
    esac
    case "$DET_GPU_VENDORS" in *amd*|*intel*) echo "?mesa-vulkan-drivers"; echo "?mesa-va-drivers|mesa-va-drivers-freeworld" ;; esac
    case "$DET_GPU_VENDORS" in *intel*) echo "?intel-media-driver|libva-intel-media-driver" ;; esac
    return 0
}

# detect_hw_packages: optional helpers for the hardware this machine has
# (only what is actually present; all optional, never a driver).
detect_hw_packages() {
    [ "${DET_BACKLIGHT:-0}" -eq 1 ] && echo "brightnessctl"
    [ "${DET_BATTERY:-0}" -eq 1 ] && { echo "upower"; echo "?acpi"; echo "?powertop"; }
    [ "${DET_TOUCHPAD:-0}" -eq 1 ] && echo "?libinput-utils"
    [ "${DET_FINGERPRINT:-0}" -eq 1 ] && { echo "?fprintd"; echo "?fprintd-pam"; }
    [ "${DET_ALS:-0}" -eq 1 ] && echo "?iio-sensor-proxy"
    [ "${DET_LAPTOP:-0}" -eq 1 ] && [ "${DET_CPU_VENDOR:-}" = intel ] && echo "?thermald"
    [ "${DET_HYBRID:-0}" -eq 1 ] && echo "?switcheroo-control"
    case "$DET_GPU_VENDORS" in *nvidia*|*amd*) echo "?nvtop" ;; esac
    return 0
}
