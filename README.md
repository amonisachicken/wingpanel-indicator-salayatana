# Wingpanel Indicator Salayatana

**在现代 wingpanel 上给 SNI 一个家。**

一个面向 **wingpanel-9 / GTK4** 的 StatusNotifierItem（SNI，俗称“托盘图标”）指示器。它不依赖 `libindicator3`、`libappindicator`、`indicator-application` 这些 GTK3 时代的组件，而是直接使用：

- `org.kde.StatusNotifierWatcher`：发现/跟踪托盘项；
- `org.kde.StatusNotifierItem`：读取图标、标题、状态、工具提示，调用 Activate/SecondaryActivate/Scroll；
- `com.canonical.dbusmenu`：读取菜单树，用 GTK4 控件重建菜单。

![TestHost](docs/test-host.png)

## 特性

- 每个 SNI 项在 wingpanel 上显示一个图标，支持 `IconName`、`IconPixmap`、`IconThemePath`，以及 `OverlayIcon` / `NeedsAttention`。
- GTK4 菜单：普通项、分隔线、check/radio、子菜单、动态子菜单、菜单图标、快捷键、RTL。
- 右键显式打开 wingpanel 菜单；`ItemIsMenu == false` 时左键 Activate、右键菜单。
- 固定 slot 池：运行时只切换 `visible`，**从不调用 `deregister_indicator`**，绕过 wingpanel 8.0.4 的 `IndicatorBar.remove_indicator()` 崩溃。
- D-Bus 调用异步执行；登录/启动阶段尽量少做事。
- 跟踪应用退出/重启，自动接管或重新附着 `StatusNotifierWatcher`。
- 自定义 tooltip、accessible description。
- 明确的 KISS 边界：不做分组、收纳、拖拽排序、图形设置窗口；配置只走文本文件。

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

## 快速验证

```bash
# 无头冒烟测试（模块加载 + 假 SNI + 菜单/子菜单）
meson test -C build smoke

# 开发宿主
./build/salayatana-test-host
```

诊断日志默认不写 journal；需要时：

```bash
SALAYATANA_DEBUG=1 ./build/salayatana-test-host
```

完整测试说明见 [docs/testing.md](docs/testing.md)。

## 文档

- [架构与实现](docs/architecture.md)
- [测试与开发工具](docs/testing.md)
- [兼容性、已验证应用与限制](docs/compatibility.md)
- [更新日志](CHANGELOG.md)

## 许可

GPL-3.0-or-later。见 `COPYING`。
