# 站起来 · StandUpBuddy

我写了个站立提醒辅助器。闹钟响了，手一滑就能关掉。这个小工具会等我真的站起来，才开始计时。站满一分钟，还有烟花和掌声。

**[下载 Mac 安装包（DMG）](https://github.com/louislili/StandUpBuddy/releases/latest/download/StandUpBuddy-Mac.dmg)　·　[下载 Windows 预览版（EXE）](https://github.com/louislili/StandUpBuddy/releases/latest/download/StandUpBuddy-Windows-Setup.exe)**

[看 4 分 09 秒实拍演示](https://www.douyin.com/video/7725008968677887242) · [路一TV 的抖音主页](https://www.douyin.com/user/MS4wLjABAAAARyKh_W-ahMmF08jLosvVbXFNfW57rklTDcFTyrgWfKr53T71f7JGLjNq5tQBGvw6) · [所有版本和校验文件](https://github.com/louislili/StandUpBuddy/releases)

| | Mac 正式版 | Windows 预览版 |
|---|---|---|
| 运行环境 | macOS 14 或更高版本，Apple 芯片 | Windows 10 / 11，建议使用新版 Edge |
| 提醒方式 | 菜单栏倒计时 | 保持应用窗口打开 |
| 站立识别 | Apple Vision，本机处理 | MediaPipe，本地模型，另有手动计时 |
| 玩法 | 1 至 6 人独立评分、分档礼花、掌声 | 单人计时、提示音、彩纸庆祝 |

视频中演示的是 Mac 版。Windows 版已测试模型离线加载、姿态判断和计时逻辑，尚未在 Windows 真机验证安装和摄像头。两个安装包均未使用商业发行证书签名，Mac 版未做 Apple 公证，系统可能提示无法验证开发者。

## 第一次使用

### Mac

1. 打开 DMG，把 StandUpBuddy 拖入「应用程序」，然后启动。
2. 点菜单栏的站立图标，选「立即开始一次站立监督」，允许相机权限。
3. 坐好后再起身。默认每 30 分钟提醒一次，想跟视频里一样每小时一次，可以在设置里改成 60 分钟。按 Control + Q 随时退出。

### Windows

1. 运行安装程序，从桌面或开始菜单打开 StandUpBuddy。应用用 Edge 打开本地页面，模型已包含在安装包里。
2. 选好提醒间隔，保持窗口打开。点击「开始站立挑战」，允许摄像头访问，坐稳约两秒，再站起来。
3. 没有摄像头时可以选「手动计时」。关闭窗口即停止提醒。可从 Windows 的「已安装的应用」中卸载。

## 怎样更容易被识别

让摄像头在坐着和站着时都能看到双肩。如果一起身就出画，先把电脑往远处挪一点。中途坐下会暂停累计，重新站好再接着计时。姿态得分仅供娱乐。

<img src="docs/result.png" width="285" alt="Mac 版单人站立挑战 SSS 结算示例">

两个版本都在设备上分析摄像头画面，正常使用时不录像、不上传视频。Windows 手动模式不需要摄像头。

## 从源码构建

Mac 需要 macOS 14 及以上和 Swift 5.9 或更新版本。构建产物在 build/StandUpBuddy.app。

```sh
swift test
./Scripts/build_app.sh
hdiutil create -volname StandUpBuddy -srcfolder build -format UDZO StandUpBuddy-Mac.dmg
```

Windows 安装包可跨平台构建。准备 Node.js、curl 和 NSIS，将 makensis 加入 PATH。首次构建会下载并校验模型。输出在 dist 目录。

```sh
cd Windows
npm ci --ignore-scripts
node test.cjs
node build.mjs
```

- [计时、评分与多人规则](Sources/StandUpCore)
- [Mac 界面和相机服务](Sources/StandUpBuddy)
- [Windows 版源码与安装脚本](Windows)
- [反馈问题或分享改造](https://github.com/louislili/StandUpBuddy/issues)

## 路一TV

大家好，我是小路。这个项目从一个小问题开始，怎么让我愿意离开椅子一分钟？后来同事也加入了，我们开始比谁站得更标准。如果你改出了新玩法，欢迎发给我看。

抖音号 **cleancleanmic** · [我写了个站立提醒辅助器](https://www.douyin.com/video/7725008968677887242) · [另一部用代码画的动画《两只猫开了家月嫂公司》](https://www.douyin.com/video/7724245998465223970)

项目源码采用 [MIT 许可证](LICENSE)。Windows 安装包中的 MediaPipe 组件和模型见[第三方说明](Windows/NOTICE.txt)与[许可证](Windows/Apache-2.0.txt)。
