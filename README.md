# 治愈睡眠 Cozy Sleep

> **包名**：`tech.zhongbei.cozysleep` · **当前版本**：`1.1.0`（`versionCode: 1001000`）
> **产品定位**：极暗护眼、无干扰的纯本地白噪音混音助眠、科学呼吸引导与睡眠周期记录工具
> **商业模式**：基础免费 + Pro 一次性买断（¥18，华为 IAP 非消耗型，无订阅、无广告）
> **支持设备**：HarmonyOS 手机（Phone）、平板（Tablet）、鸿蒙电脑（2in1）

---

## 1. 核心特性亮点（v1.1.0）

1. **无缝多轨白噪音混音引擎（`core-audio`）**
   - 随包内置 **42 段**首尾交叉淡化的无缝循环音频（雨声、雷声、海浪、篝火、风扇、深夜列车、3Hz/6Hz 双耳节拍等），单路 `AudioRenderer`（44.1kHz/16bit 立体声）软件逐样本插值混音，循环点零咔哒声。
   - 最多 **6 轨自由混音**，支持关键词搜索、系统安全面板导入本机 `.wav` 循环音（零存储权限）、`CSLP1:` 配方口令分享与导入。
2. **夜间平滑渐弱 & 午间小憩轻唤醒**
   - 夜间支持 `15–120 分钟` 定时或整夜循环，结束前 30/60/120 秒按指数曲线平滑渐弱归零并立即注销 `AUDIO_PLAYBACK` 后台长时任务；支持「智能声景递减」与耳机断开自动暂停。
   - 独立「午间小憩」模式（`15 / 20 / 30 / 45 / 60 分钟`），倒计时归零后播放渐升轻柔唤醒音。
3. **6 种科学呼吸 & 自定义节拍构建器**
   - 内置 `4-7-8 助眠`、`谐振呼吸`、`箱式放松`、`生理叹息`、`4-8 深松弛` 及 Pro **「自定义节拍」**（吸气 `2–8s` · 屏息 `0–8s` · 呼气 `2–10s` · 呼后屏息 `0–8s`，0 秒屏息自动平滑跳过）。
   - 支持 `1 / 3 / 5 / 10 / 15 / 20 分钟` 练习时长持久化、柔和提示音、闭眼轻震动与背景环境音叠加。
4. **90 分钟睡眠周期推算、睡前放松清单与 0–100 睡眠指数**
   - **睡眠周期推算器**：「我计划几点起床」倒推 6 / 5（黄金推荐）/ 4 个周期 + 15 分钟入睡缓冲的建议上床时间，自动给出 **「今日最晚咖啡因建议时间」（睡前 8h）** 并支持一键设为系统就寝提醒；「我现在准备入睡」正推最佳浅睡唤醒时间。
   - **睡前放松仪式清单**：5 项轻量睡前习惯勾选，按凌晨 `05:00` 睡眠日归属自动翻篇。
   - **0–100 睡眠综合指数 & 双格式导出**：综合时长充足度（7–9h）、主观星级（1–5★）与跨午夜入睡规律度计算综合指数，提供 7/30 晚趋势图，支持导出 **CSV 表格（含 UTF-8 BOM `\uFEFF`，Excel/WPS 直接可读）** 与 **Markdown 报告（`.md`）**。
5. **鸿蒙原生多端、桌面快捷方式与服务卡片**
   - 长按桌面图标直达 **「一键入睡」「午间小憩 20 分钟」「4-7-8 助眠呼吸」** 3 个快捷菜单（`shortcuts_config.json`）。
   - 提供 **1×2 迷你入睡条、2×2 一键入睡、2×4 助眠看板** 三种桌面服务卡片。
   - 支持暖琥珀色极暗「床头微光时钟」、本地 JSON 备份恢复与可选自配 WebDAV 云同步。
6. **极致纯净与高性能**
   - 不申请麦克风、位置、通讯录、相册等敏感权限；飞行模式全功能可用；未播放时零后台空转定时器，冷启动首帧极速就绪；全站 56 组配色对 100% 通过 WCAG 2.2 对比度审计且零硬编码色值。

---

## 2. 工程目录与文档索引

- **核心模块**：`entry`（主应用、卡片与快捷方式）、`core-audio`（无缝循环混音引擎）、`core-iap`（华为应用内支付）、`core-storage`（偏好与备份）、`core-widget`（卡片快照桥接）、`core-shell`（通用暗色壳层组件）
- **商店上架全套文案**：[docs/STORE.md](docs/STORE.md)
- **发布与签名流程**：[docs/RELEASE.md](docs/RELEASE.md)
- **功能与页面规格**：[docs/features.md](docs/features.md)
- **视觉与交互准则**：[docs/ui-guidelines.md](docs/ui-guidelines.md)
- **隐私政策与用户协议**：[docs/legal/privacy-policy.md](docs/legal/privacy-policy.md) · [docs/legal/terms-of-service.md](docs/legal/terms-of-service.md)

---

## 3. 常用研发与验证命令

```bash
./scripts/check-sounds.py                           # 校验音频目录、manifest 与 SoundCatalog 一致性
./scripts/check-whatsnew.sh                         # 预检 whatsnew/*.txt 长度与 JSON 载荷
./tests/run.sh                                      # 运行宿主机纯 TypeScript 单元测试
./scripts/audit-contrast.sh --fail-on-hardcoded     # 运行 WCAG 对比度与零硬编码色值门禁
./scripts/sync-legal.sh                             # 同步 docs/legal/*.md 到 rawfile/legal/
./scripts/build.sh debug                            # 构建 Debug HAP
./scripts/build.sh release                          # 构建 Release HAP
```
