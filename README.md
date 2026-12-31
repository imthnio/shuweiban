<p align="center">
  <img src="assets/icon.png" width="128" alt="shuweiban icon"/>
</p>

<h1 align="center">shuweiban</h1>

<p align="center">精简版 macOS 原生数位板驱动，通用架构（<code>arm64 + x86_64</code>），支持 macOS 13.0 及以上系统。仅保留数位板核心输入功能，无冗余常驻组件或设置中心。</p>

## 功能特性

- **轻量常驻**：以菜单栏小程序运行（`/Applications/shuweiban.app`），无多余后台进程。
- **多型号支持**：内置 86 条 USB 设备记录（含 6 条需跳过的触控接口）（`VID 0x056A`），覆盖 `CCT`、`GD16`、`GD20`、`UD`/`UD-LE` 四类协议，并含未知型号自动推断回退。
- **完整笔输入**：绝对坐标映射、压感、倾斜（依硬件能力声明）、笔身侧键（右键/中键）、橡皮擦识别、实时键盘修饰键保留、双击容差与屏幕边缘防丢失钳制。
- **日常体验**：支持多显示器切换、「全屏映射 / 保持比例」切换、USB 热插拔与拔出时自动释放按键、系统睡眠唤醒后自动恢复数位板模式、单实例锁与用户会话切换。
- **冲突处理**：v1.0.7 起安装只清理本驱动的旧版本。如果出现重复输入或初始化失败，请先退出其他数位板驱动，再从菜单栏选择「重新初始化数位板」。此前版本禁用的第三方服务不会自动恢复。

## 安装与首次授权

1. 下载 [shuweiban-1.0.7.pkg](https://github.com/imthnio/shuweiban/releases/download/v1.0.7/shuweiban-1.0.7.pkg)，可对照 [发布页](https://github.com/imthnio/shuweiban/releases/tag/v1.0.7) 校验 SHA-256。应用使用临时签名，安装包没有 Developer ID 签名或公证，macOS 可能阻止打开。
2. 双击安装包完成安装；驱动会注册为登录项（「系统设置 → 通用 → 登录项 → 登录时打开」中显示带数位板图标的 shuweiban），并尝试在当前用户会话启动。若菜单栏没有数位板图标，请从「应用程序」打开 shuweiban。两项权限齐全后才会接管数位板。
3. **首次授权（macOS 26 及更早版本）**：受 macOS 系统安全保护（SIP）限制，安装包无法静默勾选系统隐私开关。安装完成后驱动会**自动将自身注册进权限列表并跳转到系统设置**：
   - 在自动打开的「系统设置 → 隐私与安全性 → **辅助功能**」中开启「shuweiban」开关；
   - 开启后驱动会**自动跳转**到「**输入监控**」，再开启「shuweiban」开关即可。
   - 两项均开启后无需手动点 `+`，也无需重启电脑即可正常使用。
   - 如果「辅助功能」中的开关已显示开启但仍无法使用（例如旧版本升级后），请将该开关**关闭后重新打开**，以刷新系统的事件发送授权；随后再确认「输入监控」中的开关已开启。
4. **首次授权（macOS 27.3 及更高版本）**：原「辅助功能」权限已更名为「**系统与App保护覆盖**」，且系统不再允许 App 自己弹窗请求授权，必须手动添加：
   - 打开「系统设置 → 隐私与安全性 → **系统与App保护覆盖**」，点列表下方的 `+`，选择「shuweiban」；
   - 在随后弹出的对话框里选择「**覆盖系统保护**」（即“控制整台 Mac 和所有 App”），逐条确认五条警告后点「允许系统与App保护覆盖」，再按提示输入密码或触控 ID；
   - 如果列表里已有「shuweiban」但只显示「1个App」，说明之前添加时选了「选取App」——请选中它点 `−` 移除，再按上面的步骤用 `+` 重新添加并选「覆盖系统保护」；
   - 然后到「隐私与安全性 → **输入监控**」确认「shuweiban」的开关已打开；如果它本来就开着但仍提示未授权（旧版本升级后授权记录失效），请选中该条目点 `−` 移除，再点 `+` 把「shuweiban」重新加回来并打开开关。
   - 从 v1.0.3 起，App 的签名要求（designated requirement）固定为 bundle identifier，不再随每次构建的 cdhash 变化，升级后请以菜单栏显示的实际授权状态为准。
5. **从旧版（数位板驱动.app / v1.0.3 及更早）升级**：安装 `shuweiban.pkg` 会自动停止旧进程并移除旧的 `数位板驱动.app`；新应用沿用同一 bundle identifier（`com.tablet.driver`），已授予的权限通常直接延续，无需重新授权。
6. **从 v1.0.5 及更早版本升级**：v1.0.6 起不再安装 `/Library/LaunchAgents/com.tablet.driver.plist`（旧版在「后台 App 活动」中只显示通用 `exec` 图标）。安装时会自动移除旧的后台代理，改由应用自身注册为登录项，因此「登录项」里显示的是带数位板图标的 shuweiban；升级后可在菜单栏检查权限状态。

## 设备兼容性

- 本次使用 CTL-472 检查 USB 枚举与接口筛选。其他型号主要通过报告回放验证，未逐一实机测试。每次驱动一台设备。
- 部分 UD/UD-LE 报告没有可确认的独立按键字段。驱动优先保留完整压力值，避免重压时触发右键或切换橡皮擦，这类报告的部分侧键或橡皮擦功能受限。
- DTC-133 与 DTH-135 的扩展报告格式参照 [OpenTabletDriver 的 Wacom 配置](https://github.com/OpenTabletDriver/OpenTabletDriver/tree/master/OpenTabletDriver.Configurations/Configurations/Wacom)和[报告解析说明与实现](https://github.com/OpenTabletDriver/OpenTabletDriver/tree/master/OpenTabletDriver.Configurations/Parsers/Wacom)。

## 诊断与卸载

- 非破坏性设备探测：
  ```bash
  "/Applications/shuweiban.app/Contents/MacOS/shuweiban" --probe
  ```
  注意：输入监控权限按“当前调用进程”判定。从终端运行 `--probe` 时权限归属于终端，输出中的 `permissions`/`hid_manager_open` 不代表已安装驱动进程的授权状态（设备枚举与型号识别仍可正常查看）。
- 完全卸载：
  ```bash
  sudo "/Applications/shuweiban.app/Contents/Resources/uninstall.sh"
  ```

## 从源码构建

需要 macOS Command Line Tools（含 `clang`、`swift`、`pkgbuild`、`productbuild`）：

```bash
chmod +x scripts/build_pkg.sh
./scripts/build_pkg.sh
```

构建脚本会自动生成图标、编译并运行单元测试、编译通用架构二进制、进行临时签名（ad-hoc signing，designated requirement 固定为 `identifier "com.tablet.driver"`），给安装包附加数位板图标，并输出安装包到 `build/shuweiban.pkg`。也可传入自定义输出路径，例如 `./scripts/build_pkg.sh "$HOME/Desktop/shuweiban.pkg"`。


构建会运行协议、映射、Quartz 事件、权限状态和安装脚本检查。若连接了 CTL-472，可另外运行以下测试。编译参数将模式写入和桌面事件替换为测试函数，保留实际 HID 枚举，并模拟模式切换失败和睡眠唤醒。

```bash
mkdir -p build
clang -Wall -Wextra -Werror -O1 -fobjc-arc -Isrc \
  -DIOHIDDeviceSetReport=recordMode -DCGEventPost=discardEvent \
  src/*.c src/EventPoster.m src/HIDManager.m tests/hid_smoke.m \
  -framework Cocoa -framework IOKit -framework ApplicationServices -o build/hid_smoke
./build/hid_smoke
```
