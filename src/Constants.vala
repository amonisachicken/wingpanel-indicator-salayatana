/*
 * Constants shared by the Salayatana indicator.
 */
namespace Salayatana {
    internal class Constants {
        public const string WATCHER_NAME = "org.kde.StatusNotifierWatcher";
        public const string WATCHER_PATH = "/StatusNotifierWatcher";
        public const string WATCHER_IFACE = "org.kde.StatusNotifierWatcher";

        public const string ITEM_IFACE = "org.kde.StatusNotifierItem";
        public const string ITEM_PATH = "/StatusNotifierItem";
        public const string MENU_IFACE = "com.canonical.dbusmenu";
        public const string NO_MENU_PATH = "/NO_DBUSMENU";

        public const string CODE_PREFIX = "salayatana-";
        public const int ICON_SIZE = 16;
        public const int OVERLAY_SIZE = 8;

        /*
         * SNI IconPixmap data is documented as ARGB32 in network byte order,
         * i.e. the bytes A, R, G, B. GdkMemoryFormat names its components in
         * memory order, so A8R8G8B8 is the matching representation.
         */
        public const Gdk.MemoryFormat PIXMAP_FORMAT = Gdk.MemoryFormat.A8R8G8B8;
    }
}
