/*
 * Helpers for turning StatusNotifierItem icon data into Gtk.Image widgets.
 */
namespace Salayatana {
    internal class IconUtil {
    public static Gtk.Image? image_from_item (string icon_name, string theme_path, Variant? icon_pixmap, int size) {
        if (icon_name != null && icon_name != "") {
            Gtk.Image? image = null;

            if (icon_name.has_prefix ("/")) {
                image = image_from_file (icon_name, size);
            } else if (theme_path != null && theme_path != "") {
                image = image_from_theme_path (theme_path, icon_name, size);
            }

            if (image == null) {
                image = image_from_name (icon_name, size);
            }

            if (image != null) {
                return image;
            }
        }

        if (icon_pixmap != null) {
            var image = image_from_pixmaps (icon_pixmap, size);
            if (image != null) {
                return image;
            }
        }

        return null;
    }


    private static Gtk.Image? image_from_file (string filename, int size) {
        if (!GLib.FileUtils.test (filename, GLib.FileTest.EXISTS)) {
            return null;
        }

        var image = new Gtk.Image.from_file (filename);
        if (image.get_paintable () == null) {
            return null;
        }

        image.pixel_size = size;
        return image;
    }

    private static Gtk.Image? image_from_theme_path (string theme_path, string icon_name, int size) {
        var names = new Gee.ArrayList<string> ();
        if (icon_name.has_suffix (".png") ||
            icon_name.has_suffix (".svg") ||
            icon_name.has_suffix (".xpm") ||
            icon_name.has_suffix (".ico")) {
            names.add (icon_name);
        } else {
            names.add (icon_name + ".png");
            names.add (icon_name + ".svg");
            names.add (icon_name + ".xpm");
            names.add (icon_name + ".ico");
        }

        var directories = new Gee.ArrayList<string> ();
        directories.add ("");
        directories.add ("hicolor/scalable/apps");
        directories.add ("scalable/apps");

        int[] sizes = { size, 16, 22, 24, 32, 48, 64, 128, 256 };
        foreach (var candidate_size in sizes) {
            if (candidate_size <= 0) {
                continue;
            }

            directories.add ("hicolor/%dx%d/apps".printf (candidate_size, candidate_size));
            directories.add ("%dx%d/apps".printf (candidate_size, candidate_size));
            directories.add ("%dx%d".printf (candidate_size, candidate_size));
            directories.add ("apps/%dx%d".printf (candidate_size, candidate_size));
        }

        foreach (var directory in directories) {
            foreach (var name in names) {
                var filename = directory == ""
                    ? GLib.Path.build_filename (theme_path, name)
                    : GLib.Path.build_filename (theme_path, directory, name);

                var image = image_from_file (filename, size);
                if (image != null) {
                    return image;
                }
            }
        }

        return null;
    }


    public static Gtk.Image? image_from_menu_name (string icon_name, string[] theme_paths, int size) {
        if (icon_name == null || icon_name == "") {
            return null;
        }

        if (icon_name.has_prefix ("/")) {
            var image = image_from_file (icon_name, size);
            if (image != null) {
                return image;
            }
        }

        if (theme_paths != null) {
            foreach (var path in theme_paths) {
                if (path == null || path == "") {
                    continue;
                }

                var image = image_from_theme_path (path, icon_name, size);
                if (image != null) {
                    return image;
                }
            }
        }

        return image_from_name (icon_name, size);
    }

    public static Gtk.Image? image_from_pixmap (Variant pixmap, int size) {
        if (pixmap == null || !pixmap.is_of_type (new VariantType ("(iiay)"))) {
            return null;
        }

        var builder = new VariantBuilder (new VariantType ("a(iiay)"));
        builder.add_value (pixmap);
        var pixmaps = builder.end ();
        return image_from_pixmaps (pixmaps, size);
    }

    public static Gtk.Image? image_from_name (string icon_name, int size) {
        var display = Gdk.Display.get_default ();
        if (display == null) {
            return null;
        }

        if (icon_name.has_prefix ("/")) {
            if (!GLib.FileUtils.test (icon_name, GLib.FileTest.EXISTS)) {
                return null;
            }

            var image = new Gtk.Image.from_file (icon_name);
            image.pixel_size = size;
            return image;
        }

        var theme = Gtk.IconTheme.get_for_display (display);

        if (theme.has_icon (icon_name)) {
            var image = new Gtk.Image.from_icon_name (icon_name);
            image.pixel_size = size;
            return image;
        }

        if (!icon_name.has_suffix ("-symbolic") && theme.has_icon (icon_name + "-symbolic")) {
            var image = new Gtk.Image.from_icon_name (icon_name + "-symbolic");
            image.pixel_size = size;
            return image;
        }

        return null;
    }

    public static Gtk.Image? image_from_pixmaps (Variant pixmaps, int size) {
        if (!pixmaps.is_of_type (new VariantType ("a(iiay)"))) {
            return null;
        }

        if (pixmaps.n_children () == 0) {
            return null;
        }

        Variant? best = null;
        int best_width = 0;
        int best_height = 0;

        for (size_t i = 0; i < pixmaps.n_children (); i++) {
            var candidate = pixmaps.get_child_value (i);
            int width = candidate.get_child_value (0).get_int32 ();
            int height = candidate.get_child_value (1).get_int32 ();

            if (width <= 0 || height <= 0 || width > 1024 || height > 1024) {
                continue;
            }

            if (width * height > best_width * best_height) {
                best = candidate;
                best_width = width;
                best_height = height;
            }
        }

        if (best == null) {
            return null;
        }

        var data = best.get_child_value (2);
        if (data.get_size () < best_width * best_height * 4) {
            return null;
        }

        var bytes = data.get_data_as_bytes ();
        var texture = new Gdk.MemoryTexture (
            best_width,
            best_height,
            Constants.PIXMAP_FORMAT,
            bytes,
            best_width * 4
        );

        var image = new Gtk.Image.from_paintable (texture);
        image.pixel_size = size;
        return image;
    }

    }
}
