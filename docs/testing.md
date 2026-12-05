# 测试与开发工具

## 构建

```bash
meson setup build --prefix=/usr
ninja -C build
```

## 冒烟测试

`meson test` 会调用 `tests/smoke.sh`，在隔离的 D-Bus session + Xvfb 下：

1. 用 `GLib.Module` 加载 `libsalayatana.so`；
2. 启动假 SNI 服务；
3. 启动 TestHost；
4. 自动打开假项菜单并进入 `Submenu`，检查子菜单按钮存在。

```bash
meson test -C build smoke
```

依赖：`Xvfb`、`dbus-run-session`、`python-dbus`、`python-gobject`。

也可以直接运行：

```bash
./tests/smoke.sh build
```

## 开发宿主

```bash
# 普通 GTK4 窗口，加载同一套代码
./build/salayatana-test-host

# 直接 dlopen 构建出的模块，验证 ABI
cd build && ./salayatana-module-test ./libsalayatana.so
```

TestHost 支持自动打开/点击，便于截图和手动回归：

```bash
SALAYATANA_AUTO_OPEN=1 \
SALAYATANA_AUTO_OPEN_MATCH=salayatana-test \
SALAYATANA_AUTO_CLICK='Submenu' \
./build/salayatana-test-host
```

`SALAYATANA_AUTO_OPEN_MATCH` 匹配 item id；`SALAYATANA_AUTO_CLICK` 按菜单文本查找按钮。

## 假 SNI 服务

```bash
python3 tests/fake-sni.py
```

它需要 `python-dbus` 和 `python-gobject`（Arch: `python-dbus`、`python-gobject`）。

可用环境变量：

| 变量 | 作用 |
| --- | --- |
| `SALAYATANA_FAKE_UPDATE=1` | 每 2 秒发一次 `LayoutUpdated` |
| `SALAYATANA_FAKE_ITEM_IS_MENU=0` | 测试 `ItemIsMenu == false` 的左键 Activate |
| `SALAYATANA_FAKE_DYNAMIC_SUBMENU=1` | `AboutToShow(5)` 后才生成子菜单项 |
| `SALAYATANA_FAKE_MENU_ICONS=1` | 菜单 `icon-name` + `IconThemePath`、`icon-data` |
| `SALAYATANA_FAKE_OVERLAY=1` | 主图标右下角 overlay |
| `SALAYATANA_FAKE_TOOLTIP=1` | tooltip 图标 / accessible description |
| `SALAYATANA_FAKE_MENU_META=1` | RTL、menu Status、disposition、shortcut |

菜单图标测试需要：

```bash
mkdir -p /tmp/salayatana-menu-icons
convert -size 16x16 xc:'#2878e6' /tmp/salayatana-menu-icons/menu-icon.png
SALAYATANA_FAKE_MENU_ICONS=1 python3 tests/fake-sni.py
```

## Xvfb

没有真实桌面时：

```bash
Xvfb :99 -screen 0 1280x800x24 &
DISPLAY=:99 GDK_BACKEND=x11 ./build/salayatana-test-host
DISPLAY=:99 import -window root /tmp/host.png
```

## 诊断日志

默认慢加载、缺图标、插件初始化耗时等只走 `debug`，不写 journal。设置：

```bash
SALAYATANA_DEBUG=1 ./build/salayatana-test-host
```

会话级启用可在 `~/.config/environment.d/salayatana.conf` 临时写：

```bash
SALAYATANA_DEBUG=1
```

注销/登录后 wingpanel 会继承；排查完删除即可。
