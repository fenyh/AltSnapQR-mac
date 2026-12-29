# AltSnapQR for Mac

macOS 原生截图、置顶贴图与离线二维码识别工具。支持 Apple Silicon，macOS 12 及以上。

[下载 Mac 版（arm64）](https://github.com/fenyh/AltSnapQR-mac/releases/latest/download/AltSnapQR-mac-arm64.zip) · [版本记录](https://github.com/fenyh/AltSnapQR-mac/releases) · [Windows 版](https://github.com/fenyh/AltSnapQR)

## 使用

解压后打开 AltSnapQR.app 后，顶部菜单栏显示二维码取景框图标，不占 Dock 位置。

- 按 ⌥A（Option + A / Alt + A）直接框选，松开鼠标即复制图片并在选区原位置置顶。拖动贴图可以移动，⌘V 可粘贴。
- 在贴图上按住 Shift 拖动可画红色矩形，支持连续标注。右键单击撤销最后一个框。每次画完或撤销都会更新剪贴板。
- 框选中按 Esc 或右键取消，保留原贴图；贴图显示时按 Esc 关闭贴图，剪贴板仍保留图片。每次成功截图只保留最新一张贴图。
- 左键点击图标或双击 Ctrl 打开功能菜单。
- 右键点击图标可退出 AltSnapQR，或选择“隐藏图标，切换到低内存模式”。
- 隐藏后仍可双击 Ctrl 和使用 ⌥A。重新打开 App 即可恢复图标，再右键退出。

连续轻按两次 Ctrl（Control，⌃，两次松开间隔不超过 500 ms），从鼠标处的菜单选择：

- 截图并复制：拖动框选，松开后用 ⌘V 粘贴。
- 截图保存到桌面：以时间戳命名，保存为 PNG。
- 识别二维码并复制：框住完整的单个二维码并留少量白边。结果自动复制，关闭提示后用 ⌘V 粘贴。

按 Esc 取消菜单或截图。若 macOS 提示录屏或桌面文件访问权限，按系统提示为本应用授权。截图由系统 screencapture 完成，扫码和贴图的临时 PNG 在读取后删除，不上传、不自动打开识别出的链接。

## 常驻内存

⌥A 使用系统全局快捷键。两种模式均每 25 ms 检查一次修饰键状态和按键计数以识别双击 Ctrl，不读取键入的文字。短于采样间隔的按键可能被漏掉。扫码灰度图长边不超过 960 像素。

本机空闲时的 Physical footprint：菜单栏模式约 12.5 MiB；低内存模式新增 ⌥A 后实测约 3.23 MiB。后者只常驻 AltSnapQR-watch，菜单和截图进程按需启动。操作期间可能更高。

```sh
vmmap -summary "$(pgrep -x 'AltSnapQR(-watch)?')" | grep footprint
```

## 构建

安装 Apple Command Line Tools 后在当前目录执行 `sh build.sh`。输出本机架构的 App 和 ZIP，使用本地临时签名，未经过 Apple 公证。重新构建后签名可能改变，如已开启录屏权限仍失败，请在系统设置中移除旧授权并重新添加当前 App。更新或移动前请退出旧版。

项目使用 MIT 许可。离线二维码解码采用 quirc，见 quirc/LICENSE。
