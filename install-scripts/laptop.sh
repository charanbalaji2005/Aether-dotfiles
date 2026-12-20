# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Neelampalli Charan Balaji
#
# install-scripts/laptop.sh — laptop support: battery, brightness, touchpad,
# power profiles, sensors, fingerprint. What gets installed follows the
# hardware that is actually there (functions/detect.sh detect_hw_packages).
# Sourced by install.sh (see functions/components.sh for the contract).

# A system service is enabled only with your yes (or --yes / --auto).
laptop__enable() {  # laptop__enable UNIT WHY
    systemctl cat "$1" >/dev/null 2>&1 || return 0
    systemctl is-enabled "$1" >/dev/null 2>&1 && { ok "$1 already enabled"; return 0; }
    if confirm "Enable $1 ($2)?"; then
        run sudo systemctl enable --now "$1" && ok "$1 enabled"
    else
        info "$1 left as is (enable later: sudo systemctl enable --now $1)"
    fi
}

comp_laptop_install() {
    info "Machine: ${DET_CHASSIS:-unknown}${DET_VENDOR:+ — $DET_VENDOR} ${DET_MODEL:-}"
    info "Hardware: ${DET_HW_FEATURES:-nothing special detected}"
    command -v systemctl >/dev/null 2>&1 || return 0
    # tuned-ppd and power-profiles-daemon conflict: enable whichever is installed.
    if rpm -q --quiet tuned-ppd 2>/dev/null; then laptop__enable tuned.service "power profiles"
    else laptop__enable power-profiles-daemon.service "battery saver / performance profiles"; fi
    [ "${DET_CPU_VENDOR:-}" = intel ] && laptop__enable thermald.service "Intel thermal management"
    [ "${DET_HYBRID:-0}" -eq 1 ] && laptop__enable switcheroo-control.service "run apps on the discrete GPU"
    if [ "${DET_FINGERPRINT:-0}" -eq 1 ] && command -v fprintd-enroll >/dev/null 2>&1; then
        info "Fingerprint reader found: enroll a finger with  fprintd-enroll"
        info "  and allow it for sudo/login with  sudo authselect enable-feature with-fingerprint"
    fi
    return 0
}

comp_laptop_validate() {
    v_need laptop upower upower
    v_need laptop brightnessctl brightnessctl
    if [ "${DET_BATTERY:-0}" -eq 1 ]; then
        local bat; bat="$(cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -n1)"
        v_pass laptop "battery found${bat:+ (${bat}%)}"
    else
        v_warn laptop "no battery found — is this a laptop? (the component is harmless on a desktop)"
    fi
    if [ "${DET_BACKLIGHT:-0}" -eq 1 ]; then v_pass laptop "screen backlight controllable"
    else v_warn laptop "no backlight device: brightness keys won't change the screen"; fi
    [ "${DET_TOUCHPAD:-0}" -eq 1 ] && v_pass laptop "touchpad found (gestures: ~/.config/hypr/compat.conf)"
    if command -v powerprofilesctl >/dev/null 2>&1; then v_pass laptop "power profiles available"
    else v_warn laptop "no power profiles (package: power-profiles-daemon or tuned-ppd)"; fi
    if [ "${DET_FINGERPRINT:-0}" -eq 1 ]; then
        if command -v fprintd-enroll >/dev/null 2>&1; then v_pass laptop "fingerprint reader: fprintd installed"
        else v_warn laptop "fingerprint reader found but fprintd is not installed (package: fprintd)"; fi
    fi
    return 0
}
