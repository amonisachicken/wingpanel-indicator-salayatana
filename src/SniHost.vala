/*
 * StatusNotifierWatcher host and item tracker.
 *
 * We try to become the session's org.kde.StatusNotifierWatcher. If another
 * implementation already owns it (for example xapp-sn-watcher), we attach to
 * it instead and consume its RegisteredStatusNotifierItems property.
 */
namespace Salayatana {
    [DBus (name = "org.kde.StatusNotifierWatcher")]
    internal class WatcherService : Object {
        [DBus (name = "StatusNotifierItemRegistered")]
        public signal void item_registered (string service);

        [DBus (name = "StatusNotifierItemUnregistered")]
        public signal void item_unregistered (string service);

        [DBus (name = "StatusNotifierHostRegistered")]
        public signal void host_registered ();

        [DBus (name = "RegisteredStatusNotifierItems")]
        public string[] registered_items { owned get; private set; default = {}; }

        [DBus (name = "IsStatusNotifierHostRegistered")]
        public bool host_is_registered { get; private set; default = true; }

        [DBus (name = "ProtocolVersion")]
        public int protocol_version { get; private set; default = 0; }

        [DBus (visible = false)]
        public signal void item_added (string registration);

        [DBus (visible = false)]
        public signal void item_removed (string registration);

        private Gee.HashSet<string> registrations = new Gee.HashSet<string> ();
        private Gee.HashMap<string, string> pending_senders = new Gee.HashMap<string, string> ();

        [DBus (visible = false)]
        public void remember_sender (string service, string sender) {
            if (service.has_prefix ("/")) {
                pending_senders[service] = sender;
            }
        }

        private string? take_sender (string service) {
            var sender = pending_senders[service];
            pending_senders.unset (service);
            return sender;
        }

        [DBus (name = "RegisterStatusNotifierItem")]
        public void register_status_notifier_item (string service) throws GLib.DBusError, GLib.IOError {
            string registration;

            if (service.has_prefix ("/")) {
                var sender = take_sender (service);
                if (sender == null) {
                    warning ("salayatana: object-path registration without a known sender: %s", service);
                    return;
                }

                registration = sender + service;
            } else {
                registration = service;
            }

            add_registration (registration);
        }

        [DBus (name = "RegisterStatusNotifierHost")]
        public void register_status_notifier_host (string service) throws GLib.DBusError, GLib.IOError {
            host_is_registered = true;
            host_registered ();
        }

        [DBus (visible = false)]
        public void add_registration (string registration) {
            if (registration == "") {
                return;
            }

            if (!registrations.contains (registration)) {
                registrations.add (registration);

                var next = registered_items;
                next += registration;
                registered_items = next;

                item_registered (registration);
            }

            /*
             * Notify the host even for a duplicate registration. A well-known
             * item name can disappear and come back without the watcher ever
             * observing an empty owner, and the host may have dropped the old
             * proxy in the meantime.
             */
            item_added (registration);
        }

        [DBus (visible = false)]
        public void remove_registration (string registration) {
            if (!registrations.remove (registration)) {
                return;
            }

            var next = new string[0];
            foreach (var item in registrations) {
                next += item;
            }
            registered_items = next;

            item_unregistered (registration);
            item_removed (registration);
        }
    }

    internal class SniHost : Object {
        public signal void item_added (SniItem item);
        public signal void item_removed (SniItem item);

        private GLib.DBusConnection? bus = null;
        private WatcherService? watcher_service = null;
        private GLib.DBusProxy? watcher_proxy = null;
        private Gee.HashMap<string, SniItem> items = new Gee.HashMap<string, SniItem> ();
        private uint filter_id = 0;
        private uint watcher_registration_id = 0;
        private uint watcher_name_subscription = 0;
        private bool owns_watcher = false;
        private bool attaching = false;

        public SniHost () {
            try {
                bus = GLib.Bus.get_sync (GLib.BusType.SESSION, null);
            } catch (Error e) {
                warning ("salayatana: cannot connect to the session bus: %s", e.message);
                return;
            }

            filter_id = bus.add_filter ((connection, message, incoming) => {
                if (!incoming || watcher_service == null) {
                    return message;
                }

                if (message.get_message_type () != GLib.DBusMessageType.METHOD_CALL) {
                    return message;
                }

                if (message.get_path () != Constants.WATCHER_PATH ||
                    message.get_interface () != Constants.WATCHER_IFACE ||
                    message.get_member () != "RegisterStatusNotifierItem") {
                    return message;
                }

                var body = message.get_body ();
                if (body == null || body.n_children () < 1) {
                    return message;
                }

                var service = body.get_child_value (0).get_string ();
                var sender = message.get_sender ();

                if (sender != null) {
                    watcher_service.remember_sender (service, sender);
                }

                return message;
            });

            watcher_name_subscription = bus.signal_subscribe (
                "org.freedesktop.DBus",
                "org.freedesktop.DBus",
                "NameOwnerChanged",
                "/org/freedesktop/DBus",
                Constants.WATCHER_NAME,
                GLib.DBusSignalFlags.NONE,
                on_watcher_name_changed
            );

            if (try_own_watcher ()) {
                return;
            }

            attach_to_existing_watcher.begin ();
        }

        ~SniHost () {
            if (bus == null) {
                return;
            }

            if (filter_id != 0) {
                bus.remove_filter (filter_id);
                filter_id = 0;
            }

            if (watcher_name_subscription != 0) {
                bus.signal_unsubscribe (watcher_name_subscription);
                watcher_name_subscription = 0;
            }

            if (owns_watcher) {
                if (watcher_registration_id != 0) {
                    bus.unregister_object (watcher_registration_id);
                    watcher_registration_id = 0;
                }
                try {
                    bus.call_sync (
                        "org.freedesktop.DBus",
                        "/org/freedesktop/DBus",
                        "org.freedesktop.DBus",
                        "ReleaseName",
                        new Variant ("(s)", Constants.WATCHER_NAME),
                        new VariantType ("(u)"),
                        GLib.DBusCallFlags.NONE,
                        -1,
                        null
                    );
                } catch (Error e) {
                    debug ("salayatana: ReleaseName failed: %s", e.message);
                }
            }
        }

        private bool try_own_watcher () {
            if (bus == null || owns_watcher) {
                return owns_watcher;
            }

            try {
                var reply = bus.call_sync (
                    "org.freedesktop.DBus",
                    "/org/freedesktop/DBus",
                    "org.freedesktop.DBus",
                    "RequestName",
                    new Variant ("(su)", Constants.WATCHER_NAME, (uint32) 4),
                    new VariantType ("(u)"),
                    GLib.DBusCallFlags.NONE,
                    1000,
                    null
                );

                var result = reply.get_child_value (0).get_uint32 ();

                // 1 = primary owner, 4 = already owner.
                if (result != 1 && result != 4) {
                    return false;
                }
            } catch (Error e) {
                warning ("salayatana: RequestName(%s) failed: %s", Constants.WATCHER_NAME, e.message);
                return false;
            }

            owns_watcher = true;
            watcher_service = new WatcherService ();
            watcher_service.item_added.connect (on_service_item_added);
            watcher_service.item_removed.connect (on_service_item_removed);

            try {
                watcher_registration_id = bus.register_object (Constants.WATCHER_PATH, watcher_service);
            } catch (Error e) {
                warning ("salayatana: cannot export StatusNotifierWatcher: %s", e.message);
                watcher_service = null;
                owns_watcher = false;
                return false;
            }

            debug ("salayatana: owning %s", Constants.WATCHER_NAME);
            return true;
        }

        private void on_watcher_name_changed (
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

            if (name != Constants.WATCHER_NAME) {
                return;
            }

            var our_name = bus.get_unique_name ();
            if (new_owner == our_name) {
                return;
            }

            if (owns_watcher) {
                owns_watcher = false;

                if (watcher_registration_id != 0) {
                    bus.unregister_object (watcher_registration_id);
                    watcher_registration_id = 0;
                }

                watcher_service = null;
            }

            if (new_owner == "") {
                watcher_proxy = null;

                if (!try_own_watcher ()) {
                    GLib.Timeout.add (500, () => {
                        if (!owns_watcher) {
                            attach_to_existing_watcher.begin ();
                        }
                        return false;
                    });
                }
            } else {
                attach_to_existing_watcher.begin ();
            }
        }

        private async void attach_to_existing_watcher () {
            if (bus == null || owns_watcher || attaching) {
                return;
            }

            attaching = true;

            try {
                try {
                    watcher_proxy = yield new GLib.DBusProxy.for_bus (
                        GLib.BusType.SESSION,
                        GLib.DBusProxyFlags.NONE,
                        null,
                        Constants.WATCHER_NAME,
                        Constants.WATCHER_PATH,
                        Constants.WATCHER_IFACE,
                        null
                    );
                } catch (Error e) {
                    warning ("salayatana: no StatusNotifierWatcher available: %s", e.message);
                    return;
                }

                watcher_proxy.g_signal.connect (on_watcher_signal);

                var registered = watcher_proxy.get_cached_property ("RegisteredStatusNotifierItems");
                if (registered != null && registered.is_of_type (new VariantType ("as"))) {
                    foreach (var registration in registered.dup_strv ()) {
                        add_item (registration);
                    }
                }

                try {
                    yield watcher_proxy.call (
                        "RegisterStatusNotifierHost",
                        new Variant ("(s)", bus.get_unique_name ()),
                        GLib.DBusCallFlags.NONE,
                        1000,
                        null
                    );
                } catch (Error e) {
                    debug ("salayatana: RegisterStatusNotifierHost failed: %s", e.message);
                }
            } finally {
                attaching = false;
            }
        }

        private void on_service_item_added (string registration) {
            add_item (registration);
        }

        private void on_service_item_removed (string registration) {
            remove_item (registration, false);
        }

        private void add_item (string registration) {
            if (registration == "" || items.has_key (registration)) {
                return;
            }

            if (bus == null) {
                return;
            }

            var item = new SniItem (registration, bus);
            items[registration] = item;

            /*
             * Start the proxy/GetAll work from idle, not from the watcher's
             * D-Bus method call. This keeps application registration and
             * panel startup responsive.
             */
            GLib.Idle.add (() => {
                if (items[registration] != item) {
                    return false;
                }

                item.load.begin ((source, result) => {
                    if (!item.load.end (result)) {
                        if (items[registration] == item) {
                            items.unset (registration);
                        }
                        debug ("salayatana: skipping invalid SNI item %s", registration);
                        return;
                    }

                    if (items[registration] != item) {
                        return;
                    }

                    item.vanished.connect (() => remove_item (registration, true));
                    item_added (item);
                });

                return false;
            });
        }

        private void remove_item (string registration, bool notify_watcher) {
            var item = items[registration];
            if (item == null) {
                return;
            }

            items.unset (registration);
            item_removed (item);

            if (notify_watcher && owns_watcher && watcher_service != null) {
                watcher_service.remove_registration (registration);
            }
        }

        private void on_watcher_signal (string? sender_name, string signal_name, Variant parameters) {
            if (parameters.n_children () < 1) {
                return;
            }

            var registration = parameters.get_child_value (0).get_string ();

            switch (signal_name) {
                case "StatusNotifierItemRegistered":
                    add_item (registration);
                    break;
                case "StatusNotifierItemUnregistered":
                    remove_item (registration, false);
                    break;
            }
        }

    }
}
