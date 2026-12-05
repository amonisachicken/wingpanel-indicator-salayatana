/*
 * GTK4 representation of a DBusMenu tree.
 *
 * wingpanel hands get_widget() to its own Gtk.Popover, so this widget only
 * needs to be a self-contained menu surface.
 */
namespace Salayatana {
    internal class MenuView : Gtk.Box {
        public signal void close_requested ();

        private SniItem item;
        private GLib.DBusProxy? proxy = null;
        private Gtk.Stack stack;
        private Gtk.ScrolledWindow scroller;
        private ulong proxy_signal_id = 0;
        private string[] menu_icon_paths = {};
        private Gtk.TextDirection menu_direction = Gtk.TextDirection.LTR;
        private string menu_status = "normal";
        private int page_counter = 0;
        private Gee.HashMap<string, Gee.ArrayList<int>> page_paths = new Gee.HashMap<string, Gee.ArrayList<int>> ();
        private Gee.HashSet<string> submenu_refreshing = new Gee.HashSet<string> ();
        private bool refresh_queued = false;
        private bool refreshing = false;

        private static bool css_loaded = false;

        private static void ensure_css () {
            if (css_loaded) {
                return;
            }
            css_loaded = true;

            var display = Gdk.Display.get_default ();
            if (display == null) {
                return;
            }

            var provider = new Gtk.CssProvider ();
            provider.load_from_string (
                ".salayatana-disposition-informative { opacity: 0.85; }\n" +
                ".salayatana-disposition-warning { color: #e5a50a; }\n" +
                ".salayatana-disposition-alert { color: #e01b24; }\n" +
                ".salayatana-menu-notice { outline: 1px solid alpha(currentColor, 0.2); }\n"
            );
            Gtk.StyleContext.add_provider_for_display (
                display,
                provider,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
            );
        }

        public MenuView (SniItem item) {
            ensure_css ();

            Object (
                orientation: Gtk.Orientation.VERTICAL,
                spacing: 0
            );

            this.item = item;

            scroller = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                vscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
                propagate_natural_height = true,
                propagate_natural_width = true,
                min_content_width = 200,
                max_content_width = 420,
                max_content_height = 520
            };
            append (scroller);

            stack = new Gtk.Stack ();
            stack.transition_type = Gtk.StackTransitionType.SLIDE_LEFT_RIGHT;
            stack.vhomogeneous = false;
            stack.add_css_class ("salayatana-menu");

            var loading = new Gtk.Label (_("Loading…"));
            loading.set_size_request (220, 60);
            loading.margin_top = 12;
            loading.margin_bottom = 12;
            loading.margin_start = 12;
            loading.margin_end = 12;
            stack.add_named (loading, "loading");
            stack.set_visible_child_name ("loading");
            scroller.child = stack;

            if (item.cached_layout != null) {
                apply_root (item.cached_layout);
            }

            item.menu_changed.connect (() => {
                if (!get_mapped ()) {
                    return;
                }
                refresh ();
            });

            refresh ();
        }

        private void on_menu_signal (string? sender_name, string signal_name, Variant parameters) {
            switch (signal_name) {
                case "LayoutUpdated":
                case "ItemsPropertiesUpdated":
                    if (get_mapped () && !refresh_queued) {
                        refresh_queued = true;
                        GLib.Timeout.add (80, () => {
                            refresh_queued = false;
                            if (get_mapped ()) {
                                refresh ();
                            }
                            return false;
                        });
                    }
                    break;
            }
        }

        private bool refresh_pending = false;

        public void refresh () {
            if (refreshing) {
                refresh_pending = true;
                return;
            }

            refreshing = true;
            refresh_async.begin ();
        }

        private async void refresh_async () {
            try {
                var new_proxy = yield item.ensure_menu_proxy ();

                if (new_proxy != proxy) {
                    if (proxy != null && proxy_signal_id != 0) {
                        proxy.disconnect (proxy_signal_id);
                        proxy_signal_id = 0;
                    }

                    proxy = new_proxy;

                    if (proxy != null) {
                        proxy_signal_id = proxy.g_signal.connect (on_menu_signal);
                    }
                }

                if (proxy == null) {
                    menu_icon_paths = {};
                    show_message (_("This item has no menu"));
                    return;
                }

                var icon_paths = proxy.get_cached_property ("IconThemePath");
                if (icon_paths != null && icon_paths.get_type_string () == "as") {
                    menu_icon_paths = icon_paths.get_strv ();
                } else {
                    menu_icon_paths = {};
                }

                var direction = proxy.get_cached_property ("TextDirection");
                menu_direction = Gtk.TextDirection.LTR;
                if (direction != null && direction.get_type_string () == "s" &&
                    direction.get_string () == "rtl") {
                    menu_direction = Gtk.TextDirection.RTL;
                }

                var status = proxy.get_cached_property ("Status");
                menu_status = "normal";
                if (status != null && status.get_type_string () == "s") {
                    menu_status = status.get_string ();
                }

                yield DbMenu.about_to_show (proxy, 0);
                var root = yield DbMenu.get_layout (proxy);

                if (root == null) {
                    show_message (_("Could not read this menu"));
                    return;
                }

                item.cache_layout (root);
                apply_root (root);
            } finally {
                refreshing = false;

                if (refresh_pending) {
                    refresh_pending = false;
                    refresh ();
                }
            }
        }

        private void show_message (string text) {
            var new_stack = new Gtk.Stack ();
            new_stack.transition_type = Gtk.StackTransitionType.SLIDE_LEFT_RIGHT;
            new_stack.vhomogeneous = false;
            new_stack.add_css_class ("salayatana-menu");
            new_stack.set_direction (menu_direction);
            if (menu_status == "notice") {
                new_stack.add_css_class ("salayatana-menu-notice");
            }

            var empty = new Gtk.Label (text);
            empty.margin_top = 12;
            empty.margin_bottom = 12;
            empty.margin_start = 12;
            empty.margin_end = 12;
            new_stack.add_named (empty, "empty");
            page_paths.clear ();
            scroller.child = new_stack;
            stack = new_stack;
            resize_popover ();
        }

        private void apply_root (MenuEntry root) {
            var saved_path = new Gee.ArrayList<int> ();
            var visible_name = stack.get_visible_child_name ();

            if (visible_name != null && page_paths.has_key (visible_name)) {
                saved_path.add_all (page_paths[visible_name]);
            }

            var saved_scroll = scroller.vadjustment.value;

            page_paths.clear ();

            var new_stack = new Gtk.Stack ();
            new_stack.transition_type = Gtk.StackTransitionType.SLIDE_LEFT_RIGHT;
            new_stack.vhomogeneous = false;
            new_stack.add_css_class ("salayatana-menu");
            new_stack.set_direction (menu_direction);
            if (menu_status == "notice") {
                new_stack.add_css_class ("salayatana-menu-notice");
            }

            page_counter = 0;
            var root_path = new Gee.ArrayList<int> ();
            var root_page = build_page (root, new_stack, "page-0", "", root_path);
            new_stack.add_named (root_page, "page-0");
            new_stack.set_visible_child_name ("page-0");

            scroller.child = new_stack;
            stack = new_stack;

            if (saved_path.size > 0) {
                restore_path (root, new_stack, saved_path);
            }

            restore_scroll (saved_scroll);
            resize_popover ();
        }

        private void restore_path (MenuEntry root, Gtk.Stack target_stack, Gee.ArrayList<int> path) {
            var entries = new Gee.HashMap<int, MenuEntry> ();
            collect_entries (root, entries);

            var page_name = "page-0";
            var current_path = new Gee.ArrayList<int> ();

            foreach (var id in path) {
                var entry = entries[id];
                if (entry == null || !entry.is_submenu) {
                    break;
                }

                current_path.add (id);
                var new_name = "page-%d".printf (++page_counter);
                var page = build_page (entry, target_stack, new_name, page_name, copy_path (current_path));
                target_stack.add_named (page, new_name);
                target_stack.set_visible_child_name (new_name);
                page_name = new_name;
            }
        }

        private void collect_entries (MenuEntry entry, Gee.HashMap<int, MenuEntry> map) {
            map[entry.id] = entry;

            foreach (var child in entry.children) {
                collect_entries (child, map);
            }
        }

        private Gee.ArrayList<int> copy_path (Gee.ArrayList<int> path) {
            var copy = new Gee.ArrayList<int> ();
            copy.add_all (path);
            return copy;
        }

        private void restore_scroll (double value) {
            GLib.Timeout.add (10, () => {
                var adjustment = scroller.vadjustment;
                var max_value = adjustment.upper - adjustment.page_size;
                adjustment.value = value > max_value ? max_value : value;
                return false;
            });
        }

        private void resize_popover () {
            queue_resize ();
            var parent = get_parent ();
            if (parent != null) {
                parent.queue_resize ();
            }
        }

        private async void open_dynamic_submenu (
            int parent_id,
            Gtk.Stack target_stack,
            string submenu_name,
            string previous_page,
            Gee.ArrayList<int> path
        ) {
            try {
                if (proxy == null) {
                    return;
                }

                yield DbMenu.about_to_show (proxy, parent_id);

                var fresh = yield DbMenu.get_layout_for (proxy, parent_id);

                if (fresh == null || fresh.id != parent_id || fresh.children.size == 0) {
                    var root = yield DbMenu.get_layout (proxy);
                    if (root != null) {
                        fresh = find_entry (root, parent_id);
                    }
                }

                if (fresh == null || target_stack != stack ||
                    target_stack.get_child_by_name (submenu_name) != null) {
                    return;
                }

                /*
                 * Build the page only after the lazy children have arrived.
                 * Unlike replacing a mapped page, adding a fully populated
                 * page lets the popover size itself normally.
                 */
                var page = build_page (
                    fresh,
                    target_stack,
                    submenu_name,
                    previous_page,
                    copy_path (path)
                );
                target_stack.add_named (page, submenu_name);
                target_stack.set_visible_child_name (submenu_name);
                resize_popover ();

            } finally {
                submenu_refreshing.remove (submenu_name);
            }
        }

        private MenuEntry? find_entry (MenuEntry entry, int id) {
            if (entry.id == id) {
                return entry;
            }

            foreach (var child in entry.children) {
                var found = find_entry (child, id);
                if (found != null) {
                    return found;
                }
            }

            return null;
        }

        private Gtk.Widget build_page (
            MenuEntry parent,
            Gtk.Stack target_stack,
            string page_name,
            string previous_page,
            Gee.ArrayList<int> path
        ) {
            page_paths[page_name] = path;

            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            box.set_direction (menu_direction);
            box.add_css_class ("salayatana-menu-page");
            box.margin_top = 6;
            box.margin_bottom = 6;
            box.margin_start = 6;
            box.margin_end = 6;

            if (previous_page != "") {
                var back = make_back_button (target_stack, previous_page);
                box.append (back);
                box.append (make_separator ());
            }

            Gtk.CheckButton? radio_group = null;

            foreach (var entry in parent.children) {
                if (!entry.visible) {
                    continue;
                }

                if (entry.is_separator) {
                    box.append (make_separator ());
                    continue;
                }

                if (entry.is_submenu) {
                    var submenu_name = "page-%d".printf (++page_counter);
                    var button = make_row (entry, true);
                    button.sensitive = entry.enabled;

                    button.clicked.connect (() => {
                        var child_path = copy_path (path);
                        child_path.add (entry.id);

                        if (target_stack.get_child_by_name (submenu_name) != null) {
                            target_stack.set_visible_child_name (submenu_name);
                            return;
                        }

                        /*
                         * Qt/KDE menus often only populate a submenu in
                         * AboutToShow(id). Do not open an empty page first:
                         * fetch the subtree, then add the fully populated page
                         * so the popover can size itself once.
                         */
                        if (entry.children.size == 0 && proxy != null) {
                            if (!submenu_refreshing.contains (submenu_name)) {
                                submenu_refreshing.add (submenu_name);
                                open_dynamic_submenu.begin (
                                    entry.id,
                                    target_stack,
                                    submenu_name,
                                    page_name,
                                    child_path
                                );
                            }
                            return;
                        }

                        var page = build_page (entry, target_stack, submenu_name, page_name, child_path);
                        target_stack.add_named (page, submenu_name);
                        target_stack.set_visible_child_name (submenu_name);
                        resize_popover ();
                    });

                    box.append (button);
                    continue;
                }

                if (entry.is_checkable) {
                    var check = new Gtk.CheckButton.with_label (entry.label);
                    check.use_underline = true;
                    check.sensitive = entry.enabled;
                    check.halign = Gtk.Align.FILL;
                    check.set_direction (menu_direction);
                    check.add_css_class ("menuitem");
                    apply_disposition (check, entry);

                    if (entry.is_radio) {
                        if (radio_group != null) {
                            check.set_group (radio_group);
                        } else {
                            radio_group = check;
                        }
                    }

                    check.active = entry.toggle_state == 1;

                    check.toggled.connect (() => {
                        DbMenu.send_event (proxy, entry.id, "clicked");
                        schedule_refresh ();
                    });

                    box.append (check);
                    continue;
                }

                var button = make_row (entry, false);
                button.sensitive = entry.enabled;
                button.clicked.connect (() => {
                    DbMenu.send_event (proxy, entry.id, "clicked");
                    close_requested ();
                });
                box.append (button);
            }

            if (box.get_first_child () == null) {
                var empty = new Gtk.Label (_("Empty"));
                empty.margin_top = 6;
                empty.margin_bottom = 6;
                empty.margin_start = 6;
                empty.margin_end = 6;
                box.append (empty);
            }

            return box;
        }

        private void schedule_refresh () {
            if (refresh_queued) {
                return;
            }

            refresh_queued = true;
            GLib.Timeout.add (120, () => {
                refresh_queued = false;
                if (get_mapped ()) {
                    refresh ();
                }
                return false;
            });
        }

        private Gtk.Button make_row (MenuEntry entry, bool has_submenu) {
            var button = new Gtk.Button ();
            button.add_css_class ("flat");
            button.add_css_class ("menuitem");
            button.halign = Gtk.Align.FILL;
            apply_disposition (button, entry);

            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            row.set_direction (menu_direction);

            Gtk.Image? icon = null;
            if (entry.icon_name != "") {
                icon = IconUtil.image_from_menu_name (entry.icon_name, menu_icon_paths, 16);
            }

            if (icon == null && entry.icon_data != null) {
                icon = IconUtil.image_from_pixmap (entry.icon_data, 16);
            }

            if (icon != null) {
                row.append (icon);
            }

            var label = new Gtk.Label (entry.label != "" ? entry.label : " ");
            label.use_underline = true;
            label.set_direction (menu_direction);
            label.halign = menu_direction == Gtk.TextDirection.RTL ? Gtk.Align.END : Gtk.Align.START;
            label.hexpand = true;
            label.ellipsize = Pango.EllipsizeMode.END;
            row.append (label);

            if (entry.shortcut.length > 0 && entry.shortcut[0] != "") {
                uint key;
                Gdk.ModifierType modifiers;
                if (Gtk.accelerator_parse (entry.shortcut[0], out key, out modifiers)) {
                    var shortcut_label = new Gtk.Label (Gtk.accelerator_get_label (key, modifiers));
                    shortcut_label.add_css_class ("dim-label");
                    shortcut_label.set_direction (menu_direction);
                    row.append (shortcut_label);
                } else {
                    var shortcut_label = new Gtk.Label (entry.shortcut[0]);
                    shortcut_label.add_css_class ("dim-label");
                    shortcut_label.set_direction (menu_direction);
                    row.append (shortcut_label);
                }
            }

            if (has_submenu) {
                var arrow = new Gtk.Image.from_icon_name ("go-next-symbolic");
                arrow.pixel_size = 16;
                row.append (arrow);
            }

            button.child = row;
            return button;
        }


        private void apply_disposition (Gtk.Widget row, MenuEntry entry) {
            switch (entry.disposition) {
                case "informative":
                case "warning":
                case "alert":
                    row.add_css_class ("salayatana-disposition-" + entry.disposition);
                    break;
            }
        }

        private Gtk.Button make_back_button (Gtk.Stack target_stack, string previous_page) {
            var button = new Gtk.Button ();
            button.add_css_class ("flat");
            button.add_css_class ("menuitem");
            button.halign = Gtk.Align.FILL;

            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var icon = new Gtk.Image.from_icon_name ("go-previous-symbolic");
            icon.pixel_size = 16;
            row.append (icon);

            var label = new Gtk.Label (_("Back"));
            label.halign = Gtk.Align.START;
            label.hexpand = true;
            row.append (label);

            button.child = row;
            button.clicked.connect (() => target_stack.set_visible_child_name (previous_page));
            return button;
        }

        private Gtk.Separator make_separator () {
            var separator = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
            separator.margin_top = 3;
            separator.margin_bottom = 3;
            return separator;
        }
    }
}
