# AetherOS Dotfiles — make targets (thin wrappers around install.sh and scripts/)
#
#   make            same as `make all`
#   make all        install EVERYTHING: every component, complete package set, COPRs,
#                   zshrc replaced (yours moved aside), no questions (sudo asks once)
#   make install    recommended install, no questions (install.sh --auto)
#   make check      read-only preflight
#   make dry-run    show what `make all` would do; changes nothing
#   make configs    link configs only, no packages
#   make menu       the onboarding installer (menus, component picker)
#   make status     which components miss required packages (read-only)
#   make repair     install the missing required packages of your components
#   make update | doctor | uninstall | rollback | restore | test | fonts | shaders

SHELL      := /usr/bin/bash
INSTALL    := ./install.sh
ALL_FLAGS  := --auto --preset all --mode complete --yes --enable-copr --with-zshrc --no-tui

.DEFAULT_GOAL := all
.PHONY: all install check dry-run configs update doctor uninstall rollback restore \
        test fonts shaders components help menu status repair

all:
	$(INSTALL) --install $(ALL_FLAGS)

install:
	$(INSTALL) --install --auto --no-tui

check:
	$(INSTALL) --check

menu:
	$(INSTALL)

status:
	$(INSTALL) --status

repair:
	$(INSTALL) --repair --yes --enable-copr

dry-run:
	$(INSTALL) --dry-run $(ALL_FLAGS)

configs:
	$(INSTALL) --install --preset all --no-packages --no-tui

update:
	$(INSTALL) --update

doctor:
	./scripts/doctor.sh

uninstall:
	$(INSTALL) --uninstall

rollback:
	$(INSTALL) --rollback

restore:
	$(INSTALL) --restore

test:
	./tests/run-all.sh

fonts:
	./scripts/install-fonts.sh

shaders:
	./scripts/build-shaders.sh

components:
	$(INSTALL) --list-components

help:
	@sed -n '1,15p' Makefile
