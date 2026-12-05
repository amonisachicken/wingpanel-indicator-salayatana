/*
 * One wingpanel indicator slot. Slots are created once at plugin load and are
 * never deregistered: wingpanel 8.0.4 crashes in IndicatorBar.remove_indicator
 * if an indicator disappears at runtime, so the plugin reuses a fixed pool of
 * slots instead.
 */
namespace Salayatana {
    internal class TrayIndicator : Wingpanel.Indicator {
        private SniItem? item = null;
        private Gtk.Overlay display;
        private Gtk.Image main_image;
        private Gtk.Image overlay_image;
        private MenuView? menu_view = null;
        private ulong changed_id = 0;
        private ulong menu_changed_id = 0;

        public bool is_free {
            get {
                return item == null;
            }
        }

        public SniItem? current_item {
            get {
                return item;
            }
        }

        public TrayIndicator (int slot_index) {
            Object (code_name: "salayatana-slot-%d".printf (slot_index));

            display = new Gtk.Overlay ();
            display.add_css_class ("salayatana-tray-icon");

            main_image = new Gtk.Image ();
            main_image.pixel_size = Constants.ICON_SIZE;
            display.set_child (main_image);

            overlay_image = new Gtk.Image ();
            overlay_image.pixel_size = Constants.OVERLAY_SIZE;
            overlay_image.halign = Gtk.Align.END;
            overlay_image.valign = Gtk.Align.END;
            overlay_image.add_css_class ("salayatana-overlay-icon");
            overlay_image.visible = false;
            display.add_overlay (overlay_image);

            display.set_has_tooltip (true);
            display.query_tooltip.connect (on_query_tooltip);

            add_gestures ();
            visible = false;
        }

        public void set_item (SniItem new_item) {
            disconnect_item ();

            item = new_item;
            menu_view = null;

            changed_id = item.changed.connect (update_display);
            menu_changed_id = item.menu_changed.connect (on_menu_changed);

            update_display ();
            visible = true;
        }

        public void clear_item () {
            disconnect_item ();

            item = null;
            menu_view = null;

            main_image.set_from_icon_name (null);
            overlay_image.set_from_icon_name (null);
            overlay_image.visible = false;
            display.set_tooltip_text (null);
            visible = false;
        }

        private void disconnect_item () {
            if (item == null) {
                return;
            }

            if (changed_id != 0) {
                item.disconnect (changed_id);
                changed_id = 0;
            }

            if (menu_changed_id != 0) {
                item.disconnect (menu_changed_id);
                menu_changed_id = 0;
            }
        }

        private void on_menu_changed () {
            if (menu_view != null) {
                menu_view.refresh ();
            }
        }

        public override Gtk.Widget get_display_widget () {
            return display;
        }

        public override Gtk.Widget? get_widget () {
            var view = ensure_menu_view ();
            return view;
        }

        public override void opened () {
            if (menu_view != null) {
                menu_view.refresh ();
            }
        }

        public override void closed () {
        }

        private MenuView? ensure_menu_view () {
            if (item == null) {
                return null;
            }

            if (menu_view == null) {
                menu_view = new MenuView (item);
                menu_view.close_requested.connect (() => close ());
            }

            return menu_view;
        }

        private void update_display () {
            if (item == null) {
                return;
            }

            var image = IconUtil.image_from_item (
                item.effective_icon_name,
                item.effective_icon_theme_path,
                item.effective_icon_pixmap,
                Constants.ICON_SIZE
            );

            if (image == null) {
                DebugLog.diagnostic (
                    "salayatana: no icon for %s (name='%s', theme='%s')".printf (
                        item.id,
                        item.effective_icon_name,
                        item.effective_icon_theme_path
                    )
                );
                main_image.set_from_icon_name ("application-x-executable-symbolic");
            } else {
                apply_image (main_image, image, Constants.ICON_SIZE);
            }

            var overlay = IconUtil.image_from_item (
                item.effective_overlay_icon_name,
                item.effective_icon_theme_path,
                item.effective_overlay_icon_pixmap,
                Constants.OVERLAY_SIZE
            );

            if (overlay == null) {
                overlay_image.set_from_icon_name (null);
                overlay_image.visible = false;
            } else {
                apply_image (overlay_image, overlay, Constants.OVERLAY_SIZE);
                overlay_image.visible = true;
            }

            display.set_tooltip_text (item.tooltip_text);
            update_accessibility ();
        }


        /*
         * Wingpanel's IndicatorEntry only opens its popover for button 1.
         * Our right-click gesture has to ask the entry to open it explicitly.
         * The entry is an ancestor named "<code_name>/entry"; emitting its
         * Gtk.GestureClick::pressed is the least invasive way to reuse the
         * panel's own popover, positioning and scrubbing behaviour.
         */
        private bool open_indicator_popover () {
            Gtk.Widget? widget = display.get_parent ();

            while (widget != null) {
                var name = widget.get_name ();
                if (name != null && name.has_suffix ("/entry")) {
                    var controllers = widget.observe_controllers ();
                    for (uint i = 0; i < controllers.get_n_items (); i++) {
                        var controller = controllers.get_item (i) as Gtk.GestureClick;
                        if (controller == null) {
                            continue;
                        }

                        var button = controller.get_button ();
                        if (button != 0 && button != 1) {
                            continue;
                        }

                        GLib.Signal.emit_by_name (controller, "pressed", 1, 0.0, 0.0);
                        return true;
                    }
                }

                widget = widget.get_parent ();
            }

            return false;
        }



        private bool on_query_tooltip (
            int x,
            int y,
            bool keyboard_tooltip,
            Gtk.Tooltip tooltip
        ) {
            if (item == null) {
                return false;
            }

            var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);

            var icon = IconUtil.image_from_item (
                item.effective_tooltip_icon_name,
                item.effective_icon_theme_path,
                item.effective_tooltip_icon_pixmap,
                32
            );
            if (icon != null) {
                box.append (icon);
            }

            var labels = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            var title = new Gtk.Label (item.display_name);
            title.halign = Gtk.Align.START;
            labels.append (title);

            if (item.tooltip_subtitle != "") {
                var subtitle = new Gtk.Label (item.tooltip_subtitle);
                subtitle.halign = Gtk.Align.START;
                subtitle.add_css_class ("dim-label");
                labels.append (subtitle);
            }

            box.append (labels);
            tooltip.set_custom (box);
            return true;
        }

        private void update_accessibility () {
            if (item == null) {
                return;
            }

            var description = item.effective_accessible_desc;
            if (description == "") {
                description = item.display_name;
            }

            display.update_property (Gtk.AccessibleProperty.LABEL, description, -1);
        }

        private void apply_image (Gtk.Image target, Gtk.Image source, int size) {
            var icon_name = source.get_icon_name ();
            var paintable = source.get_paintable ();

            if (icon_name != null) {
                target.set_from_icon_name (icon_name);
            } else if (paintable != null) {
                target.set_from_paintable (paintable);
            }

            target.pixel_size = size;
        }

        private void add_gestures () {
            var click = new Gtk.GestureClick ();
            click.button = 0;
            click.propagation_phase = Gtk.PropagationPhase.CAPTURE;
            display.add_controller (click);

            click.pressed.connect ((n_press, x, y) => {
                if (item == null) {
                    return;
                }

                var button = click.get_current_button ();

                if (button == 2) {
                    item.secondary_activate ((int) x, (int) y);
                    click.set_state (Gtk.EventSequenceState.CLAIMED);
                    return;
                }

                if (button == 3) {
                    var opened = false;
                    if (item.menu_path != "") {
                        opened = open_indicator_popover ();
                    }

                    debug (
                        "salayatana: right click %s menu='%s' popover=%b",
                        item.id,
                        item.menu_path,
                        opened
                    );

                    if (!opened) {
                        item.context_menu ((int) x, (int) y);
                    }

                    click.set_state (Gtk.EventSequenceState.CLAIMED);
                    return;
                }

                if (button == 1 && (item.menu_path == "" || !item.item_is_menu)) {
                    item.activate ((int) x, (int) y);
                    click.set_state (Gtk.EventSequenceState.CLAIMED);
                }
            });

            /*
             * Prewarm the menu on hover so the first click usually finds a
             * fully-built menu. This keeps the popover from being sized
             * before its asynchronous DBusMenu fetch has completed.
             */
            var motion = new Gtk.EventControllerMotion ();
            display.add_controller (motion);
            motion.enter.connect (() => {
                ensure_menu_view ();
            });

            var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES);
            display.add_controller (scroll);
            scroll.scroll.connect ((dx, dy) => {
                if (item == null) {
                    return false;
                }

                if (dy != 0) {
                    item.scroll (dy < 0 ? 1 : -1, "vertical");
                    return true;
                }

                if (dx != 0) {
                    item.scroll (dx < 0 ? 1 : -1, "horizontal");
                    return true;
                }

                return false;
            });
        }
    }
}
