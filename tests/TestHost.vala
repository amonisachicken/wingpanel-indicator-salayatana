/*
 * Development-only host: runs the indicator code in a normal GTK4 window so
 * it can be exercised without installing into /usr/lib/wingpanel-9.
 */
public class SalayatanaTestHost : Gtk.Application {
    private Gtk.Box indicator_row;
    private Gtk.Label status_label;
    private Salayatana.RootIndicator? root = null;
    private Gee.HashMap<string, Gtk.Widget> widgets = new Gee.HashMap<string, Gtk.Widget> ();
    private bool auto_opened = false;

    public SalayatanaTestHost () {
        Object (
            application_id: "org.salayatana.TestHost",
            flags: GLib.ApplicationFlags.DEFAULT_FLAGS
        );
    }

    protected override void activate () {
        var window = new Gtk.ApplicationWindow (this) {
            title = "Salayatana test host",
            default_width = 900,
            default_height = 600
        };

        status_label = new Gtk.Label ("Waiting for StatusNotifierItems…");
        status_label.halign = Gtk.Align.START;

        indicator_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        indicator_row.margin_top = 12;
        indicator_row.margin_bottom = 12;
        indicator_row.margin_start = 12;
        indicator_row.margin_end = 12;

        var root_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        root_box.margin_top = 12;
        root_box.margin_bottom = 12;
        root_box.margin_start = 12;
        root_box.margin_end = 12;
        root_box.append (status_label);
        root_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        root_box.append (indicator_row);

        window.child = root_box;
        window.present ();

        Wingpanel.IndicatorManager.get_default ().indicator_added.connect (on_indicator_added);
        Wingpanel.IndicatorManager.get_default ().indicator_removed.connect (on_indicator_removed);

        // Keep the root alive for the lifetime of the test host.
        root = new Salayatana.RootIndicator ();
        root.visible = false;
    }

    private void on_indicator_added (Wingpanel.Indicator indicator) {
        if (indicator.code_name == "salayatana-root") {
            return;
        }

        indicator.notify["visible"].connect (() => {
            if (indicator.visible) {
                add_column (indicator);
            } else {
                remove_column (indicator);
            }
        });

        if (indicator.visible) {
            add_column (indicator);
        }
    }

    private void add_column (Wingpanel.Indicator indicator) {
        if (widgets.has_key (indicator.code_name)) {
            return;
        }

        var display = indicator.get_display_widget ();
        if (display == null) {
            return;
        }

        var column = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        column.add_css_class ("card");
        column.set_size_request (64, -1);

        var icon_holder = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        icon_holder.halign = Gtk.Align.CENTER;
        icon_holder.append (display);
        column.append (icon_holder);

        if (GLib.Environment.get_variable ("SALAYATANA_AUTO_TOOLTIP") != null) {
            GLib.Timeout.add_seconds (2, () => {
                display.trigger_tooltip_query ();
                return false;
            });
        }

        var slot = indicator as Salayatana.TrayIndicator;
        var label_text = indicator.code_name;
        var match_text = indicator.code_name;

        if (slot != null && slot.current_item != null) {
            label_text = slot.current_item.display_name;
            match_text = slot.current_item.id != "" ? slot.current_item.id : slot.current_item.bus_name;
        }

        var name = new Gtk.Label (label_text);
        name.wrap = true;
        name.max_width_chars = 12;
        column.append (name);

        var popover = new Gtk.Popover () {
            autohide = false
        };
        var click = new Gtk.GestureClick ();
        display.add_controller (click);
        click.pressed.connect ((n_press, x, y) => {
            var menu = indicator.get_widget ();
            if (menu == null) {
                return;
            }

            if (popover.get_child () != menu) {
                if (popover.get_child () != null) {
                    popover.set_child (null);
                }
                popover.set_child (menu);
            }

            popover.set_parent (display);
            popover.popup ();
        });

        widgets[indicator.code_name] = column;
        indicator_row.append (column);

        var auto_open_match = GLib.Environment.get_variable ("SALAYATANA_AUTO_OPEN_MATCH");
        var matches = auto_open_match == null || match_text.contains (auto_open_match);

        if (GLib.Environment.get_variable ("SALAYATANA_AUTO_OPEN") != null && !auto_opened && matches) {
            auto_opened = true;
            GLib.Timeout.add (1500, () => {
                var menu = indicator.get_widget ();
                stderr.printf ("auto-open %s menu=%p\n", indicator.code_name, menu);
                stderr.flush ();
                if (menu != null) {
                    // Let the asynchronous DBusMenu fetch finish, similar to
                    // the hover prewarm a real pointer interaction provides.
                    var popup_delay = GLib.Environment.get_variable ("SALAYATANA_NO_DELAY") != null ? 0 : 600;
                    GLib.Timeout.add (popup_delay, () => {
                        popover.set_child (menu);
                        popover.set_parent (display);
                        popover.popup ();
                        stderr.printf ("popped %s\n", indicator.code_name);

                        var auto_click = GLib.Environment.get_variable ("SALAYATANA_AUTO_CLICK");
                        if (auto_click != null) {
                            stderr.printf ("auto-click scheduling %s\n", auto_click);
                            stderr.flush ();
                            GLib.Timeout.add (600, () => {
                                stderr.printf ("auto-click start %s\n", auto_click);
                                stderr.flush ();
                                var target = find_by_label (menu, auto_click);
                                stderr.printf ("auto-click %s -> %p\n", auto_click, target);
                                stderr.flush ();
                                if (target is Gtk.CheckButton) {
                                    var check = (Gtk.CheckButton) target;
                                    check.set_active (!check.active);
                                } else if (target is Gtk.Button) {
                                    ((Gtk.Button) target).clicked ();
                                }
                                return false;
                            });
                        }
                        return false;
                    });
                }
                return false;
            });
        }

        update_count ();
    }

    private void remove_column (Wingpanel.Indicator indicator) {
        var widget = widgets[indicator.code_name];
        if (widget == null) {
            return;
        }

        widgets.unset (indicator.code_name);
        indicator_row.remove (widget);
        update_count ();
    }

    private void update_count () {
        var count = 0;
        var child = indicator_row.get_first_child ();
        while (child != null) {
            count++;
            child = child.get_next_sibling ();
        }

        status_label.label = "StatusNotifierItems: %d".printf (count);
    }

    private Gtk.Widget? find_by_label (Gtk.Widget root, string text) {
        if (root is Gtk.CheckButton) {
            var check = (Gtk.CheckButton) root;
            if (check.label != null && check.label.replace ("_", "") == text) {
                return root;
            }
        }

        if (root is Gtk.Button) {
            var button = (Gtk.Button) root;
            var child = button.get_child ();
            if (child != null && find_by_label (child, text) != null) {
                return root;
            }
        }

        if (root is Gtk.Label) {
            var label = (Gtk.Label) root;
            if (label.label.replace ("_", "") == text) {
                return root;
            }
        }

        var child = root.get_first_child ();
        while (child != null) {
            var found = find_by_label (child, text);
            if (found != null) {
                return found;
            }
            child = child.get_next_sibling ();
        }

        return null;
    }

    private void on_indicator_removed (Wingpanel.Indicator indicator) {
        remove_column (indicator);
    }
}

int main (string[] args) {
    return new SalayatanaTestHost ().run (args);
}
