/*
 * Diagnostics that are useful while developing but should not add noise to
 * the user's journal by default.
 */
namespace Salayatana {
    internal class DebugLog {
        public static bool enabled {
            get {
                var value = GLib.Environment.get_variable ("SALAYATANA_DEBUG");
                return value != null && value != "";
            }
        }

        public static void diagnostic (string message) {
            if (enabled) {
                warning ("%s", message);
            } else {
                debug ("%s", message);
            }
        }
    }
}
