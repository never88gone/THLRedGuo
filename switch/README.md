# 糖葫芦Haw (THLRedLook) — Nintendo Switch 原生版

基于 **C++17 + Borealis + libmpv + QuickJS + libcurl + mbedTLS** 构建的 Nintendo Switch 原生自制软件（`.nro`），复刻 Flutter / HarmonyOS NEXT / Apple tvOS 的完整观影、数据源、加密解密、离线下载、WebDAV 同步、账号配对与手柄交互体验。

## 环境要求

### 方式一：Docker（推荐，无需污染宿主机）

```bash
cd switch
make docker-switch
```

### 方式二：本机 devkitPro

安装 devkitPro 与依赖包：

```bash
dkp-pacman -S --needed switch-dev switch-curl switch-mbedtls switch-libmpv \
  switch-libjpeg-turbo switch-libpng switch-freetype switch-glad switch-glfw \
  switch-glm switch-deko3d switch-zlib
```

拉取依赖到 `switch/third_party/`：
- `borealis`（`xfangfang/borealis`）
- `quickjs`（`bellard/quickjs`）
- `nlohmann/json.hpp`（`third_party/nlohmann/nlohmann/json.hpp`）

编译：

```bash
cd switch
make switch
```

输出产物：`switch/build-switch/THLRedLookSwitch.nro`。

## 部署到 Switch

将 `THLRedLookSwitch.nro` 复制到 SD 卡：

```
sdmc:/switch/THLRedLook/THLRedLookSwitch.nro
```

运行时数据、缓存、外部 JS 数据源与离线下载目录均位于：

```
sdmc:/switch/THLRedLook/data/
sdmc:/switch/THLRedLook/sources/
sdmc:/switch/THLRedLook/downloads/
sdmc:/switch/THLRedLook/cache/
```

## 手柄按键映射

| 按键 | 主界面 / 详情页 | 播放器 |
| :--- | :--- | :--- |
| 方向键 / 左摇杆 | 焦点导航 | 左右快退/快进 10 秒，上下调节音量 |
| `A` | 确认 / 进入 | 播放 / 暂停（控条显示时确认选项） |
| `B` | 返回上一页 | 隐藏控制条 / 退出播放 |
| `X` | 搜索 / 快捷操作 | 开关弹幕 |
| `Y` | 收藏 / 刷新 | 打开选集抽屉 |
| `L` / `R` | 切换分类 / Tab | 上一集 / 下一集 |
| `ZL` / `ZR` | 翻页 | 减速 / 加速倍速（0.75x ~ 3.0x） |
| `+` | 设置 / 更多 | 切换清晰度 |
| `-` | 切换数据源 | 切换画面填充模式 |
| 触摸屏 | 点击 / 滚动 | 单击显隐控条，双击暂停，左右拖动进度，右侧上下音量，左侧上下亮度，长按 3 倍速 |

## 安全说明

仓库中 `include/core/js/HongguoNativeSigningConfig.hpp` 仅保留空占位符模板，真实签名配置仅在 CI / 本地打包阶段临时注入并于结束后立即还原。
