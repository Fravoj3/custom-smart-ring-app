#!/usr/bin/env python3
"""
R11M Health — Fedora Linux Desktop Widgets (GTK3 + Cairo, Nothing-inspired matte UI).

Reads live/synced health state written by r11m_health at:
  $XDG_DATA_HOME/r11m_health/widget_state.json (default ~/.local/share/r11m_health/widget_state.json)

Usage:
  python3 scripts/r11m_desktop_widgets.py                  # All 4 widgets in a floating panel
  python3 scripts/r11m_desktop_widgets.py --widget rings   # Single widget: rings|heart|activity|sleep|all
  python3 scripts/r11m_desktop_widgets.py --waybar         # Print one-line JSON for Waybar
  python3 scripts/r11m_desktop_widgets.py --install-autostart  # Add autostart .desktop entry
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys
from pathlib import Path

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402


def state_file_path() -> Path:
    xdg = os.environ.get("XDG_DATA_HOME")
    base = Path(xdg) if xdg else Path.home() / ".local" / "share"
    return base / "r11m_health" / "widget_state.json"


def load_state() -> dict:
    p = state_file_path()
    if not p.exists():
        return {}
    try:
        return json.loads(p.read_text(encoding="utf-8"))
    except Exception:
        return {}


CSS = b"""
window, .r11m-root {
  background-color: transparent;
}
.r11m-card {
  background-color: #11141B;
  border: 1px solid #232936;
  border-radius: 16px;
  padding: 14px;
}
.r11m-mono {
  font-family: monospace;
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 1.2px;
  color: #64748B;
}
.r11m-mono-red { color: #FF3B30; }
.r11m-mono-teal { color: #2DD4BF; }
.r11m-mono-blue { color: #60A5FA; }
.r11m-mono-muted { color: #94A3B8; font-family: monospace; font-size: 10px; font-weight: 700; }
.r11m-hero {
  font-size: 26px;
  font-weight: 800;
  color: #F4F6FA;
}
.r11m-sub {
  font-size: 12px;
  color: #94A3B8;
}
.r11m-muted {
  font-size: 11px;
  color: #64748B;
}
.r11m-ring-move { font-size: 13px; font-weight: 700; color: #FB7185; }
.r11m-ring-steps { font-size: 13px; font-weight: 700; color: #2DD4BF; }
.r11m-ring-sleep { font-size: 13px; font-weight: 700; color: #60A5FA; }
"""


class RingsCanvas(Gtk.DrawingArea):
    def __init__(self) -> None:
        super().__init__()
        self.set_size_request(92, 92)
        self.move = 0.0
        self.steps = 0.0
        self.sleep = 0.0
        self.connect("draw", self._on_draw)

    def set_progress(self, move: float, steps: float, sleep: float) -> None:
        self.move = max(0.0, min(1.0, float(move)))
        self.steps = max(0.0, min(1.0, float(steps)))
        self.sleep = max(0.0, min(1.0, float(sleep)))
        self.queue_draw()

    def _on_draw(self, _widget: Gtk.Widget, cr) -> bool:
        w = self.get_allocated_width()
        h = self.get_allocated_height()
        size = min(w, h)
        cx, cy = w / 2.0, h / 2.0
        stroke = 7.5
        cr.set_line_width(stroke)
        cr.set_line_cap(1)  # CAIRO_LINE_CAP_ROUND

        specs = [
            (size * 0.41, (0.984, 0.443, 0.522), self.move),   # #FB7185
            (size * 0.29, (0.176, 0.831, 0.749), self.steps),  # #2DD4BF
            (size * 0.17, (0.376, 0.647, 0.980), self.sleep),  # #60A5FA
        ]

        for radius, (r, g, b), prog in specs:
            cr.set_source_rgb(0.137, 0.161, 0.212)  # #232936
            cr.arc(cx, cy, radius, 0, 2 * math.pi)
            cr.stroke()
            if prog > 0:
                cr.set_source_rgb(r, g, b)
                start = -math.pi / 2.0
                end = start + max(0.04, prog) * 2 * math.pi
                cr.arc(cx, cy, radius, start, end)
                cr.stroke()
        return False


class R11mWidgetWindow(Gtk.Window):
    def __init__(self, mode: str, keep_below: bool) -> None:
        super().__init__(title="R11M Widgets")
        self.mode = mode
        self.set_decorated(False)
        self.set_skip_taskbar_hint(True)
        self.set_app_paintable(True)
        if keep_below:
            self.set_keep_below(True)

        screen = self.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None:
            self.set_visual(visual)

        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        self.add_events(
            Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.KEY_PRESS_MASK
        )
        self.connect("button-press-event", self._on_button_press)
        self.connect("key-press-event", self._on_key_press)
        self.connect("destroy", Gtk.main_quit)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        root.get_style_context().add_class("r11m-root")
        root.set_margin_top(6)
        root.set_margin_bottom(6)
        root.set_margin_start(6)
        root.set_margin_end(6)
        self.add(root)

        self.labels: dict[str, Gtk.Label] = {}
        self.rings_canvas = RingsCanvas()

        if mode in ("all", "rings"):
            root.pack_start(self._build_rings_card(), False, False, 0)

        if mode == "all":
            grid = Gtk.Grid(column_spacing=10, row_spacing=10)
            grid.set_column_homogeneous(True)
            grid.attach(self._build_heart_card(), 0, 0, 1, 1)
            grid.attach(self._build_activity_card(), 1, 0, 1, 1)
            grid.attach(self._build_sleep_card(), 0, 1, 2, 1)
            root.pack_start(grid, False, False, 0)
        elif mode == "heart":
            root.pack_start(self._build_heart_card(), False, False, 0)
        elif mode == "activity":
            root.pack_start(self._build_activity_card(), False, False, 0)
        elif mode == "sleep":
            root.pack_start(self._build_sleep_card(), False, False, 0)

        self._refresh()
        GLib.timeout_add_seconds(5, self._on_timer)
        self.show_all()

    def _lbl(self, key: str, text: str, *classes: str) -> Gtk.Label:
        lbl = Gtk.Label(label=text, xalign=0.0)
        for c in classes:
            lbl.get_style_context().add_class(c)
        self.labels[key] = lbl
        return lbl

    def _card_box(self, spacing: int = 4) -> Gtk.Box:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=spacing)
        box.get_style_context().add_class("r11m-card")
        return box

    def _build_rings_card(self) -> Gtk.Widget:
        card = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        card.get_style_context().add_class("r11m-card")
        card.pack_start(self.rings_canvas, False, False, 0)

        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        col.set_valign(Gtk.Align.CENTER)
        col.pack_start(self._lbl("rings_hdr", "RECOVERY RINGS", "r11m-mono"), False, False, 0)
        col.pack_start(self._lbl("moveText", "Move  -- kcal", "r11m-ring-move"), False, False, 0)
        col.pack_start(self._lbl("stepsText", "Steps  --", "r11m-ring-steps"), False, False, 0)
        col.pack_start(self._lbl("sleepShortText", "Sleep  --h", "r11m-ring-sleep"), False, False, 0)
        card.pack_start(col, True, True, 0)
        card.set_size_request(320, -1)
        return card

    def _build_heart_card(self) -> Gtk.Widget:
        card = self._card_box(4)
        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        top.pack_start(self._lbl("h_hdr", "● HEART", "r11m-mono", "r11m-mono-red"), True, True, 0)
        top.pack_end(self._lbl("heartStress", "STRESS --", "r11m-mono-muted"), False, False, 0)
        card.pack_start(top, False, False, 0)
        card.pack_start(self._lbl("heartHr", "-- bpm", "r11m-hero"), False, False, 0)
        card.pack_start(self._lbl("heartVitals", "BP --/-- • SpO2 --%", "r11m-sub"), False, False, 0)
        card.pack_start(self._lbl("heartRhr", "Resting -- bpm", "r11m-muted"), False, False, 0)
        card.set_size_request(180, -1)
        return card

    def _build_activity_card(self) -> Gtk.Widget:
        card = self._card_box(4)
        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        top.pack_start(self._lbl("a_hdr", "● ACTIVITY", "r11m-mono", "r11m-mono-teal"), True, True, 0)
        top.pack_end(self._lbl("activityVibe", "TODAY", "r11m-mono-muted"), False, False, 0)
        card.pack_start(top, False, False, 0)
        card.pack_start(self._lbl("activitySteps", "--", "r11m-hero"), False, False, 0)
        card.pack_start(self._lbl("activitySpeed", "Avg -- km/h", "r11m-sub"), False, False, 0)
        card.pack_start(self._lbl("activityDistCal", "-- km • -- kcal", "r11m-muted"), False, False, 0)
        card.set_size_request(180, -1)
        return card

    def _build_sleep_card(self) -> Gtk.Widget:
        card = self._card_box(4)
        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        top.pack_start(self._lbl("s_hdr", "● SLEEP", "r11m-mono", "r11m-mono-blue"), True, True, 0)
        top.pack_end(self._lbl("sleepScore", "SCORE --", "r11m-mono-muted"), False, False, 0)
        card.pack_start(top, False, False, 0)
        card.pack_start(self._lbl("sleepDuration", "--h --m", "r11m-hero"), False, False, 0)
        card.pack_start(self._lbl("sleepStages", "Deep -- • REM --", "r11m-sub"), False, False, 0)
        card.pack_start(self._lbl("sleepEff", "Efficiency --%", "r11m-muted"), False, False, 0)
        return card

    def _on_timer(self) -> bool:
        self._refresh()
        return True

    def _refresh(self) -> None:
        d = load_state()
        if not d:
            return
        self.rings_canvas.set_progress(
            d.get("moveProgress", 0.0),
            d.get("stepsProgress", 0.0),
            d.get("sleepProgress", 0.0),
        )
        mapping = {
            "moveText": f"Move  {d.get('moveText', '-- kcal')}",
            "stepsText": f"Steps  {d.get('stepsText', '--')}",
            "sleepShortText": f"Sleep  {d.get('sleepShortText', '--h')}",
            "heartHr": d.get("heartHr", "-- bpm"),
            "heartStress": d.get("heartStress", "STRESS --"),
            "heartVitals": d.get("heartVitals", "BP --/-- • SpO2 --%"),
            "heartRhr": d.get("heartRhr", "Resting -- bpm"),
            "activityVibe": d.get("activityVibe", "TODAY"),
            "activitySteps": d.get("stepsText", "--"),
            "activitySpeed": d.get("activitySpeed", "Avg -- km/h"),
            "activityDistCal": d.get("activityDistCal", "-- km • -- kcal"),
            "sleepDuration": d.get("sleepDuration", "--h --m"),
            "sleepScore": d.get("sleepScore", "SCORE --"),
            "sleepStages": d.get("sleepStages", "Deep -- • REM --"),
            "sleepEff": d.get("sleepEff", "Efficiency --%"),
        }
        for k, v in mapping.items():
            if k in self.labels:
                self.labels[k].set_text(str(v))

    def _on_button_press(self, _w: Gtk.Widget, event: Gdk.EventButton) -> bool:
        if event.button == 1:
            self.begin_move_drag(
                event.button, int(event.x_root), int(event.y_root), event.time
            )
            return True
        if event.button == 3:
            Gtk.main_quit()
            return True
        return False

    def _on_key_press(self, _w: Gtk.Widget, event: Gdk.EventKey) -> bool:
        if event.keyval in (Gdk.KEY_Escape, Gdk.KEY_q):
            Gtk.main_quit()
            return True
        return False


def print_waybar() -> None:
    d = load_state()
    if not d:
        print(json.dumps({"text": "R11M --", "tooltip": "Open r11m_health to sync"}))
        return
    steps = d.get("stepsText", "--")
    hr = d.get("heartHr", "-- bpm")
    slp = d.get("sleepShortText", "--h")
    tooltip = (
        f"{d.get('activityVibe', 'TODAY')}\n"
        f"Steps: {steps} ({d.get('activitySpeed', '--')})\n"
        f"Heart: {hr} | {d.get('heartVitals', '')}\n"
        f"Sleep: {d.get('sleepDuration', '--')} ({d.get('sleepScore', '--')})"
    )
    print(json.dumps({"text": f"◔ {steps}  ♥ {hr}  ☾ {slp}", "tooltip": tooltip}))


def install_autostart() -> None:
    script = Path(__file__).resolve()
    autostart_dir = Path.home() / ".config" / "autostart"
    autostart_dir.mkdir(parents=True, exist_ok=True)
    desktop_file = autostart_dir / "r11m-widgets.desktop"
    desktop_file.write_text(
        "[Desktop Entry]\n"
        "Type=Application\n"
        "Name=R11M Health Desktop Widgets\n"
        f"Exec=python3 \"{script}\" --pin-below\n"
        "Terminal=false\n"
        "X-GNOME-Autostart-enabled=true\n",
        encoding="utf-8",
    )
    print(f"Installed autostart entry at {desktop_file}")


def main() -> int:
    parser = argparse.ArgumentParser(description="R11M Health Fedora Desktop Widgets")
    parser.add_argument(
        "--widget",
        choices=["all", "rings", "heart", "activity", "sleep"],
        default="all",
        help="Which widget(s) to display",
    )
    parser.add_argument(
        "--pin-below",
        action="store_true",
        help="Keep widget window below other windows (desktop widget style)",
    )
    parser.add_argument(
        "--waybar",
        action="store_true",
        help="Output one-line JSON for Waybar / status bars and exit",
    )
    parser.add_argument(
        "--install-autostart",
        action="store_true",
        help="Install ~/.config/autostart/r11m-widgets.desktop",
    )
    args = parser.parse_args()

    if args.waybar:
        print_waybar()
        return 0
    if args.install_autostart:
        install_autostart()
        return 0

    R11mWidgetWindow(mode=args.widget, keep_below=args.pin_below)
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
