import socket
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("GtkVnc", "2.0")
from gi.repository import Gio, Gtk, GtkVnc


def main(socket_path):
    app = Gtk.Application(
        application_id="local.agent.Viewer", flags=Gio.ApplicationFlags.NON_UNIQUE
    )
    status = 0

    def activate(application):
        nonlocal status
        window = Gtk.ApplicationWindow(application=application, title="Agent VM")
        window.set_default_size(1440, 810)
        display = GtkVnc.Display()
        display.set_scaling(True)
        display.set_keep_aspect_ratio(True)
        display.set_force_size(False)
        display.set_allow_resize(False)
        display.connect("vnc-initialized", lambda _display: show_window(window, display))
        display.connect("vnc-disconnected", lambda _display: window.destroy())
        window.add(display)

        try:
            with socket.socket(socket.AF_UNIX) as connection:
                connection.connect(socket_path)
                if not display.open_fd(connection.fileno()):
                    raise OSError("the viewer could not open the display")
                connection.detach()
        except OSError as error:
            print(f"Agent VM viewer: {error}", file=sys.stderr)
            status = 1
            window.destroy()
            return

    app.connect("activate", activate)
    return app.run([sys.argv[0]]) or status


def show_window(window, display):
    window.show_all()
    display.grab_focus()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
