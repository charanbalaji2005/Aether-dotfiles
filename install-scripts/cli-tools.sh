# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Neelampalli Charan Balaji
#
# install-scripts/cli-tools.sh — command-line modules (btop, ripgrep, fd,
# neovim, archives…). Packages only: nothing is linked.
# Sourced by install.sh (see functions/components.sh for the contract).

comp_cli_tools_validate() {
    local pair cmd pkg
    for pair in btop:btop htop:htop rg:ripgrep fd:fd-find fzf:fzf zoxide:zoxide nvim:neovim \
                git:git curl:curl wget:wget2-wget unzip:unzip zip:zip tree:tree jq:jq lsusb:usbutils; do
        cmd="${pair%%:*}"; pkg="${pair#*:}"
        v_need cli-tools "$cmd" "$pkg"
    done
    return 0
}
