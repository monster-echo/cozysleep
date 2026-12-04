# 治愈睡眠 工程记忆

适用 `cozy-sleep`（`tech.zhongbei.cozysleep`）。只记代码里看不出来、下次会再踩的经验。产品需求见 `README.md` 与 `docs/features.md`。

## 一句话架构

- **音频**：`core-audio` = 单路 `AudioRenderer`(44.1k/立体声/16bit) + `LoopMixer` 软件混音。素材是离线合成并已首尾交叉淡化的 WAV 循环音，混音器按整数帧回绕 → 真正无缝；每轨增益、起播淡入、暂停淡出、定时渐弱全在软件里逐样本插值。
- **不用 AVPlayer**：它的 `loop` 在循环点要重置解码器，有间隙；而且多轨独立音量做不了。
- **数据通路**：`SleepStore`（`@ObservedV2` 单例，Preferences 落盘）→ `MixEngine.setTracks()` → `LoopMixer`。页面只读 store 的 `@Trace` 字段。
- **底座**：`core-shell / core-iap / core-storage / core-widget` 是从 `moment-second` 拷来的快照（各工程各一份，改了要同步）。

## 构建 / 装机 / 走查

```bash
./scripts/build.sh            # debug HAP → entry/build/default/outputs/default/entry-default-unsigned.hap
./scripts/build.sh clean      # 清理后重建（看完整告警要用这个，增量构建不重复输出）
python3 scripts/gen-sounds.py # 重新合成全部音频（改脚本后）
python3 scripts/check-sounds.py   # 校验 SoundCatalog.ets 与素材/manifest 一致
./scripts/sync-legal.sh       # 改了 docs/legal/*.md 后同步到 rawfile

export PATH="/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH"
hdc -t <target> install -r entry/build/default/outputs/default/entry-default-unsigned.hap   # 先 aa force-stop
hdc -t <target> shell "aa start -a EntryAbility -b tech.zhongbei.cozysleep"
hdc -t <target> shell "snapshot_display -f /data/local/tmp/x.jpeg"    # 后缀必须 .jpeg
hdc -t <target> shell "uitest dumpLayout -p /data/local/tmp/l.json"   # bounds 是物理 px，与 uitest uiInput click 同坐标系
hdc -t <target> shell "hilog -x" | grep CozyAudio                       # 必须 -x，不带会挂住
```

- 日志标签：`CozyAbility / CozyStore / CozyAudio / CozyAvSession / CozyKeepAlive / CozyReminder / CozyCard / CozyForm / CozyBreathe`。
- `clean` 构建有 40 条编译告警，全部已知：20 条 audio syscap「not supported on all devices」、13 条 core-storage/audio「may throw exceptions」、3 条「API unavailable to 2in1」（床头时钟 2 条 + ThemeManager 1 条）、2 条「2in1 earlier than API 23」（AvSession）、1 条「unavailable to phone/tablet/2in1」、1 条 `write` 废弃。增量构建不会重复打印，看到条数变化时先确认是不是新代码。
- 每个音频块 93ms（系统缓冲 16384B = 4096 帧）。`CozyAudio: flow=callback blocks=300 avg=…ms` 每 300 块打一次，avg 远小于 93ms 说明渲染跟得上；`underflow` 在设置页连点版本号 7 次的诊断里看。
- **模拟器是共享的**：这台机器上常有多个会话同时跑，各自占着一台模拟器（`5555/5557/5559…`），别去抢前台。空闲 AVD 用 `Emulator -start "<name>" -noWindow`；不够就 `Emulator -create "<name> -deviceType phone -osVersion "HarmonyOS 7.0.0(26.0.0)" -storage 4 -memory 3` 临时建一台，用完 `Emulator -delete "<name>"`（`-screenProfile` 不认 "Mate 90 Pro" 这种名字，不传即可）。
- 临时 AVD 冷启动首次要 1–2 分钟，端口不定；`~/.Huawei/Emulator/deployed/<name>/Log/qemu.log` 里 `listen bridge socket port` 就是它拿到的 hdc 端口。锁屏时 `aa start` 会报 10106102，先 `hdc shell "power-shell wakeup"` + `uitest uiInput swipe 660 1900 660 500 300` 解锁。
- **自己新建的模拟器也可能被别的会话装上应用**（它们的脚本同样会自动挑手机目标）。驱动某台模拟器之前先 `hdc -t <target> shell "bm dump -a" | grep -E "zhongbei|moment|prism"`，看到别人的包就说明在共用：只做只读操作（截图、看日志），别点桌面、别长按图标。已经有别人的包时也不要删这台 AVD，交给用户处理。
- 走查工具 `scripts/emu.py`（`EMU=<target> python3 scripts/emu.py shot|dump|tap|click|log|start|stop`）：`dump` 直接给出每个文字控件的物理 px bounds，`tap "<文字>"` 按文字点击，省掉肉眼估坐标。**`tap` 是子串匹配**：`tap "允许"` 会点到标题「允许“治愈睡眠”向你发送通知？」上，系统弹窗的按钮一律 `click x y`（坐标取 `dumpLayout` 里 Button 的 bounds 中心）。
- 刚装完包第一次 `aa start` 会被系统「是否将应用自动添加至桌面」打断，进程直接退出；点「不添加」后要再 `aa start` 一次。首页齿轮在标题行右侧的 `IconBtn` 里，没有文字，坐标会随布局变，从 `dumpLayout` 找对齐标题行的那个 Button。
- **被中断的 `hdc install` 会卡死设备侧 hdc 的文件通道**：之后 `shell` 还通，但 `install` / `file send`（哪怕 5 字节）永远不返回。`killall hdcd` 没权限、`hdc smode` 在模拟器不可用，只能 `Emulator -stop` 后重新 `-start`（冷启动，之前装的包会丢）。别用 `hdc kill -r`，那会断掉别的会话的连接。`Emulator -start` 会一直挂住终端（它本身就是模拟器进程），要放后台跑；`ps` 里看到的 `-bootmode restart_coldbootc` 就是它。
- 就寝提醒端到端（2in1 模拟器已验证）：设置 → 就寝轻提醒 → 系统通知授权「允许」→ 点时间用滚轮改到下一分钟 → 退到后台 → 到点 1 秒内 `hilog -x | grep -E 'CozyReminder|REMINDER_AGENT'` 能看到通知服务的 `SaveNtf …cozysleep_REMINDER_AGENT_1001`。横幅只停几秒，截图多半截不到，以日志为准。
- 桌面卡片验收（2in1 上已验证可行）：重装触发「是否添加到桌面」→ 添加 → 长按桌面图标 →「卡片」→ 系统卡片面板能看到 2×2 与 1×2 两种卡片的真实渲染；点预览加到桌面后再点卡片，App 会带 `menuCode=sleepNow` 启动并直接播放。
- 设置页「版本」连点 7 次弹出引擎诊断（渲染模式、欠载计数、后台任务与会话状态）。

## 音频素材

- 42 段循环音 + 4 段呼吸提示音，全部由 `scripts/gen-sounds.py` 纯 Python 合成（无第三方素材，天然可商用）。42 MB，占包体九成以上。
- 32 kHz（细节型）/ 22.05 kHz（低频型），加载时在 `WavCodec` 里线性插值重采样到 44.1 kHz；重采样在最后一帧与第一帧之间回绕插值，循环点保持连续。
- 响度归一：峰值 ≤ -3 dBFS、连续型 RMS ≤ -16 dBFS、事件型最响 2 秒窗 ≤ -18 dBFS；混音器再按 sqrt(Σv²)×0.45 留余量 + 0.9 软削波。口味微调走 `SoundCatalog` 的 `preGain`，别改脚本里的归一目标。
- 想换成录音素材：保持文件名与采样率、自己做首尾交叉淡化（`loopify` 的做法：开头 = 尾巴的延续），时长变了要重跑 `gen-sounds.py` 更新 manifest 或手改。
- **合成的 `add()` 位置参数是秒**。曾经按采样点序号用，所有事件型成分（雷声、鸟鸣、列车）全被挤到文件开头几毫秒——只有看频谱图才发现。改脚本后用 ffmpeg 出频谱图目检：`ffmpeg -i x.wav -lavfi showspectrumpic=s=640x300:scale=log out.png`。

## 视觉规范（2026-11 重做）

- 令牌在 `entry/src/main/ets/common/Theme.ets`，规则文档 `docs/ui-guidelines.md`：页面左右 20、卡片内 16、圆角 16 / 20 / 999、字号 11 / 13 / 15 / 17 / 22 / 44（数字）。新代码别再写 14 / 18 这种中间值。
- 首页只剩四样：问候 + 齿轮、配方横条、圆盘、混音条。定时是圆盘下的一个原生 `Slider`（15 / 30 / 60 / 90 / 整夜），圆盘里不写说明文字，整夜显示 `∞`，只有「准备 / 试听 / 渐弱」才补一行状态词。
- 手机导航是原生 `Tabs`（可横滑）；宽屏 `barHeight 0` 换成 `CozySideRail`。两边都靠 `store.tab` 双向同步。
- 卡片默认不描边，只有选中态加 1px accent；emoji 只出现在声音与配方上，不进导航、按钮、设置行。
- 改完 UI 用临时模拟器截图，覆盖 `store-screenshots/phone/`（该目录不入库）。
- 对比度用 `/app-release-audit-skill` 审（2026-12-01：69 对全过）。配色对要按**实际叠加**算：`accent_soft` 是半透明，落在页面 / 卡片 / 底栏上是三个不同的底色。`accent_on`（`#DFDAEE`）只配 `accent_soft`，放到 `accent_strong` 实底上只有 3.76:1——实底上的文字一律用 `on_accent`（纯白，对应 `docs/features.md` 的「白字按钮底」）。`ink_secondary` 落在带色的渐变卡片上会掉到 4.0 左右，Pro 页顶部渐变的亮端因此压到 `#222950`。脚本里 `disabled` 的阈值不能是 0（要求 ≥ 1），纯装饰的描边 / 分隔线归到这个角色只报告不计失败，别为此去调阈值。

## ArkTS / ArkUI 坑（这次踩过的）

- `@Styles` **不能跨文件导出**，共用属性链只能内联。
- 组件 `@Param` 不能叫 `size`、`enabled` 等内置属性名（`IconBtn` 用 `iconSize`、`CozyButton` 用 `active`）。
- `Scroll` 在内容比视口小时会**居中**：页面级 Scroll 一律 `.align(Alignment.TopStart)`；横向 Scroll 里的 Row 加 `.constraintSize({ minWidth: '100%' })` 才能左对齐。
- 状态相关的列表项：`ForEach` 的 key 稳定时 item 不会重建，`@Param`/`@Builder` 传参又是值快照。做法是子组件只收一个稳定 id（`soundId` / `recipeId`），自己从 store 按 id 响应式取值（`volumeOf()`、`isSoundSelected()`）。
- `bindSheet` 必须挂在**每一个布局分支都存在**的节点上——宽屏分支漏挂过，Pro 预览在 2in1 上就弹不出来。
- `KeyEvent` 用 `event.keyCode`（没有 `code`），`KeyCode` 从 `@kit.InputKit` 导入；`FontWeight` 没有 `Black`，用 `Bolder`。
- `bundleManager.getBundleInfoForSelfSync()` 是同步版，`getBundleInfoForSelf()` 返回 Promise。
- API 26 的 `NotificationSlot` 字段是 `notificationType / level / desc`（没有 `type` 的 SlotType 可赋值、没有 `id` / `name`）；提醒类型枚举是 `reminderAgentManager.ReminderType`。
- `formProvider.requestPublishForm` 在 API 26 **已不存在**：第三方应用不能替用户添加卡片，只能引导长按图标 → 服务卡片（底座 `core-widget` 的对应方法已删）。
- `core-iap` 的 `ProBenefit.icon` 是给 `Image` 用的图片资源，传 `sys.symbol.*` 会渲染成空块；要用系统符号得像 `ProSheet` 那样自己写 `SymbolGlyph`。
- **描边 SVG + `fillColor` = 把折线围住的区域填色**（返回箭头变成实心小三角）。需要着色的图标一律用填充多边形画（`ic_shell_back` / `ic_shell_chevron_right` / `ic_benefit_*`）。
- hilog 不认 `%{public}.2f`，会打出乱码；浮点先 `toFixed()` 再用 `%{public}s`。
- `AudioRenderer.write()` 自 API 11 起废弃，官方推荐 `on('writeData')` 回调填缓冲；回调里不能调用任何 `AudioRenderer` 接口（停渲染器要 `setTimeout` 出去）。`writeData` 1.2 秒不来会自动退回推流模式（`flow=push`）。
- 系统符号图标名在 `sdk/default/openharmony/ets/build-tools/ets-loader/sysResource.js` 里查（有 `moon_fill / play_fill / pause_fill / gearshape / waveform / wind / heart / rectangle_grid_1x2`，没有 `lungs / sparkles`）。
- emoji 字体：`🌧️ ⛈️ 🌩️` 渲染成纯白云朵（违反「无大面积纯白」），用 `☔ ⚡ 🌂 💧` 替代；`🪟` 之类新 emoji 别用。
- 床头微光时钟的 `setWindowLayoutFullScreen` / `setWindowSystemBarEnable` 在 2in1 不可用（编译期 2 条告警）；代码按 `deviceInfo.deviceType` 跳过，2in1 上保留系统窗框，只压亮度 + 常亮。
- 原生 `Tabs` 的 `index` 直接绑 `store.tab`，`onChange` 回写 store；tabBar builder 里不要再写 `onClick`，会和原生切换双触发。宽屏把 `barHeight` 置 0 后，`CozySideRail` 只改 store，Tabs 会跟着 index 走。
- `bindSheet` 用 `SheetSize.FIT_CONTENT` 时，内容根节点不能 `height('100%')` 或让子节点 `layoutWeight(1)` 否则抽屉永远撑满；动作按钮钉在 Scroll 外，Scroll 给 `constraintSize({ maxHeight })`。
- 定时 `Slider` 的 `value` 直接由 `store.timerMinutes` 映射成档位下标，拖动 `onChange` 回写 store 即可，不需要本地副本，否则食谱切换时滑杆会不同步。

## 上架前待办

流程与清单见 `docs/RELEASE.md`。仓库内能做的已收尾（告警、2in1 降级、签名步骤、手机截图），剩下都要账号或真机：

- AGC（账号内）：建应用 → 非消耗型商品 `cozysleep_pro_lifetime`（`¥18` 现在只是没同步到价格时的占位文案）→ 隐私政策/用户协议公网 URL（`https://auth.zhongbei.tech/legal/cozysleep/{privacy,terms}`，正文以 `docs/legal/` 为准）→ 备案号 → 商店素材上传。
- 真机验收（模拟器没有 IAP / 马达 / OLED）：清单见 `docs/RELEASE.md` §5——飞行模式熄屏 2 小时、定时渐弱后 1 秒内注销后台任务、耳机拔出自动暂停、沙箱购买 + 恢复购买、就寝提醒、床头时钟亮度体感。
- 商店截图：手机一套 5 张已产出（`store-screenshots/phone/`，1320×2232，模拟器，不入库）；平板 / 2in1 与 Pro 购买页要真机出图（模拟器上 Pro 页按钮是「当前设备不支持内购」）。
- 包体 43 MiB（音频 42 MB），在 AGC 看是否需要做按需下载。
