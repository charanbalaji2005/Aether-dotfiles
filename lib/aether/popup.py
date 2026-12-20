"""Bar popups (Date & Time, Control Centre): a panel that opens with a short
fade-and-slide and closes the same way on any click outside it, on Escape,
or when its launcher toggles it (SIGTERM from pkill).

On a layer-shell compositor the window is a transparent overlay covering the
whole output, bar included, with the panel placed inside it: a click anywhere
outside the panel (the bar too) lands on the overlay and closes it. Nothing
depends on keyboard focus, which a layer surface may never get. Elsewhere it
is an ordinary window that closes when it loses focus.

Fully transparent pixels stay unblurred (Hyprland: ignore_alpha 0 on these
namespaces), so only the panel itself is frosted.
"""

from __future__ import annotations

import json
import signal
import subprocess

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

try:
    gi.require_version("GtkLayerShell", "0.1")
    from gi.repository import GtkLayerShell  # noqa: E402
except (ValueError, ImportError):
    GtkLayerShell = None

OPEN_MS = 190
CLOSE_MS = 140
SLIDE_PX = 10


def reserved_edges() -> tuple[int, int, int, int]:
    """Space bars reserve on the focused output (left, top, right, bottom):
    the panel used to be placed below the bar, now it sits over the bar's
    output so it has to add that itself."""
    try:
        out = subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True, timeout=1).stdout
        for m in json.loads(out or "[]"):
            if m.get("focused"):
                r = m.get("reserved") or [0, 0, 0, 0]
                return int(r[0]), int(r[1]), int(r[2]), int(r[3])
    except (OSError, ValueError, subprocess.SubprocessError, TypeError, IndexError):
        pass
    return 0, 0, 0, 0


def ease_out(t: float) -> float:
    return 1 - (1 - t) ** 3


class PopupWindow(Gtk.Window):
    """`edge` is "top" or "bottom" (the bar the panel hangs from); `align`
    is "center" or "end" along it; `margin` is the gap from the bar and
    `side` the gap from the screen edge when aligned to the end."""

    def __init__(self, title: str, namespace: str, panel: Gtk.Widget, css_class: str,
                 edge: str = "top", align: str = "center", margin: int = 12, side: int = 12) -> None:
        super().__init__(title=title)
        self.set_wmclass(namespace, title)
        self.get_style_context().add_class(css_class)
        screen = self.get_screen()
        if screen.get_rgba_visual():
            self.set_visual(screen.get_rgba_visual())
        self.set_app_paintable(True)
        self.set_decorated(False)
        self.panel = panel
        self.edge = edge
        self._closing = False
        self._anim = None          # (start µs, duration ms, from, to, on_done)
        self._t = 0.0              # 0 hidden … 1 shown
        self.overlay = bool(GtkLayerShell and GtkLayerShell.is_supported())

        if self.overlay:
            GtkLayerShell.init_for_window(self)
            GtkLayerShell.set_namespace(self, namespace)
            GtkLayerShell.set_layer(self, GtkLayerShell.Layer.OVERLAY)
            for e in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.BOTTOM, GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
                GtkLayerShell.set_anchor(self, e, True)
            GtkLayerShell.set_exclusive_zone(self, -1)      # cover the bar too
            GtkLayerShell.set_keyboard_mode(self, GtkLayerShell.KeyboardMode.ON_DEMAND)
            left, top, right, bottom = reserved_edges()
            catcher = Gtk.EventBox()
            catcher.set_visible_window(False)
            catcher.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.TOUCH_MASK)
            catcher.connect("button-press-event", self._on_press)
            catcher.connect("touch-event", self._on_press)
            panel.set_halign(Gtk.Align.END if align == "end" else Gtk.Align.CENTER)
            panel.set_valign(Gtk.Align.END if edge == "bottom" else Gtk.Align.START)
            if align == "end":
                panel.set_margin_end(right + side)
            self._base = (bottom if edge == "bottom" else top) + margin
            catcher.add(panel)
            self.add(catcher)
        else:
            self._base = 0
            self.add(panel)
            self.connect("focus-out-event", lambda *_a: GLib.timeout_add(150, self._close_if_unfocused))

        self.connect("key-press-event", lambda _w, e: e.keyval == Gdk.KEY_Escape and self.dismiss())
        self.connect("delete-event", self._on_delete)
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, self._on_term)
        self._apply(0.0)
        self.connect("map", lambda *_a: self._animate(OPEN_MS, 0.0, 1.0, None))

    # ── closing ─────────────────────────────────────────────────────────
    def dismiss(self) -> bool:
        """Animate out, then destroy. Safe to call more than once."""
        if not self._closing:
            self._closing = True
            self._animate(CLOSE_MS, self._t, 0.0, self.destroy)
        return True

    def _on_press(self, _w, event) -> bool:
        if event.type in (Gdk.EventType.TOUCH_UPDATE, Gdk.EventType.TOUCH_END, Gdk.EventType.TOUCH_CANCEL):
            return False
        coords = event.get_root_coords()     # (x, y), or (ok, x, y) on older PyGObject
        if len(coords) == 3 and not coords[0]:
            return False
        rx, ry = coords[-2], coords[-1]
        if self.inside(rx, ry):
            return False           # inside the panel: let it through
        self.dismiss()
        return True

    def inside(self, rx: float, ry: float) -> bool:
        """Whether a point (root coordinates) is on the panel. Done by
        geometry, not by which widget got the event: labels and boxes have no
        input window of their own, so their clicks reach the catcher too."""
        win = self.panel.get_window()
        if win is None:
            return False
        a = self.panel.get_allocation()
        ox, oy = win.get_root_coords(a.x, a.y)
        return ox <= rx < ox + a.width and oy <= ry < oy + a.height

    def _on_delete(self, *_a) -> bool:
        self.dismiss()
        return True                # keep the window until the animation ends

    def _on_term(self) -> bool:
        self.dismiss()
        return False

    def _close_if_unfocused(self) -> bool:
        if not self.is_active():
            self.dismiss()
        return False

    # ── animation ───────────────────────────────────────────────────────
    def _apply(self, t: float) -> None:
        self._t = t
        self.panel.set_opacity(max(0.0, min(1.0, t)))
        if self.overlay:
            off = int(round(self._base - SLIDE_PX * (1 - t)))
            if self.edge == "bottom":
                self.panel.set_margin_bottom(off)
            else:
                self.panel.set_margin_top(off)

    def _animate(self, ms: int, a: float, b: float, done) -> None:
        if not self.get_mapped():          # nothing on screen to animate
            self._apply(b)
            if done:
                done()
            return
        first = self._anim is None
        self._anim = (None, ms, a, b, done)
        if first:
            self.add_tick_callback(self._tick)

    def _tick(self, _w, clock) -> bool:
        if self._anim is None:
            return GLib.SOURCE_REMOVE
        start, ms, a, b, done = self._anim
        now = clock.get_frame_time()
        if start is None:
            start = now
            self._anim = (start, ms, a, b, done)
        p = min(1.0, (now - start) / (ms * 1000.0))
        self._apply(a + (b - a) * ease_out(p))
        if p < 1.0:
            return GLib.SOURCE_CONTINUE
        self._anim = None
        if done:
            done()
        return GLib.SOURCE_REMOVE
