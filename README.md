# Wingpanel Indicator Salayatana

一个面向 **wingpanel-9 / GTK4** 的 StatusNotifierItem（SNI，俗称“托盘图标”）指示器。

它不依赖 `libindicator3`、`libappindicator`、`indicator-application` 这些 GTK3 时代的组件，而是直接使用：

- `org.kde.StatusNotifierWatcher`：发现/跟踪托盘项；
- `org.kde.StatusNotifierItem`：读取图标、标题、状态、工具提示，调用 Activate/SecondaryActivate/Scroll；
- `com.canonical.dbusmenu`：读取菜单树，用 GTK4 控件重建菜单。

## 当前功能

- 每个 SNI 项在 wingpanel 上显示一个图标（`IconName`，或 `IconPixmap` 像素图）。
- 点击图标打开 GTK4 菜单：
  - 普通菜单项；
  - 分隔线；
  - check / radio 项；
  - 子菜单（带返回按钮）。
- 菜单项事件通过 DBusMenu `Event(id, "clicked", ...)` 发送给应用。
- 支持 `SecondaryActivate`（中键）和 `Scroll`（滚轮）。
- 跟踪应用退出/重启：`NameOwnerChanged`，自动隐藏/复用面板图标。
- 使用固定 slot 池：运行时只切换 `visible`，**从不调用 `deregister_indicator`**。wingpanel 8.0.4 的 `IndicatorBar.remove_indicator()` 在遍历 `Gee.ArrayList` 时删除元素会触发断言并崩溃（SIGABRT），这个设计绕过该 bug。
- 所有 D-Bus 调用异步执行，避免慢应用把 wingpanel 主循环卡住。
- 启动阶段尽量少做事：`SniHost` 和 SNI 代理加载延后到主循环 idle；登录时不预取菜单，只在悬停/打开菜单时异步获取 `GetLayout` 并缓存。
- `Gio.DBusProxy` 使用 `DO_NOT_AUTO_START`，不会因为代理而自动拉起可激活服务。
- 慢加载/缺图标等诊断日志默认不写入 journal；设置 `SALAYATANA_DEBUG=1` 后以 warning 输出。
- 菜单刷新时保留当前子菜单路径和滚动位置，后台 `LayoutUpdated` 不会把用户弹回根菜单。
- `ItemIsMenu == false`：左键调用 `Activate`，右键打开菜单；`ItemIsMenu == true`：左键打开菜单。
- 读取 SNI 的 `IconThemePath`，支持 Chromium/Electron 应用临时目录里的 `status_icon_0.png`（QQ、飞书等不会再掉到齿轮兜底图标）。
- 首次打开子菜单时调用 `AboutToShow(id)`，并按 `GetLayout(id)` 拉取动态生成的子项；Qt/KDE 应用懒加载的子菜单不会显示为空。
- 菜单项图标支持 `icon-name`（含 DBusMenu `IconThemePath`）和 `icon-data`，Qt 菜单里只用 pixmap 的图标也能显示。
- 主图标支持 `OverlayIconName` / `OverlayIconPixmap` 右下角角标；`NeedsAttention` 时使用 `AttentionIconName/Pixmap` 作为主图标。
- 自定义 tooltip 支持 SNI `ToolTip` 里的图标、标题、副标题；`IconAccessibleDesc` / `AttentionAccessibleDesc` 会写入 accessible label。
- DBusMenu 支持 `TextDirection`（RTL）、`Status`（notice 样式类）、菜单项 `disposition`（informative/warning/alert 样式类）和 `shortcut`（快捷键标签）。
- 右键对任何有菜单的项都会显式打开 wingpanel 菜单，不依赖 wingpanel 自己只处理左键的 `IndicatorEntry` 手势。
- watcher 失效/被替换时自动接管或重新附着，不会因为 `xapp-sn-watcher` 退出而整体失效。
- 自己拥有 `org.kde.StatusNotifierWatcher`；如果系统里已有别的 watcher（例如 `xapp-sn-watcher`），则附着到它并读取 `RegisteredStatusNotifierItems`。
- 图标/标题/工具提示更新（`NewIcon`、`NewTitle`、`NewStatus`、`NewToolTip`、`PropertiesChanged`）。

## 依赖

构建：

- `meson` ≥ 0.58、`ninja`、`valac`
- `wingpanel-9`（提供 `libwingpanel-9`、`wingpanel-9.pc`）
- `gtk4`、`granite-7`、`glib-2.0`、`gio-2.0`、`gee-0.8`

在 CachyOS / Arch 上，当前 `wingpanel 8.0.4` 包已经 cherry-pick 了上游 GTK4 移植，因此提供的是 `wingpanel-9`。elementary OS 8 的 8.0.x 仍是 GTK3 的 `wingpanel`，本插件不能用在那个版本上。

## 构建与安装

```bash
meson setup build --prefix=/usr
ninja -C build
sudo meson install -C build
```

安装后的文件是：

```text
/usr/lib/wingpanel-9/libsalayatana.so
```

> 注意：`meson install` 需要写 `/usr/lib/wingpanel-9`，因此需要 root。也可以用
> `meson install -C build --destdir /tmp/stage` 先看会装到哪里。

重启 wingpanel 让它加载新模块：

```bash
killall io.elementary.wingpanel
```

如果面板没有自动重启，注销再登录一次即可。

卸载：

```bash
sudo rm /usr/lib/wingpanel-9/libsalayatana.so
killall io.elementary.wingpanel
```

## 开发宿主截图

![TestHost](docs/test-host.png)

这是 `salayatana-test-host` 在 Xvfb 中加载真实 SNI 项（nm-applet、Remmina、Fcitx、blueman）并打开测试项菜单的截图；不是 wingpanel 面板本身的截图。

## 开发/验证

项目里带两个开发工具，不会装进系统：

```bash
# 在普通 GTK4 窗口里加载同一套代码，观察 SNI 项和菜单
./build/salayatana-test-host

# 直接 dlopen 构建出的模块，验证 get_indicator 入口和 ABI
cd build && ./salayatana-module-test ./libsalayatana.so
```

另有一个假的 SNI 服务，用来在没有真实应用时测试菜单：

```bash
python3 tests/fake-sni.py
```

它需要 `python-dbus` 和 `python-gobject`（Arch: `python-dbus`、`python-gobject`）。

诊断日志：

```bash
# 默认只走 debug（不写 journal）；设置后把慢加载/缺图标等诊断以 warning 输出
SALAYATANA_DEBUG=1 ./build/salayatana-test-host
```

可用环境变量：

```bash
# 每 2 秒发一次 LayoutUpdated，测试菜单刷新是否保留子菜单
SALAYATANA_FAKE_UPDATE=1 python3 tests/fake-sni.py

# 测试 ItemIsMenu == false 的左键 Activate
SALAYATANA_FAKE_ITEM_IS_MENU=0 python3 tests/fake-sni.py

# 测试 AboutToShow 之后才生成的动态子菜单
SALAYATANA_FAKE_DYNAMIC_SUBMENU=1 python3 tests/fake-sni.py

# 测试菜单 icon-name + IconThemePath、icon-data
mkdir -p /tmp/salayatana-menu-icons
convert -size 16x16 xc:'#2878e6' /tmp/salayatana-menu-icons/menu-icon.png
SALAYATANA_FAKE_MENU_ICONS=1 python3 tests/fake-sni.py

# 测试主图标右下角 OverlayIcon
SALAYATANA_FAKE_OVERLAY=1 python3 tests/fake-sni.py

# 测试 tooltip 图标 / accessible description
SALAYATANA_FAKE_TOOLTIP=1 python3 tests/fake-sni.py

# 测试 RTL、menu Status、disposition、shortcut
SALAYATANA_FAKE_MENU_META=1 python3 tests/fake-sni.py
```

`TestHost` 支持几个环境变量，方便截图/自动化：

```bash
SALAYATANA_AUTO_OPEN=1 \
SALAYATANA_AUTO_OPEN_MATCH=salayatana-test \
SALAYATANA_AUTO_CLICK='Submenu' \
./build/salayatana-test-host

# 不等待菜单预取，测试“第一次点击”的路径
SALAYATANA_NO_DELAY=1 SALAYATANA_AUTO_OPEN=1 \
SALAYATANA_AUTO_OPEN_MATCH=salayatana-test \
./build/salayatana-test-host
```

冒烟测试（需要 `Xvfb`、`dbus-run-session`、`python-dbus`、`python-gobject`）：

```bash
meson test -C build smoke
# 或
./tests/smoke.sh build
```

无头测试可以用 Xvfb：

```bash
Xvfb :99 -screen 0 1280x800x24 &
DISPLAY=:99 GDK_BACKEND=x11 ./build/salayatana-test-host
DISPLAY=:99 import -window root /tmp/host.png
```

## 实现结构

| 文件 | 作用 |
| --- | --- |
| `src/Plugin.vala` | `get_indicator()` 入口；隐藏的 `RootIndicator` 管理所有托盘项 |
| `src/SniHost.vala` | `org.kde.StatusNotifierWatcher` 服务/代理；项注册、移除、去重 |
| `src/SniItem.vala` | 单个 `org.kde.StatusNotifierItem` 的代理和属性缓存 |
| `src/MenuEntry.vala` | `com.canonical.dbusmenu` 的 `GetLayout` 解析与 `Event` 发送 |
| `src/MenuView.vala` | 把菜单树渲染成 GTK4 `Gtk.Box`/`Gtk.Stack` |
| `src/TrayIndicator.vala` | 固定 slot：每个 slot 对应一个当前托盘项（面板图标 + 菜单） |
| `src/IconUtil.vala` | 图标名 / `a(iiay)` 像素图 → `Gtk.Image` |
| `tests/TestHost.vala` | 开发用 GTK4 宿主 |
| `tests/ModuleTest.vala` | 开发用 `GLib.Module` 加载测试 |
| `tests/fake-sni.py` | 假 SNI + DBusMenu 服务 |

## 已知限制

- 只监听 `org.kde.StatusNotifierWatcher`，不监听旧的 `org.x.StatusNotifierWatcher`。
- 不支持 XEmbed 旧式托盘（Wine、老 Qt/Java 程序等）。Wayland 会话下也没有 XEmbed 后备。
- 最多 32 个 slot；超出后会忽略新项，直到有空闲 slot。
- 本项目明确不做分组、收纳、拖拽排序和图形设置界面；配置只走文本文件，保持 KISS。
- 动态子菜单优先用 `GetLayout(id)`；如果应用只更新根树，会回退到根 `GetLayout`。两种方式都拿不到子项时，少数应用仍可能显示空菜单。
- 极少数应用如果 `GetLayout` 很慢，第一次点击仍可能先看到 “Loading…”；关闭再打开即可。
- `IconPixmap` 按 SNI 规范的网络字节序 ARGB32 解析（`Gdk.MemoryFormat.A8R8G8B8`）；极少数应用如果发送的是别的字节序，颜色可能不对。
- 菜单文本按纯文本显示，不支持 Pango markup；菜单图标已支持 `icon-name` / `icon-data`。
- Overlay 和 attention 图标是静态的；明确不做 `AttentionMovieName` 动画。
- 未实现 Wayland `ProvideXdgActivationToken`；极少数应用点击托盘后可能不会自动前置窗口。

## 许可

GPL-3.0-or-later。见 `COPYING`。
