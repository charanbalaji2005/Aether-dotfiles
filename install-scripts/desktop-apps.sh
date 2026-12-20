# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Neelampalli Charan Balaji
#
# install-scripts/desktop-apps.sh — everyday desktop applications.
# Packages only: nothing is linked.
# Sourced by install.sh (see functions/components.sh for the contract).

# v_need_any COMPONENT "cmd:pkg cmd:pkg…": one of them is enough.
v_need_any() {
    local comp="$1" pair names=""
    for pair in $2; do
        command -v "${pair%%:*}" >/dev/null 2>&1 && { v_pass "$comp" "${pair%%:*} found"; return 0; }
        names+="${names:+ or }${pair#*:}"
    done
    v_fail "$comp" "not installed (package: $names)"
}

comp_desktop_apps_validate() {
    v_need desktop-apps firefox firefox
    v_need desktop-apps mpv mpv
    v_need_any desktop-apps "imv:imv loupe:loupe"
    v_need_any desktop-apps "papers:papers evince:evince"
    v_need desktop-apps gnome-calculator gnome-calculator
    v_need desktop-apps gnome-text-editor gnome-text-editor
    v_need_any desktop-apps "nautilus:nautilus thunar:Thunar"
    return 0
}
