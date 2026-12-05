# Changelog

## 0.2.0 — 2026-12-05

首个公开发布版本。

- StatusNotifierItem / DBusMenu 托盘图标支持（wingpanel-9 / GTK4）。
- 固定 slot 池，规避 wingpanel 8.0.4 的 `remove_indicator()` 崩溃。
- Electron/Chromium `IconThemePath`、`IconPixmap`、菜单 `icon-data` 图标。
- 右键显式打开 wingpanel 菜单；`ItemIsMenu == false` 左键 Activate、右键菜单。
- 动态子菜单（`AboutToShow(id)` + `GetLayout(id)`）。
- Overlay/attention 图标、自定义 tooltip、accessible description。
- DBusMenu RTL、menu Status、disposition、shortcut。
- watcher 接管/回退和异步 D-Bus 加载。
- 无头冒烟测试：`meson test -C build smoke`。
- 诊断日志通过 `SALAYATANA_DEBUG=1` 打开。
