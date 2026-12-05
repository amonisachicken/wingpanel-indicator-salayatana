# 架构与实现

## 数据流

```text
org.kde.StatusNotifierWatcher
        │ 注册/注销 SNI
        ▼
     SniHost ──> SniItem ──> RootIndicator ──> TrayIndicator（固定 slot）
        │                         │
        │                         ├─ IconUtil：图标/像素图/角标
        │                         └─ MenuView：DBusMenu -> GTK4
        ▼
watcher 服务 / 代理
```

- **SniHost**：拥有或附着 `org.kde.StatusNotifierWatcher`，处理注册、注销、去重和 watcher 接管。
- **SniItem**：单个 SNI 的 D-Bus 代理和属性缓存，所有菜单/属性请求异步执行。
- **RootIndicator**：隐藏的根 indicator，管理固定数量的 `TrayIndicator` slot。
- **TrayIndicator**：一个 panel slot，包含 `Gtk.Overlay` 主图标 + overlay 角标、手势和菜单。
- **MenuView**：把 `com.canonical.dbusmenu` 的 `(ia{sv}av)` 树渲染成 GTK4 `Gtk.Stack` 页面。

## 固定 slot 池

wingpanel 8.0.4 的 `IndicatorBar.remove_indicator()` 在遍历 `Gee.ArrayList` 时删除元素会触发断言并崩溃（SIGABRT）。本项目因此：

- 最多创建 32 个固定 slot；
- 运行时只切换 slot 的 `visible` 和绑定项；
- **从不调用** `Wingpanel.IndicatorManager.deregister_indicator`。

隐藏的 slot 仍然注册，面板加载时不需要动态增删 indicator。

## 启动路径

启动阶段只做低开销工作：

1. `get_indicator()` 返回 `RootIndicator`，不在构造函数里访问 session bus；
2. `SniHost` 在主循环 idle 时创建；
3. SNI 代理的 `GetAll` 也在 idle 中开始；
4. 登录时不预取菜单，只在悬停/打开菜单时按需获取 `GetLayout`。

这样 wingpanel 先绘制面板，SNI 应用慢也不会阻塞启动。

## 菜单

- 根菜单在 `MenuView` 打开时获取，缓存布局；
- `LayoutUpdated` / `ItemsPropertiesUpdated` 会触发刷新，并保留当前子菜单路径和滚动位置；
- 子菜单第一次打开时调用 `AboutToShow(id)`，再按 `GetLayout(id)` 拉取动态子项；如果实现只更新根树，则回退到根 `GetLayout`；
- `Gtk.GestureClick` 右键时显式触发 wingpanel `IndicatorEntry` 的手势，复用面板自己的 popover，而不是再实现一套 popover；
- DBusMenu `Event` 以 fire-and-forget 方式发送。

## 图标

- `IconName` 优先，其次 `IconPixmap`；
- `IconThemePath` 支持 Chromium/Electron 的临时 `status_icon_0.png`，也支持 `hicolor/<size>/apps` 等常见目录；
- `OverlayIconName/Pixmap` 用 `Gtk.Overlay` 叠加在右下角；
- `NeedsAttention` 使用 attention 图标；
- `IconPixmap` 按 SNI 规范的 ARGB32 网络字节序解析。

## 文件结构

| 文件 | 作用 |
| --- | --- |
| `src/Plugin.vala` | `get_indicator()` 入口；隐藏的 `RootIndicator` 管理 slot |
| `src/SniHost.vala` | watcher 服务/代理、项注册/移除、接管 |
| `src/SniItem.vala` | 单个 SNI 的代理和属性缓存 |
| `src/MenuEntry.vala` | DBusMenu 解析与 Event 发送 |
| `src/MenuView.vala` | 菜单树 -> GTK4 控件 |
| `src/TrayIndicator.vala` | slot 图标、overlay、手势、tooltip |
| `src/IconUtil.vala` | 图标名 / `a(iiay)` 像素图 -> `Gtk.Image` |
| `src/DebugLog.vala` | `SALAYATANA_DEBUG` 控制的诊断日志 |
| `tests/TestHost.vala` | 开发用 GTK4 宿主 |
| `tests/ModuleTest.vala` | `GLib.Module` 加载测试 |
| `tests/fake-sni.py` | 假 SNI + DBusMenu 服务 |
| `tests/smoke.sh` | Xvfb + 假 SNI 的冒烟测试 |
