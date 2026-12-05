# 兼容性、已验证应用与限制

## 协议覆盖

- `org.kde.StatusNotifierWatcher`：注册/注销、`RegisteredStatusNotifierItems`、host 注册、watcher 接管。
- `org.kde.StatusNotifierItem`：`IconName`、`IconPixmap`、`IconThemePath`、`OverlayIcon*`、`AttentionIcon*`、`ToolTip`、`Status`、`ItemIsMenu`、`Menu`、`Activate`、`SecondaryActivate`、`ContextMenu`、`Scroll`。
- `com.canonical.dbusmenu`：`GetLayout`、`AboutToShow`、`Event`、`LayoutUpdated`、`ItemsPropertiesUpdated`、`icon-name`/`icon-data`、`children-display`、`toggle-type`/`toggle-state`、`disposition`、`shortcut`、`TextDirection`、`Status`、`IconThemePath`。
- `IconAccessibleDesc` / `AttentionAccessibleDesc` 写入 accessible label。

## 实际验证过的应用

- Chromium/Electron：QQ、飞书、微信、钉钉、百度网盘、星火商店
- Qt：Remmina、VLC、OBS
- Ayatana/libayatana：Remmina
- 输入法：Fcitx5
- 系统：nm-applet、blueman

动态子菜单/菜单图标可以用 qBittorrent、Nextcloud、KeePassXC、CopyQ 这类 Qt 应用继续做候选测试；它们的菜单项数量和懒加载行为因版本而异。

Chromium/Electron 的 `IconThemePath` 和 `status_icon_0.png`、Qt 的动态子菜单、右键菜单、图标角标是重点验证项。

## 明确兼容边界

- 只监听 `org.kde.StatusNotifierWatcher`，不监听旧的 `org.x.StatusNotifierWatcher`。
- 不支持 XEmbed 旧式托盘（Wine、老 Qt/Java 程序等）。Wayland 会话下没有 XEmbed 后备。
- 不做分组、收纳、拖拽排序、图形设置窗口；配置只走文本文件。
- 不做 `AttentionMovieName` 动画；overlay/attention 是静态图标。
- 未实现 Wayland `ProvideXdgActivationToken`；极少数应用点击托盘后可能不会自动前置窗口。

## 已知限制

- 最多 32 个 slot；超出后忽略新项，直到有空闲 slot。
- 动态子菜单优先 `GetLayout(id)`，失败时回退根 `GetLayout`；两者都拿不到子项时少数应用可能显示空菜单。
- `GetLayout` 很慢时第一次打开菜单可能短暂显示 “Loading…”；关闭再打开即可。
- `IconPixmap` 按 SNI 规范 ARGB32 网络字节序解析；极少数应用发送其他字节序时颜色可能不对。
- 菜单文本按纯文本显示，不支持 Pango markup。
- wingpanel 重启后，不监听 watcher 变化的应用不会自动重新注册；需要重启该应用。
- 本插件不能用于 elementary OS 8 的 GTK3 wingpanel，只适用于提供 `wingpanel-9` 的 GTK4 版本。

## 配置原则

当前没有需要调整的图形设置项。未来如果加入配置，只使用文本文件，不引入设置窗口。
