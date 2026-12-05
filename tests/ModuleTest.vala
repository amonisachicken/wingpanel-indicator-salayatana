/*
 * Development-only loader test: verifies that the built module exports the
 * get_indicator() entry point and that the returned Wingpanel.Indicator is
 * usable. Run it from the build directory (or pass the module path).
 */
delegate Wingpanel.Indicator? GetIndicatorFunc (GLib.Module module, Wingpanel.IndicatorManager.ServerType server_type);

int main (string[] args) {
    Gtk.init ();

    var path = args.length > 1 ? args[1] : "libsalayatana.so";
    var module = GLib.Module.open (path, GLib.ModuleFlags.LAZY);

    if (module == null) {
        stderr.printf ("cannot open %s: %s\n", path, GLib.Module.error ());
        return 1;
    }

    void* symbol = null;

    if (!module.symbol ("get_indicator", out symbol) || symbol == null) {
        stderr.printf ("get_indicator not found in %s\n", path);
        return 1;
    }

    var get_indicator = (GetIndicatorFunc) symbol;
    var indicator = get_indicator (module, Wingpanel.IndicatorManager.ServerType.SESSION);

    if (indicator == null) {
        stderr.printf ("get_indicator returned null\n");
        return 1;
    }

    print ("loaded %s: %s\n", path, indicator.code_name);

    // Give the SNI host a moment to discover existing items.
    var loop = new GLib.MainLoop ();
    GLib.Timeout.add (2000, () => {
        loop.quit ();
        return false;
    });
    loop.run ();

    return 0;
}
