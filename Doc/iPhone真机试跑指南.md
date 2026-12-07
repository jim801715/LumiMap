# LumiMap（拾光地图）iPhone 真机试跑指南

> 适用环境：**只有 Windows 电脑 + iPhone**，没有 Mac。
> 全程零成本：GitHub 公开仓库编译免费，Sideloadly 自签免费。
> 目标：在 iPhone 真机上安装并试跑 LumiMap。

---

## 整体流程

```
Windows 写代码
   ↓ push 到 GitHub
GitHub Actions（云端 Mac）编译出未签名 IPA
   ↓ 下载 IPA
Windows 用 Sideloadly + 你的免费 Apple ID 签名
   ↓ 数据线安装
iPhone 开启开发者模式 → 运行 App
```

**前提准备（3 样）**：

| 准备项 | 说明 |
|---|---|
| GitHub 账号 | 免费注册，https://github.com |
| 一个 Apple ID | 建议**单独注册一个备用号**用于签名，别用主力号 |
| 数据线 | iPhone 连 Windows 电脑用 |

---

## 第 1 步：把项目传到 GitHub

项目目前在 SVN 里，需要复制一份到 Git 仓库。

### 1.1 在 GitHub 创建仓库

1. 打开 https://github.com/new
2. Repository name 填 `LumiMap`
3. 选 **Public**（公开，这样 Actions 编译完全免费不限量）
   - 若必须私有：私有仓库每月约 200 分钟 macOS 编译额度，本项目每月可编译 13–20 次
4. **不要**勾选 "Add a README file" / "Initialize this repository with..."（保持空仓库）
5. 点 Create repository

### 1.2 在 Windows 上传代码

装好 Git（https://git-scm.com/download/win）后，打开 Git Bash 执行：

```bash
cd /e/SVN/SETSP/LumiMap

# 初始化本地 Git 仓库
git init
git add .
git commit -m "Initial LumiMap iOS project"

# 关联远程仓库（把 YOUR_USERNAME 换成你的 GitHub 用户名）
git remote add origin https://github.com/YOUR_USERNAME/LumiMap.git
git branch -M main
git push -u origin main
```

> 若 push 时要求登录：GitHub 已不支持账号密码，需生成 Personal Access Token。
> 路径：GitHub 头像 → Settings → Developer settings → Personal access tokens → Tokens (classic) → Generate new token，勾选 `repo` 权限，把生成的 token 当密码粘贴。

---

## 第 2 步：配置腾讯地图 Key（可选但强烈建议）

没有 Key 也能编译安装，但**地图底图会鉴权失败**（一片空白或提示），照片墙和时间筛选还能验证。想完整体验必须配 Key。

### 2.1 申请 Key

1. 打开 https://lbs.qq.com/dev/console/application/mine ，登录（微信扫码即可）
2. 创建应用 → 平台选 **iOS**
3. **Bundle ID 填 `com.lumimap.app`**（必须和工程一致，否则鉴权失败）
4. 创建后复制 Key

### 2.2 配置到 GitHub Secrets（不要写进代码）

1. 在你的 GitHub 仓库页面 → Settings → Secrets and variables → Actions → New repository secret
2. Name 填 `TENCENT_MAP_KEY`，Value 粘贴你的 Key，点 Add secret

这样 CI 编译时会把 Key 注入源码，仓库里看不到明文。

---

## 第 3 步：触发云端编译

两种方式任选：

**方式 A（推荐）**：在仓库页面点 Actions 标签 → 左侧选 "Build LumiMap IPA" → 右侧点 Run workflow → 选 main 分支 → Run workflow

**方式 B**：打 tag 触发，会自动发布到 Releases

```bash
git tag v1.0.0
git push --tags
```

编译约 10–15 分钟。若失败，点进这次运行看日志——常见原因是 Swift / SDK 签名报错，把日志发我即可。

---

## 第 4 步：下载 IPA

编译成功后：

- **方式 A**：在 Actions 这次运行的页面底部，找到 `LumiMap-unsigned-ipa`，点击下载（需登录 GitHub）
- **方式 B**：仓库 Releases 页面，下载 `LumiMap.ipa`

下载后是 zip 包，解压得到 `LumiMap.ipa`。

> 注意：GitHub Actions 的 artifact 下载链接有时效，建议及时下载；Releases 里的长期有效。

---

## 第 5 步：Windows 上签名并安装

### 5.1 安装 Sideloadly

1. 打开 https://sideloadly.io/ 下载 Windows 版（v0.60+）
2. 安装前先确认：Windows 上**不要**装 Microsoft Store 版的 iTunes 和 iCloud（会冲突）
   - 若已装，卸载后装官网版 iTunes：https://www.apple.com/itunes/download/
3. 安装 Sideloadly，首次启动会自动装 Apple Mobile Device Support 驱动

### 5.2 签名安装

1. iPhone 用数据线连电脑，弹窗点「信任此电脑」，解锁手机
2. 打开 Sideloadly，设备选择你的 iPhone
3. 把 `LumiMap.ipa` 拖进 Sideloadly 窗口
4. 填入 Apple ID 和密码
   - 开了两步验证（2FA）的话，会弹窗要验证码，填收到的验证码
   - 建议用**备用 Apple ID**，别用主力号
5. 点 **Start**，等待日志显示完成
   - 若报 "invalid bundle" 或签名错误，先试勾选高级选项里的 "Change Bundle ID" 换个 ID，或换 AltStore 方案

### 5.3 iPhone 上信任并开启开发者模式（关键，容易漏）

1. 设置 → 通用 → **VPN 与设备管理** → 点你的 Apple ID（Developer App）→ 信任
2. 设置 → 隐私与安全性 → **开发者模式** → 开启 → 按提示重启手机
3. 重启后弹窗点「打开」，输入密码确认

> iOS 16+ 必须开开发者模式，否则自签 App 会闪退。这个入口只在**装过自签 App 之后**才会出现。

---

## 第 6 步：运行验证

打开桌面上的「拾光地图」，检查：

- [ ] App 能启动，界面正常
- [ ] 相册授权弹窗，同意后能扫描照片
- [ ] 有 GPS 的照片点亮在地图上（需 Key 配置成功）
- [ ] 顶部时间筛选可用
- [ ] 点城市标记能展开照片墙
- [ ] 右上角离线地图入口可打开

---

## 常见坑与解决

| 问题 | 原因 | 解决 |
|---|---|---|
| 地图空白/鉴权失败 | Key 没配或 Bundle ID 不匹配 | 检查 Secret 是否配置、腾讯后台 Bundle ID 是否 `com.lumimap.app` |
| 编译失败 | Swift / SDK 版本问题 | 看 Actions 日志，把错误发我 |
| Sideloadly 报证书错误 | Apple ID 异常或 2FA 问题 | 换备用 Apple ID；核对验证码 |
| App 闪退 | 没开开发者模式 | 按 5.3 开启并重启 |
| 7 天后打不开 | 免费签名过期 | 用 Sideloadly 重签一次，**数据不会丢** |
| 装了 3 个自签 App 后装不上 | 免费账号上限 3 个 | 删掉一个旧的，或用付费开发者账号 |

---

## 关于免费的限制（说清楚）

- **7 天有效期**：免费 Apple ID 签的 App 7 天后过期，重签即可，照片和数据都留在手机里不丢。Sideloadly 有后台自动刷新功能，可设置自动续签。
- **最多 3 个自签 App**：免费账号同时只能装 3 个。
- **不能上架 App Store**：上架需 $99/年开发者账号 + 腾讯商业授权（见 README 第六章）。自用试跑完全没问题。
- **腾讯地图授权**：个人非商业使用免费；自用试跑属于此范围。若将来商业化，需办商业授权。

---

## 备选：AltStore 方案

若 Sideloadly 装不上，可换 AltStore：

1. Windows 下载 AltServer：https://altstore.io/
2. 数据线连 iPhone，AltServer → Install AltStore → 选设备 → 输 Apple ID
3. iPhone 上打开 AltStore → My Apps → 左上角 + → 选 IPA 安装
4. AltStore 的优势：电脑和 iPhone 在同一 Wi-Fi 时会自动续签，不用每周手动操作

---

## 更新 App 的流程

以后代码改了，重新编译安装：

```bash
git add .
git commit -m "更新说明"
git push
```

再触发一次 Actions 编译 → 下载新 IPA → Sideloadly 重签安装。重签不会丢数据。
