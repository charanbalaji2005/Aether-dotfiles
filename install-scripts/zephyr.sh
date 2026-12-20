# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Neelampalli Charan Balaji
#
# install-scripts/zephyr.sh — Zephyr Terminal (formerly Meridian Shell):
# zephyr-terminal (Qt 6 terminal), zephyr (toolkit) and zephyr-shell.
# Built from its source repository at a pinned, tested commit and installed
# to ~/.local as your user (no root). Building from source is never implied
# by --yes: it needs --auto, a yes in the onboarding, or a yes here.
# Sourced by install.sh (see functions/components.sh for the contract).

ZEPHYR_REPO="https://github.com/charanbalaji2005/Meridian-Shell"
ZEPHYR_COMMIT="fc567a9e95d31bc237c185a146e987e6350c284f"   # v2.6.0, 2026-11-23
ZEPHYR_VERSION="2.6.0"

zephyr_installed_version() {
    command -v zephyr-terminal >/dev/null 2>&1 || return 0
    zephyr-terminal --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1
}

comp_zephyr_install() {
    local have; have="$(zephyr_installed_version)"
    if [ -n "$have" ] && [ "$(printf '%s\n%s\n' "$ZEPHYR_VERSION" "$have" | sort -V | head -n1)" = "$ZEPHYR_VERSION" ]; then
        ok "Zephyr Terminal $have already installed ($(command -v zephyr-terminal))"
        return 0
    fi
    if [ "$DRY" -eq 1 ]; then
        info "would build Zephyr Terminal $ZEPHYR_VERSION from $ZEPHYR_REPO @ ${ZEPHYR_COMMIT:0:7} into ~/.local"
        return 0
    fi
    local tool
    for tool in git cmake ninja g++; do
        command -v "$tool" >/dev/null 2>&1 || { warn "Zephyr Terminal not built: $tool is missing (package step skipped?) — re-run with packages, or ./install.sh --repair"; return 0; }
    done
    if [ "${BUILD_ZEPHYR:-0}" -ne 1 ] && [ "${AUTO:-0}" -ne 1 ] \
        && ! confirm_explicit "Build Zephyr Terminal $ZEPHYR_VERSION from source ($ZEPHYR_REPO) into ~/.local?"; then
        info "Zephyr Terminal skipped (build later: ./install.sh --install --components zephyr)"
        return 0
    fi
    local src
    src="$(mktemp -d)"
    # shellcheck disable=SC2064 # expand now: src is local
    trap "rm -rf '$src'" RETURN
    git -C "$src" init -q
    git -C "$src" remote add origin "$ZEPHYR_REPO"
    with_pty git -C "$src" fetch --depth 1 --progress origin "$ZEPHYR_COMMIT"
    git -C "$src" checkout -q FETCH_HEAD
    echo "  Building Zephyr Terminal at commit $(git -C "$src" rev-parse --short HEAD) as your user…"
    cmake -S "$src" -B "$src/build" -GNinja -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$HOME/.local" -DZEPHYR_BUILD_GUI=ON -DZEPHYR_BUILD_TESTS=OFF
    cmake --build "$src/build" -j"$(nproc 2>/dev/null || echo 2)"
    cmake --install "$src/build"
    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q "$HOME/.local/share/applications" 2>/dev/null || true
    ok "Zephyr Terminal $ZEPHYR_VERSION installed to ~/.local/bin (zephyr-terminal, zephyr, zephyr-shell)"
    state_set "zephyr" "$ZEPHYR_COMMIT"
}

comp_zephyr_validate() {
    v_need zephyr zephyr-terminal "Zephyr Terminal (./install.sh --install --components zephyr)"
    v_need zephyr zephyr-shell "Zephyr Terminal"
    local have; have="$(zephyr_installed_version)"
    [ -n "$have" ] && v_pass zephyr "zephyr-terminal $have"
    return 0
}
