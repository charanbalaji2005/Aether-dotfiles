"""AetherOS Control Centre panel (classic interface) — Super+A or the bar's 󰒓 button.

GNOME-style quick settings in the top-right corner: battery, clock and system
buttons, full-width brightness and volume sliders, pill toggles that show their
state, the media card and a row of actions, built from the controls chosen in
Settings → Control Centre. On Hyprland it is a layer-shell surface (namespace
"aether-control") so the compositor blurs what is behind it; without
gtk-layer-shell it falls back to a floating window. States are read from the
system when the panel opens and every two seconds while it is visible.
Escape or clicking elsewhere closes it.
"""

from __future__ import annotations

import datetime
import os
import sys
import threading

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

from aether import classic_colors as cc  # noqa: E402
from aether import controls as ctl  # noqa: E402
from aether.popup import PopupWindow  # noqa: E402


CSS = """
* { font-family: "Inter", "Cantarell", "Noto Sans", sans-serif; }
.cc-window, .cc-window > * { background-color: transparent; }
/* GNOME-style quick settings: one frosted sheet, pill toggles, slim sliders. */
.cc-root { background-color: alpha(%(background)s, %(glass)s); border: 1px solid alpha(white, 0.10);
           border-radius: 28px; padding: 16px; }
.cc-glyph { font-family: "JetBrainsMono Nerd Font"; }

/* Header: battery chip on the left, round system buttons on the right. */
.cc-chip { background-color: alpha(white, 0.08); border-radius: 99px; padding: 6px 12px;
           font-size: 12px; font-weight: 700; color: white; }
.cc-hbtn { font-family: "JetBrainsMono Nerd Font"; font-size: 16px; color: white; min-width: 38px; min-height: 38px;
           border-radius: 99px; background-color: alpha(white, 0.08); }
.cc-hbtn:hover, .cc-hbtn.hover { background-color: alpha(white, 0.18); }
.cc-hbtn.danger { background-color: alpha(%(urgent)s, 0.85); color: white; }

/* Sliders: icon, a slim bar with a knob, the value. */
.cc-sicon { font-family: "JetBrainsMono Nerd Font"; font-size: 17px; color: white; min-width: 38px; min-height: 38px;
            border-radius: 99px; background-color: alpha(white, 0.08); }
.cc-pct { font-size: 11px; font-weight: 700; color: alpha(white, 0.7); min-width: 34px; }

/* Toggles: two columns of pills; on = the accent colour. */
.cc-pill { background-color: alpha(white, 0.10); border-radius: 99px; padding: 0 14px 0 6px; min-height: 52px; }
.cc-pill:hover { background-color: alpha(white, 0.16); }
.cc-pill .cc-picon { font-family: "JetBrainsMono Nerd Font"; font-size: 17px; color: white; min-width: 40px; min-height: 40px;
                     border-radius: 99px; }
.cc-pill .cc-name { font-size: 12px; font-weight: 700; color: white; }
.cc-pill .cc-sub { font-size: 11px; color: alpha(white, 0.65); }
.cc-pill.on { background-color: %(accent)s; }
.cc-pill.on:hover { background-color: shade(%(accent)s, 1.08); }
.cc-pill.on .cc-picon, .cc-pill.on .cc-name { color: %(on_accent)s; }
.cc-pill.on .cc-sub { color: alpha(%(on_accent)s, 0.75); }
.cc-pill.disabled { opacity: 0.4; }

/* Media card. */
.cc-card { background-color: alpha(white, 0.08); border-radius: 22px; padding: 10px 12px; }
.cc-art { border-radius: 14px; }
.cc-artph { font-family: "JetBrainsMono Nerd Font"; font-size: 22px; color: white; min-width: 52px; min-height: 52px;
            border-radius: 14px; background-color: alpha(white, 0.10); }
.cc-media { font-weight: 800; font-size: 13px; color: white; }
.cc-sub { font-size: 11px; color: alpha(white, 0.65); }
.cc-ctrl { font-family: "JetBrainsMono Nerd Font"; font-size: 18px; color: white; min-width: 34px; min-height: 34px;
           border-radius: 99px; }
.cc-ctrl:hover { background-color: alpha(white, 0.14); }
.cc-ctrl.main { background-color: white; color: %(background)s; }
.cc-card.disabled { opacity: 0.4; }

/* Actions: a row of round buttons with labels. */
.cc-act { font-family: "JetBrainsMono Nerd Font"; font-size: 18px; color: white; min-width: 50px; min-height: 50px;
          border-radius: 99px; background-color: alpha(white, 0.10); }
.cc-act:hover, .cc-act.hover { background-color: alpha(white, 0.18); }
.cc-actname { font-size: 10px; color: alpha(white, 0.7); }
.cc-act.disabled { opacity: 0.4; }

.cc-sep { background-color: alpha(white, 0.08); min-height: 1px; }
.cc-msg { font-size: 11px; color: alpha(white, 0.75); }
"""

CELL = 76          # kept for callers: the panel is 5 cells wide


class HFill(Gtk.DrawingArea):
    """A GNOME-style slider: slim rounded track, accent fill, white knob.

    Drawn with cairo so no toolkit theme can restyle it. Click or drag to set;
    `on_set(value)` runs on release (and on each scroll step)."""

    KNOB = 9.0

    def __init__(self, on_set, accent: Gdk.RGBA | None, enabled: bool = True) -> None:
        super().__init__()
        self.value = 0.0
        self.on_set = on_set
        self.enabled = enabled
        self.accent = accent
        self.dragging = False
        self.set_size_request(-1, 30)
        self.set_hexpand(True)
        self.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.BUTTON_RELEASE_MASK
                        | Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.SCROLL_MASK)
        self.connect("draw", self.on_draw)
        self.connect("button-press-event", self.on_press)
        self.connect("motion-notify-event", self.on_motion)
        self.connect("button-release-event", self.on_release)
        self.connect("scroll-event", self.on_scroll)
        self.changed = None        # called while dragging (updates the % label)

    def set_value(self, v: float) -> None:
        if not self.dragging:
            self.value = max(0.0, min(100.0, v))
            self.queue_draw()

    def _from_x(self, x: float) -> float:
        w = max(1.0, self.get_allocated_width() - 2 * self.KNOB)
        return max(0.0, min(100.0, 100.0 * (x - self.KNOB) / w))

    def _moved(self, v: float) -> None:
        self.value = v
        self.queue_draw()
        if self.changed:
            self.changed(v)

    def on_press(self, _w, e) -> bool:
        if self.enabled:
            self.dragging = True
            self._moved(self._from_x(e.x))
        return True

    def on_motion(self, _w, e) -> bool:
        if self.dragging:
            self._moved(self._from_x(e.x))
        return True

    def on_release(self, _w, _e) -> bool:
        if self.dragging:
            self.dragging = False
            self.on_set(self.value)
        return True

    def on_scroll(self, _w, e) -> bool:
        if self.enabled and e.direction in (Gdk.ScrollDirection.UP, Gdk.ScrollDirection.DOWN,
                                            Gdk.ScrollDirection.RIGHT, Gdk.ScrollDirection.LEFT):
            up = e.direction in (Gdk.ScrollDirection.UP, Gdk.ScrollDirection.RIGHT)
            self._moved(max(0.0, min(100.0, self.value + (5 if up else -5))))
            self.on_set(self.value)
        return True

    def on_draw(self, _w, cr) -> bool:
        import math
        w, h = self.get_allocated_width(), self.get_allocated_height()
        k = self.KNOB
        th = 6.0
        x0, x1 = k, w - k
        cr.set_line_cap(1)          # round
        cr.set_line_width(th)
        cr.set_source_rgba(1, 1, 1, 0.16)
        cr.move_to(x0, h / 2)
        cr.line_to(x1, h / 2)
        cr.stroke()
        xv = x0 + (x1 - x0) * self.value / 100.0
        a = self.accent
        if self.enabled and a is not None:
            cr.set_source_rgba(a.red, a.green, a.blue, 1)
        else:
            cr.set_source_rgba(1, 1, 1, 0.35)
        if xv > x0:
            cr.move_to(x0, h / 2)
            cr.line_to(xv, h / 2)
            cr.stroke()
        cr.arc(xv, h / 2, k, 0, 2 * math.pi)
        cr.set_source_rgba(1, 1, 1, 1 if self.enabled else 0.5)
        cr.fill()
        return False


def load_css(glass: float = 0.72) -> None:
    pal = dict(cc.current_palette())
    pal["glass"] = "%.2f" % glass
    prov = Gtk.CssProvider()
    prov.load_from_data((CSS % pal).encode())
    Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1)


def accent_rgba() -> Gdk.RGBA:
    r = Gdk.RGBA()
    r.parse(dict(cc.current_palette()).get("accent", "#7f9cf5"))
    return r


def glass_alpha() -> float:
    lvl = cc.read_state().get("glass", "acrylic")
    # The panel is mostly see-through (the compositor blurs behind it); this is its tint.
    return {"off": 0.92, "subtle": 0.62, "acrylic": 0.48, "deep": 0.34}.get(lvl, 0.48)


def battery() -> tuple[str, str]:
    """(glyph, "31%") of the first battery, or ("", "") on a desktop."""
    base = "/sys/class/power_supply"
    for b in sorted(os.listdir(base)) if os.path.isdir(base) else []:
        cap = os.path.join(base, b, "capacity")
        if b.startswith("BAT") and os.path.isfile(cap):
            try:
                pct = int(open(cap).read().strip())
                status = open(os.path.join(base, b, "status")).read().strip()
            except (OSError, ValueError):
                continue
            if status == "Charging":
                g = "󰂄"
            else:
                g = "󰁺󰁻󰁼󰁽󰁾󰁿󰂀󰂁󰂂󰁹"[min(9, pct // 10)]
            return g, "%d%%" % pct
    return "", ""


class Panel(Gtk.Box):
    """Quick settings. Also used, non-interactively, as the Settings preview.

    The controls chosen in Settings → Control Centre are grouped by kind,
    each group keeping the chosen order: sliders, toggles (a cluster card
    contributes its members), the media card, then the action buttons."""

    def __init__(self, ids: list[str] | None = None, interactive: bool = True, on_message=None, cell: int = CELL) -> None:
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=14)
        self.get_style_context().add_class("cc-root")
        self.interactive = interactive
        self.on_message = on_message or (lambda _t: None)
        self.ids = ids if ids is not None else ctl.load_layout()
        self.cell = cell
        self.set_size_request(cell * 5, -1)
        self.widgets: dict[str, dict] = {}
        self.accent = accent_rgba()
        self.build()

    # ── building ──────────────────────────────────────────────────────
    def build(self) -> None:
        for ch in self.get_children():
            self.remove(ch)
        self.widgets = {}
        sliders, toggles, media, actions = [], [], [], []
        for cid in self.ids:
            c = ctl.CONTROLS[cid]
            if c.kind == "cluster":
                self.widgets[cid] = {"box": None, "control": c}
                toggles += [ctl.CONTROLS[m] for m in c.members if m not in self.ids]
            elif c.kind == "slider":
                sliders.append(c)
            elif c.kind == "toggle":
                toggles.append(c)
            elif c.kind == "media":
                media.append(c)
            else:
                actions.append(c)
        seen: set[str] = set()
        toggles = [t for t in toggles if not (t.cid in seen or seen.add(t.cid))]

        self.pack_start(self.header(), False, False, 0)
        if sliders:
            sb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
            for c in sliders:
                sb.pack_start(self.slider(c), False, False, 0)
            self.pack_start(sb, False, False, 0)
        if toggles:
            g = Gtk.Grid(column_spacing=10, row_spacing=10, column_homogeneous=True)
            for i, c in enumerate(toggles):
                g.attach(self.pill(c), i % 2, i // 2, 1, 1)
            self.pack_start(g, False, False, 0)
        for c in media:
            self.pack_start(self.media(c), False, False, 0)
        if actions:
            sep = Gtk.Box()
            sep.get_style_context().add_class("cc-sep")
            self.pack_start(sep, False, False, 0)
            per_row = 5
            for start in range(0, len(actions), per_row):
                row = Gtk.Box(spacing=0, homogeneous=True)
                for c in actions[start:start + per_row]:
                    row.pack_start(self.action(c), True, True, 0)
                for _ in range(per_row - len(actions[start:start + per_row])):
                    row.pack_start(Gtk.Box(), True, True, 0)
                self.pack_start(row, False, False, 0)
        self.msg = Gtk.Label(label="", xalign=0, wrap=True)
        self.msg.get_style_context().add_class("cc-msg")
        self.pack_start(self.msg, False, False, 0)
        self.msg.set_no_show_all(True)     # only shown when an action fails
        self.show_all()

    def _label(self, text: str, cls: str, xalign: float = 0.5, **kw) -> Gtk.Label:
        lab = Gtk.Label(label=text, xalign=xalign, **kw)
        for c in cls.split():
            lab.get_style_context().add_class(c)
        return lab

    def _press(self, widget: Gtk.Widget, cb, tooltip: str = "", enabled: bool = True) -> Gtk.EventBox:
        """A themeless button: an event box (toolkit themes can't add chrome)."""
        ev = Gtk.EventBox()
        ev.add(widget)
        if tooltip:
            ev.set_tooltip_text(tooltip)
        if enabled:
            ev.connect("button-release-event", lambda *_a: cb())
            ev.connect("enter-notify-event", lambda *_a: widget.get_style_context().add_class("hover"))
            ev.connect("leave-notify-event", lambda *_a: widget.get_style_context().remove_class("hover"))
        return ev

    def _close(self) -> None:
        top = self.get_toplevel()
        if hasattr(top, "dismiss"):
            top.dismiss()
        elif isinstance(top, Gtk.Window):
            top.close()

    def header(self) -> Gtk.Box:
        top = Gtk.Box(spacing=8)
        g, pct = battery()
        self.battery = self._label(("%s  %s" % (g, pct)) if pct else datetime.datetime.now().strftime("%a %d %b"),
                                   "cc-chip cc-glyph")
        top.pack_start(self.battery, False, False, 0)
        self.clock = self._label(datetime.datetime.now().strftime("%H:%M"), "cc-chip")
        top.pack_start(self.clock, False, False, 0)
        on = self.interactive
        for glyph, tip, cb, extra in (
                ("󰐥", "Power menu", lambda: (ctl.spawn("aether-powermenu"), self._close()), "danger"),
                ("󰌾", "Lock screen", lambda: (ctl.spawn("aether-lock"), self._close()), "nolock"),
                ("󰒓", "Settings", lambda: (ctl.spawn("aether-settings"), self._close()), ""),
                ("󰏫", "Edit controls", lambda: (ctl.spawn("aether-settings", "controls"), self._close()), "")):
            if extra == "nolock":
                if "lock" in self.ids:      # already in the action row
                    continue
                extra = ""
            b = self._label(glyph, "cc-hbtn " + extra)
            top.pack_end(self._press(b, cb, tip, on), False, False, 0)
        return top

    def slider(self, c: ctl.Control) -> Gtk.Box:
        row = Gtk.Box(spacing=10)
        icon = self._label(c.glyph, "cc-sicon")
        row.pack_start(icon, False, False, 0)
        enabled = self.interactive and c.available()
        bar = HFill(lambda v, c=c: self.run(c, v), self.accent, enabled=enabled)
        pct = self._label("", "cc-pct", xalign=1)
        bar.changed = lambda v, pct=pct: pct.set_text("%d%%" % round(v))
        row.pack_start(bar, True, True, 0)
        row.pack_start(pct, False, False, 0)
        row.set_tooltip_text(c.name if c.available() else "%s — needs %s" % (c.name, ", ".join(c.needs)))
        if not c.available():
            row.set_opacity(0.45)
        self.widgets[c.cid] = {"box": None, "control": c, "scale": bar, "pct": pct}
        return row

    def pill(self, c: ctl.Control) -> Gtk.EventBox:
        box = Gtk.Box(spacing=8)
        box.get_style_context().add_class("cc-pill")
        if not c.available():
            box.get_style_context().add_class("disabled")
        icon = self._label(c.glyph, "cc-picon")
        box.pack_start(icon, False, False, 0)
        tv = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, valign=Gtk.Align.CENTER)
        tv.pack_start(self._label(c.name, "cc-name", xalign=0, ellipsize=3), False, False, 0)
        sub = self._label("Not installed" if not c.available() else "", "cc-sub", xalign=0, ellipsize=3)
        tv.pack_start(sub, False, False, 0)
        box.pack_start(tv, True, True, 0)
        self.widgets[c.cid] = {"box": box, "control": c, "pill": box, "sub": sub}
        tip = c.name if c.available() else "%s — needs %s" % (c.name, ", ".join(c.needs))
        return self._press(box, lambda c=c: self.run(c), tip, self.interactive and c.available())

    def media(self, c: ctl.Control) -> Gtk.Box:
        card = Gtk.Box(spacing=12)
        card.get_style_context().add_class("cc-card")
        if not c.available():
            card.get_style_context().add_class("disabled")
        art = Gtk.Image()
        art.get_style_context().add_class("cc-art")
        ph = self._label(c.glyph, "cc-artph")
        card.pack_start(ph, False, False, 0)
        card.pack_start(art, False, False, 0)
        tv = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, valign=Gtk.Align.CENTER)
        title = self._label("Nothing playing", "cc-media", xalign=0, ellipsize=3, max_width_chars=16)
        artist = self._label("", "cc-sub", xalign=0, ellipsize=3, max_width_chars=18)
        tv.pack_start(title, False, False, 0)
        tv.pack_start(artist, False, False, 0)
        card.pack_start(tv, True, True, 0)
        en = self.interactive and c.available()
        play = None
        for g, what in (("󰒮", "previous"), ("󰐊", "play-pause"), ("󰒭", "next")):
            lab = self._label(g, "cc-ctrl" + (" main" if what == "play-pause" else ""))
            lab.set_valign(Gtk.Align.CENTER)
            if what == "play-pause":
                play = lab
            card.pack_start(self._press(lab, lambda w=what, c=c: self.run(c, w), "", en), False, False, 0)
        self.widgets[c.cid] = {"box": card, "control": c, "title": title, "sub": artist, "play": play,
                               "art": art, "orb": ph}
        return card

    def action(self, c: ctl.Control) -> Gtk.Box:
        v = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=5)
        b = self._label(c.glyph, "cc-act")
        b.set_halign(Gtk.Align.CENTER)
        if not c.available():
            b.get_style_context().add_class("disabled")
        tip = c.name if c.available() else "%s — needs %s" % (c.name, ", ".join(c.needs))
        v.pack_start(self._press(b, lambda c=c: self.run(c), tip, self.interactive and c.available()), False, False, 0)
        short = {"record": "Record", "lock": "Lock", "mixer": "Mixer", "notifications": "Alerts"}.get(c.cid, c.name.split()[0])
        v.pack_start(self._label(short, "cc-actname", ellipsize=3), False, False, 0)
        self.widgets[c.cid] = {"box": None, "control": c}
        return v

    # ── state ─────────────────────────────────────────────────────────
    def refresh(self) -> bool:
        def one(c: ctl.Control) -> dict:
            try:
                return c.state() if c.available() else {"disabled": True, "label": "Not installed"}
            except Exception:  # one broken control must not blank the others
                return {"disabled": True, "label": "Unavailable"}

        def work() -> None:
            # Every control's state at once: the panel waits for the slowest
            # one, not for the sum of them all.
            from concurrent.futures import ThreadPoolExecutor
            items = [(cid, p["control"]) for cid, p in list(self.widgets.items())
                     if p["control"].kind not in ("cluster", "button")]
            with ThreadPoolExecutor(max_workers=max(1, len(items))) as pool:
                results = list(pool.map(lambda it: one(it[1]), items))
            GLib.idle_add(self.apply_states, {cid: st for (cid, _), st in zip(items, results)})
        threading.Thread(target=work, daemon=True).start()
        now = datetime.datetime.now()
        self.clock.set_text(now.strftime("%H:%M"))
        g, pct = battery()
        if pct:
            self.battery.set_text("%s  %s" % (g, pct))
        return True

    def apply_states(self, states: dict) -> bool:
        for cid, st in states.items():
            p = self.widgets.get(cid)
            if not p:
                continue
            c = p["control"]
            if "pill" in p:
                ctx = p["pill"].get_style_context()
                (ctx.add_class if st.get("on") else ctx.remove_class)("on")
                (ctx.add_class if st.get("disabled") else ctx.remove_class)("disabled")
                p["sub"].set_text(st.get("label", ""))
            elif "scale" in p:
                if "value" in st:
                    p["scale"].set_value(st["value"])
                    p["pct"].set_text("Muted" if st.get("muted") else "%d%%" % st["value"])
                p["scale"].set_tooltip_text("%s: %s" % (c.name, st.get("label") or p["pct"].get_text()))
            elif "title" in p:
                p["title"].set_text(st.get("title") or st.get("label") or "Nothing playing")
                p["sub"].set_text(st.get("artist", ""))
                if p.get("play") is not None:
                    p["play"].set_label("󰏤" if st.get("playing") else "󰐊")
                self._set_art(p, st.get("art", ""))
        return False

    def _set_art(self, p: dict, url: str) -> None:
        path = url[7:] if url.startswith("file://") else ""
        if path:
            from urllib.parse import unquote
            path = unquote(path)
        if path and os.path.isfile(path):
            try:
                from gi.repository import GdkPixbuf
                p["art"].set_from_pixbuf(GdkPixbuf.Pixbuf.new_from_file_at_scale(path, 52, 52, True))
                p["art"].show()
                p["orb"].hide()
                return
            except GLib.Error:
                pass
        p["art"].hide()
        p["orb"].show()

    def run(self, c: ctl.Control, *args) -> None:
        # Answer the click at once: flip a toggle's look now, the real state
        # arrives with the refresh after the action.
        p = self.widgets.get(c.cid) or {}
        if c.kind == "toggle" and "pill" in p:
            ctx = p["pill"].get_style_context()
            (ctx.remove_class if ctx.has_class("on") else ctx.add_class)("on")

        def work() -> None:
            rc, out = c.act(*args)
            text = "" if rc == 0 else "%s: %s" % (c.name, (out.splitlines() or ["failed"])[-1][:80])
            GLib.idle_add(lambda: (self.msg.set_text(text), self.msg.set_visible(bool(text)), False)[-1])
            GLib.timeout_add(150, self.refresh)
        threading.Thread(target=work, daemon=True).start()


class Window(PopupWindow):
    """Top-right under the bar; any click outside it closes it (animated)."""

    def __init__(self) -> None:
        load_css(glass_alpha())
        self.panel_widget = Panel()
        super().__init__("Control Centre", "aether-control", self.panel_widget, "cc-window",
                         edge="top", align="end", margin=10, side=10)
        self.panel_widget.refresh()
        GLib.timeout_add_seconds(2, self._refresh)

    def _refresh(self) -> bool:
        if self._closing:
            return False
        return self.panel_widget.refresh()


def main(argv: list[str] | None = None) -> int:
    if (argv or sys.argv[1:])[:1] in (["-h"], ["--help"]):
        print(__doc__.strip())
        return 0
    w = Window()
    w.connect("destroy", Gtk.main_quit)
    w.show_all()
    Gtk.main()
    return 0
