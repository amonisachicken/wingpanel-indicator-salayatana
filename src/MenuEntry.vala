/*
 * Minimal com.canonical.dbusmenu client/model.
 */
namespace Salayatana {
    internal class MenuEntry : Object {
        public int id { get; set; default = 0; }
        public string label { get; set; default = ""; }
        public bool enabled { get; set; default = true; }
        public bool visible { get; set; default = true; }
        public string item_type { get; set; default = "standard"; }
        public string children_display { get; set; default = ""; }
        public string toggle_type { get; set; default = ""; }
        public int toggle_state { get; set; default = 0; }
        public string icon_name { get; set; default = ""; }
        public Variant? icon_data { get; set; default = null; }
        public string disposition { get; set; default = "normal"; }
        public string[] shortcut { get; set; default = {}; }
        public Gee.ArrayList<MenuEntry> children { get; private set; }

        public MenuEntry () {
            children = new Gee.ArrayList<MenuEntry> ();
        }

        public bool is_separator {
            get {
                return item_type == "separator";
            }
        }

        public bool is_submenu {
            get {
                return children_display == "submenu" || children.size > 0;
            }
        }

        public bool is_checkable {
            get {
                return toggle_type == "check" || toggle_type == "checkmark" || toggle_type == "radio";
            }
        }

        public bool is_radio {
            get {
                return toggle_type == "radio";
            }
        }
    }

    internal class DbMenu {
        public const int TIMEOUT_MS = 3000;

        private static Variant? lookup (Variant props, string key) {
            var value = props.lookup_value (key, null);
            if (value == null) {
                return null;
            }

            /*
             * g_variant_lookup_value() already unwraps the 'v' in a{sv} on
             * most GLib versions, but handle both shapes defensively.
             */
            if (value.get_type_string () == "v") {
                return value.get_variant ();
            }

            return value;
        }

        private static string string_prop (Variant props, string key, string fallback = "") {
            var value = lookup (props, key);
            if (value == null) {
                return fallback;
            }

            var type = value.get_type_string ();
            if (type != "s" && type != "o") {
                return fallback;
            }

            return value.get_string ();
        }

        private static bool bool_prop (Variant props, string key, bool fallback) {
            var value = lookup (props, key);
            if (value == null || value.get_type_string () != "b") {
                return fallback;
            }

            return value.get_boolean ();
        }

        private static int int_prop (Variant props, string key, int fallback) {
            var value = lookup (props, key);
            if (value == null || value.get_type_string () != "i") {
                return fallback;
            }

            return value.get_int32 ();
        }

        public static MenuEntry? parse_node (Variant node) {
            if (!node.is_of_type (new VariantType ("(ia{sv}av)"))) {
                return null;
            }

            var entry = new MenuEntry ();
            entry.id = node.get_child_value (0).get_int32 ();

            var props = node.get_child_value (1);
            entry.label = string_prop (props, "label");
            entry.enabled = bool_prop (props, "enabled", true);
            entry.visible = bool_prop (props, "visible", true);
            entry.item_type = string_prop (props, "type", "standard");
            entry.children_display = string_prop (props, "children-display");
            entry.toggle_type = string_prop (props, "toggle-type");
            entry.toggle_state = int_prop (props, "toggle-state", 0);
            entry.icon_name = string_prop (props, "icon-name");
            entry.icon_data = lookup (props, "icon-data");
            entry.disposition = string_prop (props, "disposition", "normal");

            var shortcut = lookup (props, "shortcut");
            if (shortcut != null && shortcut.get_type_string () == "as") {
                entry.shortcut = shortcut.get_strv ();
            }

            var children = node.get_child_value (2);
            for (size_t i = 0; i < children.n_children (); i++) {
                var child_variant = children.get_child_value (i);
                var child = child_variant.get_variant ();
                var child_entry = parse_node (child);
                if (child_entry != null) {
                    entry.children.add (child_entry);
                }
            }

            return entry;
        }

        public static async bool about_to_show (GLib.DBusProxy proxy, int id) {
            try {
                var result = yield proxy.call (
                    "AboutToShow",
                    new Variant ("(i)", id),
                    GLib.DBusCallFlags.NONE,
                    TIMEOUT_MS,
                    null
                );

                if (result != null && result.n_children () > 0) {
                    return result.get_child_value (0).get_boolean ();
                }
            } catch (Error e) {
                debug ("salayatana: AboutToShow failed: %s", e.message);
            }

            return false;
        }

        public static async MenuEntry? get_layout (GLib.DBusProxy proxy) {
            return yield get_layout_for (proxy, 0);
        }

        public static async MenuEntry? get_layout_for (GLib.DBusProxy proxy, int parent_id) {
            try {
                var result = yield proxy.call (
                    "GetLayout",
                    new Variant ("(ii@as)", parent_id, -1, new Variant.strv (new string[0])),
                    GLib.DBusCallFlags.NONE,
                    TIMEOUT_MS,
                    null
                );

                if (result == null || result.n_children () < 2) {
                    return null;
                }

                return parse_node (result.get_child_value (1));
            } catch (Error e) {
                warning ("salayatana: GetLayout failed: %s", e.message);
                return null;
            }
        }

        public static void send_event (GLib.DBusProxy? proxy, int id, string event_name) {
            if (proxy == null) {
                return;
            }

            proxy.call.begin (
                "Event",
                new Variant ("(isvu)", id, event_name, new Variant.int32 (0), (uint32) GLib.get_monotonic_time () / 1000),
                GLib.DBusCallFlags.NONE,
                TIMEOUT_MS,
                null,
                (source, result) => {
                    try {
                        ((GLib.DBusProxy) source).call.end (result);
                    } catch (Error e) {
                        debug ("salayatana: menu Event failed: %s", e.message);
                    }
                }
            );
        }
    }
}
