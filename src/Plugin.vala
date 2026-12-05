/*
 * Plugin entry point and the hidden root indicator that owns the SNI host.
 */
namespace Salayatana {
    internal class RootIndicator : Wingpanel.Indicator {
        /*
         * wingpanel 8.0.4's IndicatorBar.remove_indicator() mutates its list
         * while iterating it (Gee abort). A fixed pool of slots lets us show
         * and hide tray items without ever removing an indicator at runtime.
         */
        private const int MAX_SLOTS = 32;

        private SniHost? host = null;
        private Gtk.Box placeholder;
        private Gee.ArrayList<TrayIndicator> slots;
        private Gee.HashMap<string, TrayIndicator> assignments;

        public RootIndicator () {
            Object (code_name: "salayatana-root");

            placeholder = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            placeholder.set_size_request (0, 0);
            slots = new Gee.ArrayList<TrayIndicator> ();
            assignments = new Gee.HashMap<string, TrayIndicator> ();

            visible = false;

            /*
             * Let the panel draw before we touch the session bus. The host
             * still starts in the same main-loop iteration, but after the
             * first redraw work has been queued.
             */
            GLib.Idle.add (() => {
                start_host ();
                return false;
            });
        }

        private void start_host () {
            if (host != null) {
                return;
            }

            var started = GLib.get_monotonic_time ();
            host = new SniHost ();
            host.item_added.connect (on_item_added);
            host.item_removed.connect (on_item_removed);

            var elapsed_ms = (GLib.get_monotonic_time () - started) / 1000;
            if (elapsed_ms > 100) {
                DebugLog.diagnostic ("salayatana: SniHost start took %s ms".printf (elapsed_ms.to_string ()));
            }
        }

        public override Gtk.Widget get_display_widget () {
            return placeholder;
        }

        public override Gtk.Widget? get_widget () {
            return null;
        }

        public override void opened () {
        }

        public override void closed () {
        }

        private void on_item_added (SniItem item) {
            if (assignments.has_key (item.registration)) {
                return;
            }

            TrayIndicator? free_slot = null;
            foreach (var slot in slots) {
                if (slot.is_free) {
                    free_slot = slot;
                    break;
                }
            }

            if (free_slot == null) {
                if (slots.size >= MAX_SLOTS) {
                    warning ("salayatana: no free indicator slot for %s", item.registration);
                    return;
                }

                var slot_index = slots.size;
                free_slot = new TrayIndicator (slot_index);
                slots.add (free_slot);
                Wingpanel.IndicatorManager.get_default ().register_indicator (
                    "salayatana-slot-%d".printf (slot_index),
                    free_slot
                );
            }

            free_slot.set_item (item);
            assignments[item.registration] = free_slot;
        }

        private void on_item_removed (SniItem item) {
            var slot = assignments[item.registration];
            if (slot == null) {
                return;
            }

            assignments.unset (item.registration);
            slot.clear_item ();
        }
    }
}

/*
 * The symbol wingpanel looks up with g_module_symbol().
 */
public Wingpanel.Indicator? get_indicator (Module module, Wingpanel.IndicatorManager.ServerType server_type) {
    if (server_type != Wingpanel.IndicatorManager.ServerType.SESSION) {
        return null;
    }

    debug ("salayatana: activating");

    var started = GLib.get_monotonic_time ();
    var root = new Salayatana.RootIndicator ();
    var elapsed_ms = (GLib.get_monotonic_time () - started) / 1000;

    if (elapsed_ms > 100) {
        Salayatana.DebugLog.diagnostic ("salayatana: plugin init took %s ms".printf (elapsed_ms.to_string ()));
    }

    return root;
}
