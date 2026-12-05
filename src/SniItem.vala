/*
 * A live StatusNotifierItem on the session bus.
 */
namespace Salayatana {
    internal class SniItem : Object {
        public string registration { get; construct; }
        public string bus_name { get; private set; default = ""; }
        public string object_path { get; private set; default = Constants.ITEM_PATH; }

        public string id { get; private set; default = ""; }
        public string title { get; private set; default = ""; }
        public string status { get; private set; default = "Passive"; }
        public string icon_name { get; private set; default = ""; }
        public string icon_theme_path { get; private set; default = ""; }
        public string attention_icon_name { get; private set; default = ""; }
        public string overlay_icon_name { get; private set; default = ""; }
        public Variant? icon_pixmap { get; private set; default = null; }
        public Variant? attention_icon_pixmap { get; private set; default = null; }
        public Variant? overlay_icon_pixmap { get; private set; default = null; }
        public bool item_is_menu { get; private set; default = true; }
        public string menu_path { get; private set; default = ""; }
        public string tooltip_title { get; private set; default = ""; }
        public string tooltip_subtitle { get; private set; default = ""; }
        public string tooltip_icon_name { get; private set; default = ""; }
        public Variant? tooltip_icon_pixmap { get; private set; default = null; }
        public string icon_accessible_desc { get; private set; default = ""; }
        public string attention_accessible_desc { get; private set; default = ""; }

        public GLib.DBusProxy? proxy { get; private set; default = null; }
        public GLib.DBusProxy? menu_proxy { get; private set; default = null; }

        public MenuEntry? cached_layout { get; private set; default = null; }

        public signal void changed ();
        public signal void menu_changed ();
        public signal void vanished ();

        private GLib.DBusConnection bus;
        private uint name_watch_id = 0;

        public SniItem (string registration, GLib.DBusConnection bus) {
            Object (registration: registration);
            this.bus = bus;

            parse_registration ();

            if (bus_name == "" || object_path == "") {
                warning ("salayatana: cannot parse SNI registration '%s'", registration);
            }
        }

        ~SniItem () {
            if (name_watch_id != 0) {
                bus.signal_unsubscribe (name_watch_id);
                name_watch_id = 0;
            }
        }

        private void parse_registration () {
            /*
             * The watcher stores either "bus.name" or "bus.name/object/path".
             * KDE's watcher uses exactly service + path; unique names start
             * with ':' and neither form contains a slash in the bus name.
             */
            int slash = registration.index_of_char ('/');
            if (slash > 0) {
                bus_name = registration.substring (0, slash);
                object_path = registration.substring (slash);
            } else {
                bus_name = registration;
                object_path = Constants.ITEM_PATH;
            }
        }

        public async bool load () {
            if (bus_name == "" || object_path == "") {
                return false;
            }

            var started = GLib.get_monotonic_time ();

            try {
                proxy = yield new GLib.DBusProxy.for_bus (
                    GLib.BusType.SESSION,
                    GLib.DBusProxyFlags.DO_NOT_AUTO_START,
                    null,
                    bus_name,
                    object_path,
                    Constants.ITEM_IFACE,
                    null
                );
            } catch (Error e) {
                debug ("salayatana: cannot create SNI proxy for %s: %s", registration, e.message);
                proxy = null;
                return false;
            }

            if (proxy.g_name_owner == null) {
                proxy = null;
                return false;
            }

            proxy.g_properties_changed.connect (on_properties_changed);
            proxy.g_signal.connect (on_signal);
            proxy.notify["g-name-owner"].connect (on_name_owner_notify);

            watch_name ();
            read_properties ();

            var elapsed_ms = (GLib.get_monotonic_time () - started) / 1000;
            if (elapsed_ms > 200) {
                DebugLog.diagnostic ("salayatana: SNI load %s took %s ms".printf (registration, elapsed_ms.to_string ()));
            }

            return true;
        }

        private void watch_name () {
            name_watch_id = bus.signal_subscribe (
                "org.freedesktop.DBus",
                "org.freedesktop.DBus",
                "NameOwnerChanged",
                "/org/freedesktop/DBus",
                bus_name,
                GLib.DBusSignalFlags.NONE,
                on_name_owner_changed
            );
        }

        private void on_name_owner_changed (
            GLib.DBusConnection connection,
            string? sender_name,
            string object_path,
            string interface_name,
            string signal_name,
            Variant parameters
        ) {
            if (parameters.n_children () < 3) {
                return;
            }

            var name = parameters.get_child_value (0).get_string ();
            var new_owner = parameters.get_child_value (2).get_string ();

            if (name == bus_name && new_owner == "") {
                vanished ();
            }
        }

        private void on_name_owner_notify () {
            if (proxy == null) {
                return;
            }

            if (proxy.g_name_owner == null) {
                vanished ();
                return;
            }

            read_properties ();
            changed ();
        }

        public void cache_layout (MenuEntry? layout) {
            cached_layout = layout;
        }

        private void on_properties_changed (Variant changed_properties, string[] invalidated_properties) {
            var old_menu = menu_path;
            read_properties ();

            if (old_menu != menu_path) {
                cached_layout = null;
                drop_menu_proxy ();
                menu_changed ();
            }

            changed ();
        }

        private void on_signal (string? sender_name, string signal_name, Variant parameters) {
            switch (signal_name) {
                case "NewIcon":
                case "NewAttentionIcon":
                case "NewStatus":
                case "NewTitle":
                case "NewToolTip":
                case "NewOverlayIcon":
                    read_properties ();
                    changed ();
                    break;
                case "NewMenu":
                    var old_menu = menu_path;
                    read_properties ();
                    if (old_menu != menu_path) {
                        cached_layout = null;
                                drop_menu_proxy ();
                    }
                    menu_changed ();
                    break;
            }
        }

        private string get_string (string name, string fallback = "") {
            if (proxy == null) {
                return fallback;
            }

            var value = proxy.get_cached_property (name);
            if (value == null) {
                return fallback;
            }

            var type = value.get_type_string ();
            if (type != "s" && type != "o") {
                return fallback;
            }

            return value.get_string ();
        }

        private bool get_bool (string name, bool fallback) {
            if (proxy == null) {
                return fallback;
            }

            var value = proxy.get_cached_property (name);
            if (value == null || value.get_type_string () != "b") {
                return fallback;
            }

            return value.get_boolean ();
        }

        private Variant? get_variant (string name, string expected_type) {
            if (proxy == null) {
                return null;
            }

            var value = proxy.get_cached_property (name);
            if (value == null || !value.is_of_type (new VariantType (expected_type))) {
                return null;
            }

            return value;
        }

        private void read_properties () {
            if (proxy == null) {
                return;
            }

            id = get_string ("Id");
            title = get_string ("Title");
            status = get_string ("Status", "Passive");
            icon_name = get_string ("IconName");
            icon_theme_path = get_string ("IconThemePath");
            attention_icon_name = get_string ("AttentionIconName");
            overlay_icon_name = get_string ("OverlayIconName");
            icon_pixmap = get_variant ("IconPixmap", "a(iiay)");
            attention_icon_pixmap = get_variant ("AttentionIconPixmap", "a(iiay)");
            overlay_icon_pixmap = get_variant ("OverlayIconPixmap", "a(iiay)");
            icon_accessible_desc = get_string ("IconAccessibleDesc");
            attention_accessible_desc = get_string ("AttentionAccessibleDesc");
            item_is_menu = get_bool ("ItemIsMenu", true);

            menu_path = get_string ("Menu");
            if (menu_path == Constants.NO_MENU_PATH) {
                menu_path = "";
            }

            tooltip_title = "";
            tooltip_subtitle = "";
            tooltip_icon_name = "";
            tooltip_icon_pixmap = null;

            var tooltip = get_variant ("ToolTip", "(sa(iiay)ss)");
            if (tooltip != null && tooltip.n_children () == 4) {
                tooltip_icon_name = tooltip.get_child_value (0).get_string ();
                var pixmap = tooltip.get_child_value (1);
                if (pixmap.is_of_type (new VariantType ("a(iiay)"))) {
                    tooltip_icon_pixmap = pixmap;
                }
                tooltip_title = tooltip.get_child_value (2).get_string ();
                tooltip_subtitle = tooltip.get_child_value (3).get_string ();
            }
        }

        public string display_name {
            get {
                if (title != "") {
                    return title;
                }

                if (tooltip_title != "") {
                    return tooltip_title;
                }

                if (id != "") {
                    return id;
                }

                return bus_name;
            }
        }

        public string tooltip_text {
            owned get {
                var text = display_name;
                if (tooltip_subtitle != "") {
                    if (text != "") {
                        text += "\n";
                    }
                    text += tooltip_subtitle;
                }

                return text;
            }
        }

        public string effective_icon_name {
            get {
                if (status == "NeedsAttention" && attention_icon_name != "") {
                    return attention_icon_name;
                }

                return icon_name;
            }
        }

        public string effective_icon_theme_path {
            get {
                return icon_theme_path;
            }
        }

        public string effective_overlay_icon_name {
            get {
                return overlay_icon_name;
            }
        }

        public Variant? effective_overlay_icon_pixmap {
            get {
                return overlay_icon_pixmap;
            }
        }

        public string effective_accessible_desc {
            get {
                if (status == "NeedsAttention" && attention_accessible_desc != "") {
                    return attention_accessible_desc;
                }

                if (icon_accessible_desc != "") {
                    return icon_accessible_desc;
                }

                if (tooltip_title != "") {
                    return tooltip_title;
                }

                return display_name;
            }
        }

        public string effective_tooltip_icon_name {
            get {
                return tooltip_icon_name;
            }
        }

        public Variant? effective_tooltip_icon_pixmap {
            get {
                return tooltip_icon_pixmap;
            }
        }

        public Variant? effective_icon_pixmap {
            get {
                if (status == "NeedsAttention" &&
                    attention_icon_pixmap != null &&
                    attention_icon_pixmap.n_children () > 0) {
                    return attention_icon_pixmap;
                }

                return icon_pixmap;
            }
        }

        public async GLib.DBusProxy? ensure_menu_proxy () {
            if (menu_path == "") {
                return null;
            }

            if (menu_proxy != null) {
                return menu_proxy;
            }

            try {
                menu_proxy = yield new GLib.DBusProxy.for_bus (
                    GLib.BusType.SESSION,
                    GLib.DBusProxyFlags.DO_NOT_AUTO_START,
                    null,
                    bus_name,
                    menu_path,
                    Constants.MENU_IFACE,
                    null
                );
            } catch (Error e) {
                debug ("salayatana: cannot create DBusMenu proxy for %s: %s", registration, e.message);
                menu_proxy = null;
            }

            return menu_proxy;
        }

        private void drop_menu_proxy () {
            if (menu_proxy != null) {
                menu_proxy = null;
            }
        }

        public void activate (int x, int y) {
            call_no_reply ("Activate", new Variant ("(ii)", x, y));
        }

        public void secondary_activate (int x, int y) {
            call_no_reply ("SecondaryActivate", new Variant ("(ii)", x, y));
        }

        public void context_menu (int x, int y) {
            call_no_reply ("ContextMenu", new Variant ("(ii)", x, y));
        }

        public void scroll (int delta, string orientation) {
            call_no_reply ("Scroll", new Variant ("(is)", delta, orientation));
        }

        private void call_no_reply (string method, Variant parameters) {
            if (proxy == null) {
                return;
            }

            proxy.call.begin (
                method,
                parameters,
                GLib.DBusCallFlags.NONE,
                1000,
                null,
                (source, result) => {
                    try {
                        ((GLib.DBusProxy) source).call.end (result);
                    } catch (Error e) {
                        debug ("salayatana: %s failed: %s", method, e.message);
                    }
                }
            );
        }
    }
}
