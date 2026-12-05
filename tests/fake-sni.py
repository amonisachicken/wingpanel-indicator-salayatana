#!/usr/bin/env python3
"""A tiny fake StatusNotifierItem + DBusMenu server used by TestHost.vala."""

import os
import sys

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

ITEM_BUS = "org.kde.StatusNotifierItem.salayatana_test"
ITEM_PATH = "/StatusNotifierItem"
MENU_PATH = "/Menu"

state = {
    "check": False,
    "radio": "a",
    "submenu_populated": False,
}

DYNAMIC_SUBMENU = os.environ.get("SALAYATANA_FAKE_DYNAMIC_SUBMENU") == "1"
MENU_ICONS = os.environ.get("SALAYATANA_FAKE_MENU_ICONS") == "1"
OVERLAY = os.environ.get("SALAYATANA_FAKE_OVERLAY") == "1"
MENU_META = os.environ.get("SALAYATANA_FAKE_MENU_META") == "1"
TOOLTIP = os.environ.get("SALAYATANA_FAKE_TOOLTIP") == "1"
MENU_ICON_PATH = "/tmp/salayatana-menu-icons"


class Menu(dbus.service.Object):
    def __init__(self, bus, path):
        super().__init__(bus, path)

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="ss", out_signature="v")
    def Get(self, interface, prop):
        return self.GetAll(interface)[prop]

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface != "com.canonical.dbusmenu":
            return {}
        return {
            "Version": dbus.UInt32(3),
            "TextDirection": dbus.String("rtl" if MENU_META else "ltr"),
            "Status": dbus.String("notice" if MENU_META else "normal"),
            "IconThemePath": dbus.Array(
                [MENU_ICON_PATH] if MENU_ICONS else [],
                signature="s",
            ),
        }

    @staticmethod
    def _entry(entry_id, props, children):
        return dbus.Struct(
            (
                dbus.Int32(entry_id),
                dbus.Dictionary(props, signature="sv"),
                dbus.Array(children, signature="v"),
            ),
            signature="(ia{sv}av)",
        )

    def _node(self, entry_id, label, children=None, **kwargs):
        props = {}
        if label is not None:
            props["label"] = dbus.String(label)
        for key, (value, signature) in kwargs.items():
            props[key] = value

        return self._entry(entry_id, props, children or [])

    @dbus.service.method("com.canonical.dbusmenu", in_signature="iias", out_signature="u(ia{sv}av)")
    def GetLayout(self, parent, depth, names):
        check = state["check"]
        radio_a = state["radio"] == "a"
        radio_b = state["radio"] == "b"

        submenu_children = []
        if not DYNAMIC_SUBMENU or state["submenu_populated"]:
            submenu_children = [
                self._node(6, "Sub item 1"),
                self._node(7, "Sub item 2"),
            ]

        submenu = self._node(
            5,
            "Submenu",
            submenu_children,
            **{"children-display": ("submenu", "s")},
        )

        if parent == 5:
            return dbus.UInt32(1), submenu

        icon_rows = []
        if MENU_ICONS:
            pixels = []
            for _ in range(16 * 16):
                pixels.extend([dbus.Byte(40), dbus.Byte(120), dbus.Byte(230), dbus.Byte(255)])
            icon = dbus.Struct(
                (
                    dbus.Int32(16),
                    dbus.Int32(16),
                    dbus.Array(pixels, signature="y"),
                ),
                signature="(iiay)",
            )
            icon_rows = [
                self._node(9, "Icon name", **{"icon-name": ("menu-icon", "s")}),
                self._node(10, "Icon data", **{"icon-data": (icon, "(iiay)")}),
            ]

        meta_rows = []
        if MENU_META:
            meta_rows = [
                self._node(
                    11,
                    "Shortcut item",
                    **{
                        "shortcut": (dbus.Array(["<Control>q"], signature="s"), "as"),
                        "disposition": ("warning", "s"),
                    },
                )
            ]

        children = icon_rows + meta_rows + [
            self._node(1, "Say hello"),
            self._node(2, None, **{"type": ("separator", "s")}),
            self._node(
                3,
                "Check me",
                **{"toggle-type": ("checkmark", "s"), "toggle-state": (1 if check else 0, "i")},
            ),
            self._node(
                4,
                "Radio A",
                **{"toggle-type": ("radio", "s"), "toggle-state": (1 if radio_a else 0, "i")},
            ),
            self._node(
                8,
                "Radio B",
                **{"toggle-type": ("radio", "s"), "toggle-state": (1 if radio_b else 0, "i")},
            ),
            submenu,
        ]

        root = self._entry(
            0,
            {"children-display": dbus.String("submenu")},
            children,
        )
        return dbus.UInt32(1), root

    @dbus.service.method("com.canonical.dbusmenu", in_signature="i", out_signature="b")
    def AboutToShow(self, entry_id):
        if DYNAMIC_SUBMENU and entry_id == 5:
            state["submenu_populated"] = True
            return dbus.Boolean(True)

        return dbus.Boolean(False)

    @dbus.service.method("com.canonical.dbusmenu", in_signature="isvu", out_signature="")
    def Event(self, entry_id, event_id, data, timestamp):
        print("EVENT id=%s event=%s data=%s" % (entry_id, event_id, data), flush=True)
        if entry_id == 3:
            state["check"] = not state["check"]
        elif entry_id == 4:
            state["radio"] = "a"
        elif entry_id == 8:
            state["radio"] = "b"

        if entry_id in (3, 4, 8):
            self.LayoutUpdated(dbus.UInt32(2), dbus.Int32(0))

    @dbus.service.signal("com.canonical.dbusmenu", signature="ui")
    def LayoutUpdated(self, revision, parent):
        pass


class Item(dbus.service.Object):
    def __init__(self, bus, path):
        super().__init__(bus, path)

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="ss", out_signature="v")
    def Get(self, interface, prop):
        return self.GetAll(interface)[prop]

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface != "org.kde.StatusNotifierItem":
            return {}
        properties = {
            "Id": dbus.String("salayatana-test"),
            "Category": dbus.String("ApplicationStatus"),
            "Status": dbus.String("Active"),
            "IconName": dbus.String("dialog-information-symbolic"),
            "Title": dbus.String("Salayatana Test"),
            "Menu": dbus.ObjectPath(MENU_PATH),
            "ItemIsMenu": dbus.Boolean(os.environ.get("SALAYATANA_FAKE_ITEM_IS_MENU", "1") != "0"),
            "ToolTip": dbus.Struct(
                (
                    dbus.String("dialog-information-symbolic" if TOOLTIP else ""),
                    dbus.Array([], signature="(iiay)"),
                    dbus.String("Salayatana Test"),
                    dbus.String("A fake tray item"),
                ),
                signature="(sa(iiay)ss)",
            ),
        }

        if TOOLTIP:
            properties["IconAccessibleDesc"] = dbus.String("Salayatana test icon")
            properties["AttentionAccessibleDesc"] = dbus.String("Salayatana test needs attention")

        if OVERLAY:
            properties["OverlayIconName"] = dbus.String("dialog-warning-symbolic")
            pixels = []
            for _ in range(8 * 8):
                pixels.extend([dbus.Byte(230), dbus.Byte(80), dbus.Byte(40), dbus.Byte(255)])
            properties["OverlayIconPixmap"] = dbus.Array(
                [
                    dbus.Struct(
                        (
                            dbus.Int32(8),
                            dbus.Int32(8),
                            dbus.Array(pixels, signature="y"),
                        ),
                        signature="(iiay)",
                    )
                ],
                signature="(iiay)",
            )

        return properties

    @dbus.service.method("org.kde.StatusNotifierItem", in_signature="ii", out_signature="")
    def Activate(self, x, y):
        print("ACTIVATE", x, y, flush=True)

    @dbus.service.method("org.kde.StatusNotifierItem", in_signature="ii", out_signature="")
    def SecondaryActivate(self, x, y):
        print("SECONDARY", x, y, flush=True)

    @dbus.service.method("org.kde.StatusNotifierItem", in_signature="ii", out_signature="")
    def ContextMenu(self, x, y):
        print("CONTEXT", x, y, flush=True)

    @dbus.service.method("org.kde.StatusNotifierItem", in_signature="is", out_signature="")
    def Scroll(self, delta, orientation):
        print("SCROLL", delta, orientation, flush=True)


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()

    bus_name = dbus.service.BusName(ITEM_BUS, bus)
    item = Item(bus, ITEM_PATH)
    menu = Menu(bus, MENU_PATH)

    def register():
        try:
            watcher = bus.get_object("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher")
            watcher.RegisterStatusNotifierItem(ITEM_BUS, dbus_interface="org.kde.StatusNotifierWatcher")
            print("registered", flush=True)
            return False
        except dbus.DBusException as error:
            print("waiting for watcher: %s" % error, flush=True)
            return True

    GLib.timeout_add_seconds(1, register)

    if os.environ.get("SALAYATANA_FAKE_UPDATE"):
        def tick():
            menu.LayoutUpdated(dbus.UInt32(2), dbus.Int32(0))
            return True

        GLib.timeout_add_seconds(2, tick)

    GLib.MainLoop().run()


if __name__ == "__main__":
    sys.exit(main())
