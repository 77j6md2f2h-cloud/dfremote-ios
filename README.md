# DF远程控制 · iOS 遥控端（v1.0）

这是「DF远程控制」的 **iOS 遥控端**，原生 SwiftUI 写的，走 IPv6 网络通道，协议和安卓端完全一样（连接串、配对码、点击/滑动、抓屏、联动、限时关 Wi-Fi 都能用）。

**被控端仍然是安卓那台**，安卓代码一行没改，还是用 v12.6 的「DF远程执行」。

---

## 先说清楚 iOS 版能做什么、不能做什么

| 能力 | iOS 遥控端 |
|---|---|
| IPv6 网络通道连安卓被控端 | ✅ |
| 画面 + 点击/长按/滑动 | ✅ |
| 系统三键、唤醒解锁、抓图 | ✅ |
| 点位、联动（多步连按） | ✅ |
| 限时关 Wi-Fi / 立即恢复 | ✅ |
| 蓝牙直连 | ❌ iOS 不允许第三方 App 用经典蓝牙串口 |
| 悬浮窗 | ❌ 系统不允许 |
| 读短信 / 发短信指令 | ❌ 系统不允许第三方 App 读写短信 |

也就是说：**iOS 只用网络通道**，被控端要先开「网络监听」，然后把连接串弄到 iPhone 上粘进来。

---

## 怎么得到 ipa

本机是 Linux，编不出 iOS 包（ipa 是编译产物，需要 macOS 的 Xcode）。所以用 **GitHub Actions 的免费 macOS 机器** 编，产出一个 **未签名 ipa**，你在手机上用巨魔（TrollStore）装。

工程里已经准备好 `project.yml`（XcodeGen 描述）和 `.github/workflows/build.yml`（自动编译脚本），你只要把这一整个文件夹传上 GitHub，它就会自动编。

### 第 1 步：建仓库

手机浏览器或电脑打开 https://github.com ，登录后右上角 `+` → `New repository`：

- Repository name：`dfremote-ios`
- 选 `Private`（也可以 Public，Public 不耗额度）
- 不要勾 Add a README
- 点 `Create repository`

### 第 2 步：把文件传上去（两种办法，选一个）

**办法 A：纯网页传（手机也能做）**

1. 在仓库页点 `Add file` → `Create new file`
2. 文件名一栏直接输入：`.github/workflows/build.yml`（连着斜杠一起输入，GitHub 会自动建目录）
3. 把本工程 `.github/workflows/build.yml` 的内容整个粘进去，点 `Commit changes`
4. 回到仓库首页，点 `Add file` → `Upload files`
5. 把 `project.yml`、`Sources` 文件夹、`Resources` 文件夹、`scripts` 文件夹拖进去（电脑上拖文件夹会整棵带上去）
6. 点 `Commit changes`

**办法 B：用 git（电脑上，最省事，隐藏文件夹不会丢）**

```bash
cd DFRemote-iOS
git init
git add .
git commit -m "init"
git branch -M main
git remote add origin https://github.com/你的用户名/dfremote-ios.git
git push -u origin main
```

有 `.github` 这种隐藏目录时，办法 B 最稳。

### 第 3 步：等它编

1. 仓库顶部点 `Actions`
2. 第一次会让你点一个绿色按钮 `I understand my workflows, go ahead and enable them`
3. 左边选 `build-ipa`，点 `Run workflow` → `Run workflow`（推送代码其实会自动触发，这里是手动补跑）
4. 等 6~10 分钟，变成绿勾
5. 点进这次运行，页面底部 `Artifacts` 里下载 `DFRemote-ipa`，解压得到 `DFRemote-v1.0-unsigned.ipa`

> 私有仓库每月 2000 分钟免费额度，macOS 机器按 10 倍计费，等于 200 分钟，一次构建约 8 分钟 → 大概能编 20 多次。用完了等下个月，或把仓库改成 Public（公开仓库不限额）。

### 编不过怎么办

点进失败的那一步，把红色报错最后 20 行发我，我改代码。几个已知可能：

- **runner 不存在** → 把 `.github/workflows/build.yml` 里的 `macos-latest` 改成 `macos-14` 或 `macos-15`
- **deployment target 不支持**（新版 Xcode 可能不再支持 iOS 15）→ 把 `project.yml` 和 `Sources/Info.plist` 里的 `15.0` 一起改成报错里要求的最低版本
- **XcodeGen 没装上** → 那一行 `brew install xcodegen` 重跑一次通常就好

---

## 装到 iPhone（巨魔）

1. 把 ipa 传到手机：AirDrop、微信文件传输、或者用 `文件` App 存到本机都行
2. 打开 **TrollStore（巨魔）** → 右下角 `+` → `Install IPA File`（或直接从文件 App 长按 ipa → 共享 → TrollStore）
3. 装完桌面就有「DF远程控制」

巨魔装的是永久签名，不会 7 天掉签，也不用电脑。

---

## 连上被控端

1. 安卓被控端：打开「DF远程执行」→ 授权里把 **网络监听** 打开 → 页面上会出现「复制连接串（发给遥控端）」，点它
2. 把这串东西弄到 iPhone（微信发给自己、复制粘贴都行）
3. iPhone 打开 App → 底部 `连接` → 点 `粘贴` → 点 `连接`
4. 顶部圆点变绿、显示「已连接」就成了
5. 回到底部 `开始` 页，点 `抓一张` 看画面

连接串长这样：

```
BTR2|38800|605036|240e:404:6e10:3ee6:8409:40ff:fe2d:de18;240e:541:9a1c:74da:4091:1eff:fe8a:34fa
```

里面有多个 IPv6 地址是正常的——运营商会给一堆，只有一部分能从外网通。App 会把所有地址**同时试**，谁先握手成功用谁，所以不用你手动挑。

---

## 排错

| 现象 | 原因 |
|---|---|
| 8 秒内没连上 | 被控端没开网络监听；或被控端用的不是移动数据（IPv6 一般是蜂窝网才有公网地址）；或被控端系统省电把监听杀了 |
| 配对码不对 | 连接串过期了。被控端点「点我换一个」换配对码后要重新复制连接串 |
| 连上但点不动 | 被控端无障碍服务被系统关了。被控端页面「无障碍」变灰就是这个 |
| 画面一直不来 | 被控端「截屏投屏」权限没给 |
| App 打开说「无法验证开发者」 | 没用巨魔装，用的是系统自签（那种 7 天掉签） |

---

## 目录结构

```
DFRemote-iOS/
├── project.yml                     XcodeGen 工程描述（不用手点 Xcode）
├── Sources/
│   ├── Info.plist
│   ├── Models.swift                点位/联动/连接串解析
│   ├── Store.swift                 本地持久化
│   ├── RemoteClient.swift          网络链路（多地址竞速 + 握手 + 心跳 + 分片收图）
│   ├── Theme.swift                 视觉规范
│   ├── App.swift                   三段式主框架
│   ├── StartView.swift             开始页（画面 + 方向 + 三键）
│   ├── PointsView.swift            点位页 + 联动
│   └── ConnView.swift              连接页 + 限时关 Wi-Fi + 日志
├── Resources/Assets.xcassets/      App 图标
├── scripts/make-ipa.sh             有 Mac 时一条命令出 ipa
└── .github/workflows/build.yml     GitHub Actions 自动编译
```

---

## 有 Mac 的话（不用 GitHub）

装了 Xcode 和 `brew install xcodegen`，进目录跑：

```bash
./scripts/make-ipa.sh
```

同样得到 `DFRemote-v1.0-unsigned.ipa`，巨魔装。
