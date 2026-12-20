# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Neelampalli Charan Balaji
#
# install-scripts/terminals.sh — extra terminal emulators. Kitty (the
# "terminal" component) stays the default; aether-terminal and
# Settings → Terminal can pick any of these.
# Sourced by install.sh (see functions/components.sh for the contract).

comp_terminals_validate() {
    v_need terminals foot foot
    v_need terminals alacritty alacritty
    local t found=""
    for t in wezterm ghostty ptyxis gnome-terminal; do command -v "$t" >/dev/null 2>&1 && found+=" $t"; done
    if [ -n "$found" ]; then v_pass terminals "also installed:$found"; fi
    return 0
}
