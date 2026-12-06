# 发布流程（HarmonyOS AppGallery）

> 目标：把 `entry-default-unsigned.hap` 变成 AGC 能上传的签名包，并把商店文案、合规说明与真机验收一次备齐。
> 商店直接复制取用的全套文案、关键词、对比表与审核说明见 [STORE.md](STORE.md)。

## 1. 包信息

| 项 | 值 | 位置 |
|---|---|---|
| 应用名 | 治愈睡眠（Cozy Sleep） | `AppScope/resources/base/element/string.json` |
| 包名 | `tech.zhongbei.cozysleep` | `AppScope/app.json5` |
| 版本 | `1.1.0` / versionCode `1001000` | `AppScope/app.json5` |
| SDK | target `26.0.0`，compatible `6.0.0(20)` | `build-profile.json5` |
| 设备 | phone / tablet / 2in1 | `entry/src/main/module.json5` |
| 包体 | 约 43 MiB（音频占 42 MB） | 构建产物 |
| IAP 商品 | 非消耗型 `cozysleep_pro_lifetime`，¥18 | `entry/src/main/ets/common/Constants.ets:7` |
| 桌面入口 | 3 个快捷菜单（`shortcuts_config.json`）+ 3 款卡片（`1×2 / 2×2 / 2×4`） | `entry/src/main/resources/base/profile/` |
| 权限 | `INTERNET`（仅 IAP 与可选 WebDAV）/ `KEEP_BACKGROUND_RUNNING` / `PUBLISH_AGENT_REMINDER` / `VIBRATE` | `entry/src/main/module.json5` |

## 2. 发布前自动门禁（全部必须 0 退出码）

```bash
./scripts/check-sounds.py                           # 校验 42 段循环音 + 4 段呼吸提示音与 manifest 一致
./scripts/check-whatsnew.sh                         # 校验 whatsnew/{zh-CN,en-US}.txt ≤500 字与 JSON 载荷
./tests/run.sh                                      # 宿主机纯 TS 逻辑单测（周期推算、睡眠指数、放松清单、CSV、呼吸节拍、口令、同步）
./scripts/audit-contrast.sh --fail-on-hardcoded     # WCAG 2.2 对比度全对通过 + 0 硬编码色值
./scripts/build.sh debug                            # Debug HAP 构建校验
./scripts/build.sh release                          # Release HAP 构建校验
```

## 3. 构建与商店签名

### 3.1 未签名包

```bash
./scripts/build.sh            # debug，保留 hilog，模拟器验收用
./scripts/build.sh release    # release
./scripts/build.sh clean      # 清理后看完整编译告警
```

产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`。
仓库不存 `signingConfigs`，签名单独做；证书、p12、p7b 一律放 `.local/signing/`（已 gitignore）。

### 3.2 商店签名（AGC 证书）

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
  -outFile "$LOCAL/cozy-sleep-1.1.0-signed.hap" \
  -signAlg SHA256withECDSA -keystoreFile "$LOCAL/cozysleep.p12" -keystorePwd <pwd> \
  -compatibleVersion 20 -signCode 1

java -jar "$SDK/hap-sign-tool.jar" verify-app \
  -inFile "$LOCAL/cozy-sleep-1.1.0-signed.hap" \
  -outCertChain "$LOCAL/verify-chain.cer" -outProfile "$LOCAL/verify-profile.p7b"
```

`verify: Verify success` 才算能上传。

## 4. AGC 配置清单与商店资料

全套可直接复制粘贴的上架文案见 [STORE.md](STORE.md)：

- [ ] 应用创建：包名 `tech.zhongbei.cozysleep`；类目选 `生活服务 > 健康生活`（备选 `工具 > 效率`），**不要选医疗健康类**。
- [ ] IAP：商品 ID `cozysleep_pro_lifetime`，非消耗型，价格 ¥18，提交商品审核。
- [x] 隐私政策 <https://auth.zhongbei.tech/legal/cozysleep/privacy>，用户协议 <https://auth.zhongbei.tech/legal/cozysleep/terms>（正文以 `docs/legal/` 为准，改完执行 `./scripts/sync-legal.sh` 同步至 `rawfile/legal/`）。
- [ ] 备案：工信部 App 备案号、主体信息填到 AGC 对应字段。
- [ ] 隐私声明 / 权限说明：按 `docs/STORE.md` §5 填写（无麦克风、无账号、无广告、默认仅存本机）。
- [ ] 应用审核说明：将 `docs/STORE.md` §7 模板粘贴至 AGC「版本信息 - 应用审核信息」。
- [ ] 更新说明：`whatsnew/zh-CN.txt`、`whatsnew/en-US.txt`（均 ≤500 字符）。

## 5. 真机验收（提审前必须逐项过）

模拟器覆盖不了 IAP、马达、OLED、熄屏长时任务，下面每项都要在真机上做：

- [ ] **飞行模式熄屏 2 小时**：开飞行模式 → 播放 → 熄屏；`hilog -x | grep CozyAudio` 里 `flow=callback`、`underflow` 不增长，无爆音、无断音。
- [ ] **定时渐弱 + 释放后台任务**：设 15 分钟，最后 60 秒听感平滑归零，结束后 1 秒内 `CozyKeepAlive` 注销长时任务、音频焦点释放。
- [ ] **耳机拔出 / 蓝牙断开**：播放中拔耳机，自动暂停，不切外放。
- [ ] **马达震动**：呼吸页开「轻震动」（含自定义呼吸节拍与 0 秒屏息跳过）与午间小憩轻柔唤醒。
- [ ] **OLED 亮度**：床头微光时钟亮度 0.08，夜间不刺眼；离开页面亮度恢复。
- [ ] **就寝提醒与周期推算联动**：「记录 → 周期推算」点「设为就寝提醒（23:15）」→ 授权通知 → 到点弹出系统代理提醒。
- [ ] **沙箱购买 + 恢复购买**：沙箱账号购买 Pro → 解锁全部 42 段声音 / 6 轨混音 / 自定义呼吸节拍 / 床头微光钟；重装后恢复购买能找回。
- [ ] **桌面图标快捷入口与服务卡片**：长按桌面图标验证「一键入睡 / 午间小憩 20 分钟 / 4-7-8 助眠呼吸」3 个快捷方式直达对应模式；添加 `1×2 / 2×2 / 2×4` 桌面卡片点按起播。
- [ ] **导出与备份恢复**：在「记录」页导出 CSV（用 WPS/Excel 打开确认中文无乱码）与 Markdown；在「设置 → 数据」验证本地 JSON 备份恢复与可选 WebDAV 同步。

## 6. 审核口径（与实现一致，不能改口）

- 只做「环境音放松 / 呼吸节律 / 个人作息记录」，不宣称治疗失眠或任何医学功效。
- 不申请麦克风，不做梦话 / 鼾声监测；无账号、无广告 SDK、无统计上报。
- 内置 42 段循环音 + 4 段呼吸提示音全部由 `scripts/gen-sounds.py` 纯程序合成，无第三方版权风险。
- 后台播放只用于环境音，定时渐弱结束即注销后台长时任务，不整夜空挂。

## 7. CI 发版（GitHub Actions）

- 打 `v1.1.0` tag：构建 + 签名 + GitHub Release 附件。
- 打 `harmony-v1.1.0` tag：同上，并自动上传 AppGallery Connect 草稿与 `whatsnew/*.txt` 更新说明（提审在后台手动确认）。
