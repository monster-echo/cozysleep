import { bundleManager, common } from '@kit.AbilityKit';
import { commentManager } from '@kit.AppGalleryKit';
import { ModalOverlay, AppTopBar, PageShell, ProBadge, SectionTitle, SettingsGroup, SettingsRow,
  ToastQueue } from 'core-shell';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { IapCatalog, IapService } from 'core-iap';
import { DEBUG } from 'BuildProfile';
import { AppConstants } from '../common/Constants';
import { BackupPreview, LegalDocParams } from '../common/Types';
import { MixEngine } from 'core-audio';
import { CozyButton } from '../components/CozyUi';
import { SleepStore } from '../services/SleepStore';

/**
 * P5 设置与我的（设计规范 §4.1 的固定顺序）：
 * Pro 状态卡 → 助眠偏好 → 数据 → 睡眠记录 → 关于。
 */
@Entry
@ComponentV2
struct SettingsPage {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local version: string = '';
  @Local section: string = '';
  @Local versionTaps: number = 0;
  /** 商店同步到的 Pro 价格；拿不到就留空，UI 不展示售价 */
  @Local proPriceText: string = '';
  @Local showDiag: boolean = false;
  @Local showContact: boolean = false;
  @Local fadeOpen: boolean = false;
  /** 待确认的恢复预览 */
  @Local restorePreview: BackupPreview | null = null;

  aboutToAppear(): void {
    try {
      this.version = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)
        .versionName;
    } catch (_e) {
      this.version = '1.0';
    }
    this.loadProPrice();
  }

  private loadProPrice(): void {
    if (this.store.isPro || !IapService.isSupported()) {
      return;
    }
    const context = this.hostContext();
    if (!context) {
      return;
    }
    IapService.queryProducts(context, [SleepStore.PRODUCT]).then((catalog: IapCatalog) => {
      const price = catalog.fromStore && catalog.items.length > 0 ? catalog.items[0].priceText : '';
      if (price) {
        this.proPriceText = price;
      }
    }).catch((e: Error) => {
      hilog.warn(0x0001, 'CozySettings', 'queryProducts failed: %{public}s', e.message);
    });
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private hostContext(): common.UIAbilityContext | null {
    const context = this.getUIContext().getHostContext();
    return context as common.UIAbilityContext;
  }

  /** 页面跳转统一走这里：路由失败只提示，不让异常冒到顶层。 */
  private nav(url: string, params: LegalDocParams | undefined = undefined): void {
    try {
      this.getUIContext().getRouter().pushUrl(params ? { url: url, params: params } : { url: url });
    } catch (e) {
      hilog.warn(0x0001, 'CozySettings', 'navigate %{public}s failed: %{public}s', url, JSON.stringify(e));
      ToastQueue.show('页面暂时打不开');
    }
  }

  private openPro(): void {
    this.nav('pages/ProStorePage');
  }

  /** 就寝时间选择：系统时间选择器（24 小时制）。 */
  private pickTime(): void {
    const current = this.store.reminder;
    this.getUIContext().showTimePickerDialog({
      selected: new Date(2000, 0, 1, current.hour, current.minute, 0),
      useMilitaryTime: true,
      onAccept: (value: TimePickerResult) => {
        const hour = typeof value.hour === 'number' ? value.hour : current.hour;
        const minute = typeof value.minute === 'number' ? value.minute : current.minute;
        this.applyReminder(current.enabled, hour, minute);
      }
    });
  }

  private applyReminder(enabled: boolean, hour: number, minute: number): void {
    this.store.setBedtimeReminder(enabled, hour, minute)
      .then((message: string) => ToastQueue.show(message))
      .catch(() => ToastQueue.show('就寝提醒设置失败'));
  }

  private async rate(): Promise<void> {
    const context = this.hostContext();
    if (!context) {
      return;
    }
    try {
      // 应用未上架或设备没有应用市场服务时会抛错，不打扰用户
      await commentManager.showCommentDialog(context);
    } catch (e) {
      hilog.info(0x0001, 'CozySettings', 'comment dialog skipped: %{public}s', JSON.stringify(e));
      ToastQueue.show('应用上架后即可评分');
    }
  }

  private openLegal(docType: string): void {
    const params: LegalDocParams = { docType: docType };
    this.nav('pages/LegalDocPage', params);
  }

  private openBedsideClock(): void {
    if (this.store.requirePro('床头微光时钟为 Pro 专属')) {
      return;
    }
    this.nav('pages/BedsideClockPage');
  }

  private onVersionTap(): void {
    if (!DEBUG) {
      return;
    }
    this.versionTaps += 1;
    if (this.versionTaps >= 7) {
      this.versionTaps = 0;
      this.showDiag = true;
    }
  }

  private async exportBackup(): Promise<void> {
    ToastQueue.show(this.store.recipes.length + this.store.mix.length > 0 ? '正在生成备份…' : '当前没有可备份的内容');
    const ok = await this.store.exportBackup();
    if (ok) {
      ToastQueue.show('备份已导出');
    }
  }

  private async pickRestore(): Promise<void> {
    const preview = await this.store.pickBackup();
    if (!preview) {
      return;
    }
    if (preview.recipeCount === 0 && preview.payload.mix.length === 0) {
      ToastQueue.show('这个备份里没有配方和混音');
      return;
    }
    this.restorePreview = preview;
  }

  private applyRestore(overwrite: boolean): void {
    const preview = this.restorePreview;
    this.restorePreview = null;
    if (!preview) {
      return;
    }
    this.store.applyBackup(preview, overwrite);
    ToastQueue.show(overwrite ? '已按备份覆盖' : '已合并备份里的配方');
  }

  @Builder
  proCard() {
    Row({ space: 14 }) {
      Image($r('app.media.ic_brand_sleep')).width(46).height(46).borderRadius(12)
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.store.isPro ? '已解锁 Pro' : '解锁治愈睡眠 Pro')
            .fontSize(17).fontWeight(FontWeight.Bold)
            .fontColor(this.store.isPro ? $r('app.color.ink_primary') : $r('app.color.pro_gold_text'))
          if (this.store.isPro) { ProBadge() }
        }
        Text(this.store.isPro ? '全部助眠音 · 6 轨混音 · 全部呼吸模式已开启' : '40+ 无缝助眠音 · 6 轨自由混音 · 一次买断')
          .fontSize(13).fontColor($r('app.color.ink_secondary')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (!this.store.isPro && this.proPriceText.length > 0) {
        Text(this.proPriceText).fontSize(13).fontWeight(FontWeight.Bold).fontColor($r('app.color.on_accent'))
          .padding({ left: 12, right: 12, top: 6, bottom: 6 }).borderRadius(999).backgroundColor($r('app.color.pro_gold'))
      }
    }
    .width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.bg_card'))
    .accessibilityText(this.store.isPro ? '已解锁 Pro' : '查看 Pro 权益并购买')
    .onClick(() => this.openPro())
  }

  @Builder
  hub() {
    Column({ space: 0 }) {
      this.proCard()
      SettingsGroup({ inset: 0 }) {
        SettingsRow({ title: '外观', subtitle: '主题、字体与动效', showArrow: true, isLast: false, onRowClick: (): void => { this.section = 'appearance'; } })
        SettingsRow({ title: '数据', subtitle: '备份、恢复与睡眠记录', showArrow: true, isLast: false, onRowClick: (): void => { this.section = 'data'; } })
        SettingsRow({ title: '关于', subtitle: '协议、联系与版本', showArrow: true, isLast: true, onRowClick: (): void => { this.section = 'about'; } })
      }
      Blank().height(24)
    }.width('100%')
  }

  @Builder
  sectionHeader(title: string) {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(20).fontColor([$r('app.color.ink_primary')])
      Text(title).fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink_primary'))
    }
    .width('100%').height(44).onClick((): void => { this.section = ''; }).accessibilityText('返回设置')
  }

  @Builder
  sectionView() {
    Column({ space: 0 }) {
      if (this.section === 'appearance') {
        this.sectionHeader('外观')
        SectionTitle({ text: '助眠偏好', inset: 0 })
        SettingsGroup({ inset: 0 }) {
          SettingsRow({ title: '结束时平滑渐弱', valueText: `${this.store.settings.fadeSeconds} 秒`, showArrow: true, onRowClick: () => { this.fadeOpen = !this.fadeOpen; } })
          if (this.fadeOpen) {
            Row({ space: 8 }) {
              ForEach(AppConstants.FADE_SECONDS_OPTIONS, (seconds: number) => {
                Text(`${seconds} 秒`)
                  .fontSize(13)
                  .fontWeight(this.store.settings.fadeSeconds === seconds ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(this.store.settings.fadeSeconds === seconds ? $r('app.color.on_accent') : $r('app.color.ink_secondary'))
                  .height(34)
                  .padding({ left: 14, right: 14 })
                  .borderRadius(17)
                  .backgroundColor(this.store.settings.fadeSeconds === seconds ? $r('app.color.accent_strong') : $r('app.color.bg_primary'))
                  .onClick(() => {
                    this.store.setFadeSeconds(seconds);
                    this.fadeOpen = false;
                  })
              }, (seconds: number) => `${seconds}`)
            }
            .width('100%')
            .padding({ top: 4, bottom: 12 })
          }
          SettingsRow({ title: '耳机断开自动暂停', showToggle: true, toggleOn: this.store.settings.pauseOnHeadsetDisconnect, onToggle: (on: boolean) => this.store.setPauseOnHeadsetDisconnect(on) })
          SettingsRow({ title: '就寝轻提醒', showToggle: true, toggleOn: this.store.reminder.enabled, onToggle: (on: boolean) => this.applyReminder(on, this.store.reminder.hour, this.store.reminder.minute) })
          SettingsRow({ title: '提醒时间', valueText: `${this.pad(this.store.reminder.hour)}:${this.pad(this.store.reminder.minute)}`, showArrow: true, rowEnabled: this.store.reminder.enabled, onRowClick: () => this.pickTime() })
        }
        SectionTitle({ text: '呼吸与动效', inset: 0 })
        SettingsGroup({ inset: 0 }) {
          SettingsRow({ title: '床头微光时钟', showArrow: true, isPro: !this.store.isPro, onRowClick: () => this.openBedsideClock() })
          SettingsRow({ title: '呼吸提示音', showToggle: true, toggleOn: this.store.settings.breatheTone, onToggle: (on: boolean) => this.store.setBreatheTone(on) })
          SettingsRow({ title: '闭眼轻震动', showToggle: true, toggleOn: this.store.settings.breatheHaptics, onToggle: (on: boolean) => this.store.setBreatheHaptics(on) })
          SettingsRow({ title: '减弱循环光效', showToggle: true, toggleOn: this.store.settings.reduceMotion, isLast: true, onToggle: (on: boolean) => this.store.setReduceMotion(on) })
        }
      } else if (this.section === 'data') {
        this.sectionHeader('数据')
        SectionTitle({ text: '数据', inset: 0 })
        SettingsGroup({ inset: 0 }) {
          SettingsRow({ title: '备份我的配方', showArrow: true, onRowClick: () => { this.exportBackup().catch(() => ToastQueue.show('导出失败')); } })
          SettingsRow({ title: '从备份恢复', showArrow: true, isLast: true, onRowClick: () => { this.pickRestore().catch(() => ToastQueue.show('读取失败')); } })
        }
        SectionTitle({ text: '睡眠记录（仅存本机）', inset: 0 })
        Row({ space: 0 }) {
          this.stat(`${this.store.stats.nights}`, '累计陪伴')
          this.stat(`${this.store.stats.streak}`, '连续夜晚')
          this.stat(`${this.store.stats.avgMinutes}`, '平均分钟')
          this.stat(`${this.store.stats.thisWeek}`, '本周')
        }.width('100%').padding({ top: 18, bottom: 18 }).backgroundColor($r('app.color.bg_card')).borderRadius(20).border({ width: 1, color: $r('app.color.line') })
      } else {
        this.sectionHeader('关于')
        SettingsGroup({ inset: 0 }) {
          SettingsRow({ title: '给个好评', showArrow: true, onRowClick: () => { this.rate().catch(() => {}); } })
          SettingsRow({ title: '联系我们', subtitle: AppConstants.SUPPORT_EMAIL, showArrow: true, onRowClick: () => { this.showContact = true; } })
          SettingsRow({ title: '隐私政策', showArrow: true, onRowClick: () => this.openLegal('privacy') })
          SettingsRow({ title: '用户服务协议', showArrow: true, onRowClick: () => this.openLegal('agreement') })
          SettingsRow({ title: '版本', valueText: this.version, isLast: true, onRowClick: () => this.onVersionTap() })
        }
        Blank().height(24)
      }
    }.width('100%')
  }

  build() {
    Column() {
      AppTopBar({
        title: '设置',
        onBack: () => this.getUIContext().getRouter().back()
      })

      PageShell({ maxWidth: 760 }) {
        Scroll() {
          Column({ space: 0 }) {
            if (this.section === '') {
              this.hub()
            } else {
              this.sectionView()
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 20, right: 20, top: 4 })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }

      // 恢复备份：合并 / 覆盖
      ModalOverlay({
        show: this.restorePreview !== null,
        onClose: () => {
          this.restorePreview = null;
        }
      }) {
        Column({ space: 14 }) {
          Text('从备份恢复')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
            .width('100%')
          Text(this.restoreSummary())
            .fontSize(14)
            .lineHeight(22)
            .fontColor($r('app.color.ink_secondary'))
            .width('100%')
          Row({ space: 12 }) {
            CozyButton({
              text: '合并配方', compact: true,
              onTap: () => this.applyRestore(false)
            })
            CozyButton({
              text: '全部覆盖', kind: 'ghost', compact: true,
              onTap: () => this.applyRestore(true)
            })
          }
          .width('100%')
          CozyButton({
            text: '取消', kind: 'ghost', compact: true,
            onTap: () => {
              this.restorePreview = null;
            }
          })
        }
        .width('100%')
      }

      // 联系我们
      ModalOverlay({
        show: this.showContact,
        onClose: () => {
          this.showContact = false;
        }
      }) {
        Column({ space: 14 }) {
          Text('联系我们')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
            .width('100%')
          Text(`有问题或建议，写信给我们：\n${AppConstants.SUPPORT_EMAIL}`)
            .fontSize(14)
            .lineHeight(22)
            .fontColor($r('app.color.ink_secondary'))
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
          CozyButton({
            text: '知道了', compact: true,
            onTap: () => {
              this.showContact = false;
            }
          })
        }
        .width('100%')
      }

      // 连点版本号 7 次：引擎诊断
      ModalOverlay({
        show: this.showDiag,
        onClose: () => {
          this.showDiag = false;
        }
      }) {
        Column({ space: 14 }) {
          Text('诊断信息')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
            .width('100%')
          Text(MixEngine.getInstance().diagnostics())
            .fontSize(12)
            .fontFamily('monospace')
            .lineHeight(18)
            .fontColor($r('app.color.ink_secondary'))
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
          CozyButton({
            text: '关闭', compact: true,
            onTap: () => {
              this.showDiag = false;
            }
          })
        }
        .width('100%')
        .constraintSize({ maxHeight: 420 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  @Builder
  stat(value: string, label: string) {
    Column({ space: 4 }) {
      Text(value)
        .fontSize(26)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_bright'))
        .fontFeature('"tnum" on')
      Text(label)
        .fontSize(12)
        .fontColor($r('app.color.ink_secondary'))
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
  }

  private pad(value: number): string {
    return value.toString().padStart(2, '0');
  }

  private restoreSummary(): string {
    const preview = this.restorePreview;
    if (!preview) {
      return '';
    }
    return `备份里有 ${preview.recipeCount} 个配方${preview.payload.mix.length > 0 ? `、${preview.payload.mix.length} 轨当前混音` : ''}。\n\n「合并配方」只追加新配方；「全部覆盖」会用备份替换配方、偏好、当前混音与定时。`;
  }
}
