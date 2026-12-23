#!/usr/bin/python3
import json
import os
import subprocess
import time
import traceback

os.environ.setdefault('DISPLAY', ':0')

import gi

gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
from gi.repository import Gdk, GLib, Gtk

from Xlib import display as xdisplay

CONFIG_PATH = '/config/kiosk_button_pos.json'
LOG_PATH = '/config/kiosk_button.log'
BTN_SIZE = 64
MARGIN = 12
DRAG_THRESHOLD = 6


def log(message):
    try:
        with open(LOG_PATH, 'a') as log_file:
            log_file.write(message + '\n')
    except Exception:
        pass


def screen_size():
    display = Gdk.Display.get_default()
    if display is not None:
        monitor = display.get_primary_monitor() or display.get_monitor(0)
        if monitor is not None:
            geometry = monitor.get_geometry()
            return geometry.width, geometry.height
    screen = Gdk.Screen.get_default()
    if screen is not None:
        return screen.get_width(), screen.get_height()
    return 1024, 768


def load_pos(width, height):
    default = (width - BTN_SIZE - MARGIN, height - BTN_SIZE - MARGIN)
    try:
        with open(CONFIG_PATH, 'r') as config_file:
            data = json.load(config_file)
        x = int(data.get('x', default[0]))
        y = int(data.get('y', default[1]))
    except Exception:
        return default
    x = max(0, min(x, width - BTN_SIZE))
    y = max(0, min(y, height - BTN_SIZE))
    return x, y


def save_pos(x, y):
    try:
        with open(CONFIG_PATH, 'w') as config_file:
            json.dump({'x': int(x), 'y': int(y)}, config_file)
    except Exception:
        pass


class KioskButton:
    def __init__(self):
        self.screen_w, self.screen_h = screen_size()
        self.x, self.y = load_pos(self.screen_w, self.screen_h)
        self.dragging = False
        self.press_root = None
        self.press_win = None
        self.last_clear = 0.0
        self.pending_clear_id = None

        try:
            self.xd = xdisplay.Display(':0')
        except Exception:
            self.xd = None
        self.luakit_window = None
        self.find_luakit_window()

        self.win = Gtk.Window(type=Gtk.WindowType.POPUP)
        self.win.set_name('kiosk-keyboard-window')
        self.win.set_decorated(False)
        self.win.set_resizable(False)
        self.win.set_keep_above(True)
        self.win.set_skip_taskbar_hint(True)
        self.win.set_skip_pager_hint(True)
        self.win.set_accept_focus(False)
        self.win.set_default_size(BTN_SIZE, BTN_SIZE)
        self.win.set_size_request(BTN_SIZE, BTN_SIZE)
        self.win.move(self.x, self.y)
        self.win.stick()

        css = b"""
        #kiosk-keyboard-window {
            background-color: transparent;
        }
        #kiosk-keyboard-btn {
            background-color: rgba(30, 36, 50, 0.94);
            border: 2px solid rgba(255, 255, 255, 0.65);
            border-radius: 32px;
            color: #ffffff;
        }
        #kiosk-keyboard-btn:hover {
            background-color: rgba(11, 132, 216, 0.96);
        }
        #kiosk-keyboard-label {
            font-family: "DejaVu Sans";
            font-size: 25px;
            font-weight: bold;
            color: #ffffff;
        }
        """
        provider = Gtk.CssProvider()
        provider.load_from_data(css)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(),
            provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )

        self.event_box = Gtk.EventBox()
        self.event_box.set_name('kiosk-keyboard-btn')
        self.event_box.set_visible_window(True)
        self.event_box.set_size_request(BTN_SIZE, BTN_SIZE)
        self.label = Gtk.Label()
        self.label.set_name('kiosk-keyboard-label')
        self.label.set_text('⌨')
        self.event_box.add(self.label)
        self.win.add(self.event_box)

        events = (
            Gdk.EventMask.BUTTON_PRESS_MASK
            | Gdk.EventMask.BUTTON_RELEASE_MASK
            | Gdk.EventMask.POINTER_MOTION_MASK
            | Gdk.EventMask.BUTTON1_MOTION_MASK
        )
        self.event_box.add_events(events)
        self.event_box.connect('button-press-event', self.on_press)
        self.event_box.connect('motion-notify-event', self.on_motion)
        self.event_box.connect('button-release-event', self.on_release)
        self.win.connect('destroy', Gtk.main_quit)
        self.win.show_all()

        try:
            cursor = Gdk.Cursor.new_from_name(Gdk.Display.get_default(), 'pointer')
            self.event_box.get_window().set_cursor(cursor)
        except Exception:
            pass

        log('started at %d,%d screen %dx%d' % (self.x, self.y, self.screen_w, self.screen_h))

    def find_luakit_window(self):
        if self.xd is None:
            return None
        try:
            output = subprocess.check_output(
                ['xdotool', 'search', '--onlyvisible', '--class', 'luakit'],
                stderr=subprocess.DEVNULL,
                timeout=2,
            )
            windows = output.decode('utf-8', 'replace').strip().splitlines()
            if windows:
                self.luakit_window = self.xd.create_resource_object(
                    'window', int(windows[0].strip())
                )
        except Exception:
            self.luakit_window = None
        return self.luakit_window

    def clear_luakit_rect(self, x, y, width, height):
        if self.xd is None:
            return
        window = self.luakit_window
        if window is None:
            window = self.find_luakit_window()
        if window is None:
            return
        try:
            cx = max(0, int(x))
            cy = max(0, int(y))
            cw = min(int(width), self.screen_w - cx)
            ch = min(int(height), self.screen_h - cy)
            if cw <= 0 or ch <= 0:
                return
            window.clear_area(cx, cy, cw, ch, True)
            self.xd.sync()
        except Exception:
            self.luakit_window = None

    def trailing_clear(self):
        self.pending_clear_id = None
        self.last_clear = time.monotonic()
        self.clear_luakit_full()
        return False

    def schedule_trailing_clear(self):
        if self.pending_clear_id is not None:
            try:
                GLib.source_remove(self.pending_clear_id)
            except Exception:
                pass
        self.pending_clear_id = GLib.timeout_add(70, self.trailing_clear)

    def clear_luakit_full(self):
        if self.xd is None:
            return
        window = self.luakit_window
        if window is None:
            window = self.find_luakit_window()
        if window is None:
            return
        try:
            window.clear_area(0, 0, self.screen_w, self.screen_h, True)
            self.xd.sync()
        except Exception:
            self.luakit_window = None

    def on_press(self, _widget, event):
        if event.type == Gdk.EventType.BUTTON_PRESS and event.button == 1:
            self.dragging = False
            self.press_root = (int(event.x_root), int(event.y_root))
            self.press_win = (self.x, self.y)
            return True
        return False

    def on_motion(self, _widget, event):
        if self.press_root is None:
            return False
        dx = int(event.x_root) - self.press_root[0]
        dy = int(event.y_root) - self.press_root[1]
        if not self.dragging and (abs(dx) >= DRAG_THRESHOLD or abs(dy) >= DRAG_THRESHOLD):
            self.dragging = True
        if self.dragging:
            old_x, old_y = self.x, self.y
            nx = max(0, min(self.press_win[0] + dx, self.screen_w - BTN_SIZE))
            ny = max(0, min(self.press_win[1] + dy, self.screen_h - BTN_SIZE))
            if (nx, ny) != (old_x, old_y):
                self.x, self.y = nx, ny
                self.win.move(nx, ny)
                try:
                    Gdk.Display.get_default().flush()
                except Exception:
                    pass
                now = time.monotonic()
                if now - self.last_clear >= 0.03:
                    self.last_clear = now
                    self.clear_luakit_full()
                self.schedule_trailing_clear()
        return True

    def on_release(self, _widget, event):
        if event.button != 1:
            return False
        was_drag = self.dragging
        self.press_root = None
        self.dragging = False
        if was_drag:
            if self.pending_clear_id is not None:
                try:
                    GLib.source_remove(self.pending_clear_id)
                except Exception:
                    pass
                self.pending_clear_id = None
            save_pos(self.x, self.y)
            log('moved to %d,%d' % (self.x, self.y))
            self.clear_luakit_full()
        else:
            log('clicked')
            subprocess.Popen(['/config/kiosk_keyboard.sh', 'toggle'])
            GLib.timeout_add(450, self.raise_above)
            GLib.timeout_add(1100, self.raise_above)
        return True

    def raise_above(self):
        try:
            gdk_window = self.win.get_window()
            if gdk_window is not None:
                gdk_window.raise_()
        except Exception:
            pass
        return False


def main():
    try:
        KioskButton()
        Gtk.main()
    except Exception:
        log(traceback.format_exc())


if __name__ == '__main__':
    main()
