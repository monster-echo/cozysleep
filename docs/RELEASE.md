# 发布流程（HarmonyOS AppGallery）

> 目标：把 `entry-default-unsigned.hap` 变成 AGC 能上传的签名包，并把商店资料一次备齐。
> §3 的外部动作（证书 / IAP 商品 / 隐私 URL / 备案）不做完，包传上去也过不了审核；§5 只能在真机做。

## 1. 包信息

| 项 | 值 | 位置 |
|---|---|---|
| 应用名 | 治愈睡眠（Cozy Sleep） | `entry/src/main/resources/base/element/string.json` |
| 包名 | `tech.zhongbei.cozysleep` | `AppScope/app.json5` |
| 版本 | `1.0.0` / versionCode `1000000` | 同上 |
| SDK | target `26.0.0`，compatible `6.0.0(20)` | `build-profile.json5` |
| 设备 | phone / tablet / 2in1 | `entry/src/main/module.json5` |
| 包体 | 43 MiB（约 45 MB），音频占 42 MB | 构建产物 |
| IAP 商品 | 非消耗型 `cozysleep_pro_lifetime`，¥18 | `entry/src/main/ets/common/Constants.ets:7` |
| 权限 | INTERNET（仅 IAP）/ KEEP_BACKGROUND_RUNNING / PUBLISH_AGENT_REMINDER / VIBRATE | `module.json5` |

## 2. 构建与签名

### 2.1 未签名包

```bash
./scripts/build.sh            # debug，保留 hilog，模拟器验收用
./scripts/build.sh release    # release
./scripts/build.sh clean      # 看完整编译告警
```

产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`。
仓库不存 `signingConfigs`，签名单独做；证书、p12、p7b 一律放 `.local/signing/`（已 gitignore）。

### 2.2 商店签名（AGC 证书）

1. AGC → 我的应用 → 创建应用，包名必须是 `tech.zhongbei.cozysleep`。
2. 证书管理 → 生成 release 证书（`.cer` + `.p12`）。
3. 编译 profile → 绑定上面的包名与证书，下载 `.p7b`。**profile 与包名、证书绑定，不能跨 App 复用。**
4. 签名并校验：

```bash
SDK=/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/lib
LOCAL=.local/signing

java -jar "$SDK/hap-sign-tool.jar" sign-app \
  -mode localSign -keyAlias <alias> -keyPwd <pwd> \
  -appCertFile "$LOCAL/cozysleep.cer" -profileFile "$LOCAL/cozysleep.p7b" \
  -inFile entry/build/default/outputs/default/entry-default-unsigned.hap \
  -outFile "$LOCAL/cozy-sleep-1.0.0-signed.hap" \
  -signAlg SHA256withECDSA -keystoreFile "$LOCAL/cozysleep.p12" -keystorePwd <pwd> \
  -compatibleVersion 20 -signCode 1

java -jar "$SDK/hap-sign-tool.jar" verify-app \
  -inFile "$LOCAL/cozy-sleep-1.0.0-signed.hap" \
  -outCertChain "$LOCAL/verify-chain.cer" -outProfile "$LOCAL/verify-profile.p7b"
```

`verify: Verify success` 才算能上传。

### 2.3 模拟器验收

模拟器不校验签名，直接装 unsigned 包即可：

```bash
export PATH="/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH"
hdc -t <target> install -r entry/build/default/outputs/default/entry-default-unsigned.hap
hdc -t <target> shell "aa start -a EntryAbility -b tech.zhongbei.cozysleep"
```

## 3. AGC 配置清单

- [ ] 应用创建：包名 `tech.zhongbei.cozysleep`；类目按实际选项选「生活服务 / 工具」，**不要选医疗健康类**（与 §6 口径一致）。
- [ ] IAP：商品 ID `cozysleep_pro_lifetime`，非消耗型，价格 ¥18，提交商品审核。
      价格没同步前 App 显示的是占位文案 `¥18`（`Constants.ets:9`），同步后 Pro 页会自动换成商店价格。
- [x] 隐私政策 <https://auth.zhongbei.tech/legal/cozysleep/privacy>，用户协议 <https://auth.zhongbei.tech/legal/cozysleep/terms>（2026-12-01 自托管，正文以 `docs/legal/` 为准）；
      App 内两份文本随包渲染，不跳浏览器。AGC 版本页仍为「隐私托管」，需人工改成自定义链接。
- [ ] 备案：工信部 App 备案号、主体信息，填到 AGC 对应字段。
- [ ] 隐私声明 / 权限说明：无麦克风、无账号、无广告；数据仅存本机；支付走华为 IAP。
- [ ] 内容分级、年龄分级。

## 4. 商店资料

| 项 | 要求 | 现状 |
|---|---|---|
| 应用图标 | 1024×1024 分层（前景 + 背景） | 已有 `AppScope/resources/base/media/layered_image.json` |
| 品牌图 | 1024 方图 | 已有 `release/logo_1024.png`（本地，不入库） |
| 截图 | 手机 ≥1080×1920，3–5 张；平板 / 2in1 另出一组 | 手机一套 5 张已产出（1320×2232，模拟器），存 `store-screenshots/phone/`（已 gitignore）；平板待出 |
| 应用介绍 | 一句话卖点 + 三段正文 | 待写 |
| 更新说明 | `whatsnew/zh-CN.txt`、`whatsnew/en-US.txt`，各 ≤500 字 | 已有 |
| 关键词 | 白噪音 / 助眠 / 睡眠 / 雨声 / 定时渐弱 | 待写 |

截图按 §7 的流程产出，手机一套五张：首页（播放中）、声音库、混音抽屉、呼吸引导、设置；Pro 页单独一张。

## 5. 真机验收（提审前必须逐项过）

模拟器覆盖不了 IAP、马达、OLED、熄屏长时任务，下面每项都要在真机上做。

- [ ] **飞行模式熄屏 2 小时**：开飞行模式 → 播放 → 熄屏；`hilog -x | grep CozyAudio` 里 `flow=callback`、`underflow` 不增长，无爆音、无断音。
- [ ] **定时渐弱 + 释放后台任务**：设 15 分钟，最后 60 秒听感平滑归零，结束后 1 秒内 `CozyKeepAlive` 注销长时任务、音频焦点释放（再按播放能立刻起）。
- [ ] **耳机拔出 / 蓝牙断开**：播放中拔耳机，应自动暂停（日志 `output device changed headset true -> false`），不切外放。
- [ ] **马达震动**：呼吸页开「闭眼轻震动」，每拍有震动；模拟器只会打 `vibrate skipped`。
- [ ] **OLED 亮度**：床头时钟亮度 0.08，夜间不刺眼也不至于看不见；离开页面亮度恢复。
- [ ] **就寝提醒**：授权通知 → 设 2 分钟后 → 锁屏等通知 → 点击进 App；拒绝通知权限时开关要自动弹回。
- [ ] **沙箱购买 + 恢复购买**：沙箱账号购买 Pro → 解锁全部声音 / 6 轨 / 箱式呼吸；卸载重装 → 恢复购买能找回。
- [ ] **桌面卡片**：长按图标 → 卡片 → 添加 2×2 / 1×2 → 点卡片带 `menuCode=sleepNow` 直接播放。
- [ ] **备份 / 恢复**：导出到本地文件 → 改配方 → 从备份恢复（合并 / 覆盖两种）。

## 6. 审核口径（与实现一致，不能改口）

- 只做「助眠 / 放松」，不宣称治疗失眠或任何医学功效。
- 不申请麦克风，不做梦话 / 鼾声监测；不联网（除 IAP），无账号、无广告、无统计上报。
- 音频全部由 `scripts/gen-sounds.py` 合成，无第三方素材。
- 后台播放只用于环境音，定时结束即停，不整夜挂后台任务。

## 7. 截图流程（可复现）

用一台临时模拟器，避免和别人共用的机器抢前台。以下步骤已实测（1320×2232，五张手机图）。

```bash
export EMU=/Applications/DevEco-Studio.app/Contents/tools/emulator/Emulator
"$EMU" -create "Cozy Shots" -deviceType phone -osVersion "HarmonyOS 7.0.0(26.0.0)" -storage 4 -memory 3
"$EMU" -start "Cozy Shots" -noWindow
export PATH="/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH"
hdc list targets                     # 新端口从 5567 起
hdc -t 127.0.0.1:5567 shell "power-shell wakeup"
hdc -t 127.0.0.1:5567 install -r entry/build/default/outputs/default/entry-default-unsigned.hap
```

冷启动第一次约 1–2 分钟；`~/.Huawei/Emulator/deployed/"Cozy Shots"/Log/qemu.log` 里的 `listen bridge socket port` 就是它占的 hdc 端口。

**先把系统时间调成夜里**（白天截图会显示「早安」，不符合助眠场景）：

```bash
T=127.0.0.1:5567
hdc -t $T shell "aa start -a com.huawei.hmos.settings.MainAbility -b com.huawei.hmos.settings -m phone_settings"
# 系统 → 日期和时间 → 关「自动设置」（点右侧开关）→ 时间设 23:1x → 打开「24 小时制」
hdc -t $T shell "uitest uiInput keyEvent Home"
hdc -t $T shell "aa start -a EntryAbility -b tech.zhongbei.cozysleep"
```

回桌面再启动 App 是必要的：从「设置」直接切回来，状态栏会多一个「◀ 设置」返回胶囊。

**逐张截图**（`shot` 落在 `/tmp/cozy-emu/`）：

```bash
cd cozy-sleep
EMU=$T python3 scripts/emu.py tap "同意并继续"      # 首启隐私弹窗
EMU=$T python3 scripts/emu.py shot 1-home            # 暂停态（默认 30 分钟）
EMU=$T python3 scripts/emu.py tap "30:00"            # 点圆盘开始播放
EMU=$T python3 scripts/emu.py shot 2-home-playing
EMU=$T python3 scripts/emu.py tap "声音库"
EMU=$T python3 scripts/emu.py shot 3-sounds
EMU=$T python3 scripts/emu.py tap "入睡"
EMU=$T python3 scripts/emu.py tap "3 轨"              # 拉起混音抽屉
EMU=$T python3 scripts/emu.py shot 4-mix
EMU=$T python3 scripts/emu.py click 660 300          # 点遮罩关抽屉
EMU=$T python3 scripts/emu.py tap "呼吸"
EMU=$T python3 scripts/emu.py click 660 930          # 点圆盘开始（空闲态是播放图标）
EMU=$T python3 scripts/emu.py shot 5-breathe
EMU=$T python3 scripts/emu.py tap "入睡"
EMU=$T python3 scripts/emu.py click 1240 150         # 右上角齿轮
EMU=$T python3 scripts/emu.py shot 6-settings
```

挑过的图重命名成 `1-home / 2-sounds / 3-mix / 4-breathe / 5-settings` 放进 `store-screenshots/phone/`（目录不入库）。

注意：
- Pro 购买页在模拟器上主按钮是「当前设备不支持内购」，**不能当商店图**，要真机截。
- 床头微光时钟是 Pro 功能，模拟器上会先弹 Pro 抽屉，同样留到真机。
- 改过系统时间后，App 的「睡眠记录」会记下一条当晚记录，属正常；一次性 AVD 无所谓。
- 收尾：`"$EMU" -stop "Cozy Shots" && "$EMU" -delete "Cozy Shots"`，别把临时 AVD 留在机器上。

## 8. 已知限制

- 包体 43 MiB，音频 42 MB：AGC 若要按需下载，属于后续优化，本版全量。
- 2in1 没有全屏布局，床头时钟在 2in1 上保留系统窗框（只压亮度 + 常亮）。
- 模拟器无 IAP、无马达；通知与长时任务行为以真机为准。
- `scripts/check-whatsnew.sh` 依赖 git 仓库（读提交状态），本目录当前未 `git init`，会直接报错；发布前手动核对 `whatsnew/*.txt` ≤500 字。

## 9. CI 发版（GitHub Actions）

`.github/workflows/harmony-release-github-runner.yml`，模板来自播放器项目。

| 触发 | 行为 |
|---|---|
| `v1.0.0` | 构建 + 签名 + GitHub Release 附件 |
| `harmony-v1.0.0` | 同上，并上传 AppGallery（只上传 + 编译 + 写更新说明，提审仍手动） |
| 手动触发 | 只构建 |

- 产物 `cozysleep-<version>.app`；versionCode = `主*1000000 + 次*10000 + 补*100 + run number`。
- 需要仓库 Secrets：`HARMONY_KEYSTORE_P12` / `HARMONY_KEYSTORE_PASSWORD` / `HARMONY_KEY_ALIAS` /
  `HARMONY_KEY_PASSWORD` / `HARMONY_CERTIFICATE_CER` / `HARMONY_PROFILE_P7B`；
  `AGC_CLIENT_ID` / `AGC_CLIENT_SECRET` / `AGC_APP_ID` 缺省时自动跳过 AGC 上传。
- profile 必须绑定 `tech.zhongbei.cozysleep`，不能复用别的应用。
- `whatsnew/*.txt` 会被 `scripts/check-whatsnew.sh` 预检，按字符算 ≤500。
- 本机目录尚未 `git init`；CI 要等仓库推到 GitHub 后才会跑。
