import { bundleManager, common } from '@kit.AbilityKit';
import { commentManager } from '@kit.AppGalleryKit';
import {
  AppTopBar,
  ConfirmDialog,
  ModalOverlay,
  PageShell,
  ProBadge,
  SectionTitle,
  SettingsGroup,
  SettingsRow,
  ToastHost,
  ToastQueue
} from 'core-shell';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { IapCatalog, IapService } from 'core-iap';
import { DEBUG } from 'BuildProfile';
import { MixEngine } from 'core-audio';
import { AppConstants } from '../common/Constants';
import { Radius, Space, Type } from '../common/Theme';
import { BackupPreview, LegalDocParams } from '../common/Types';
import { CozyButton } from '../components/CozyUi';
import { ProSheet } from '../components/ProSheet';
import { formatHhMm, formatLocalYmd } from '../model/SleepDiaryLogic';
import { WebDavConfig } from '../model/SyncProtocol';
import { SleepStore, copyTextToPasteboard } from '../services/SleepStore';
import { WebDavSync } from '../services/WebDavSync';

/**
 * P5 设置页：根容器采用 Stack 承载二级页面、Pro 半屏抽屉、备份/诊断弹层与 ToastHost。
 */
@Entry
@ComponentV2
struct SettingsPage {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local dav: WebDavSync = WebDavSync.getInstance();
  @Local version: string = '';
  @Local section: string = '';
  @Local versionTaps: number = 0;
  @Local proPriceText: string = '';
  @Local showDiag: boolean = false;
  @Local showContact: boolean = false;
  @Local fadeOpen: boolean = false;
  @Local restorePreview: BackupPreview | null = null;
  @Local confirmOverwrite: boolean = false;

  @Local davUrl: string = '';
  @Local davUser: string = '';
  @Local davPass: string = '';
  @Local davAutoSync: boolean = false;
  @Local davBusy: boolean = false;

  aboutToAppear(): void {
    try {
      this.version = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)
        .versionName;
    } catch (_e) {
      this.version = '1.1.0';
    }
    this.dav.ensureLoaded(this.store);
    this.davUrl = this.dav.config.url;
    this.davUser = this.dav.config.username;
    this.davPass = this.dav.config.password;
    this.davAutoSync = this.dav.config.autoSync;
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
    if (this.confirmOverwrite) {
      this.confirmOverwrite = false;
      return true;
    }
    if (this.restorePreview !== null) {
      this.restorePreview = null;
      return true;
    }
    if (this.showContact) {
      this.showContact = false;
      return true;
    }
    if (this.showDiag) {
      this.showDiag = false;
      return true;
    }
    if (this.section !== '') {
      this.section = '';
      return true;
    }
    this.getUIContext().getRouter().back();
    return true;
  }

  private topTitle(): string {
    if (this.section === 'playback') {
      return '播放与提醒';
    }
    if (this.section === 'data') {
      return '数据';
    }
    if (this.section === 'about') {
      return '关于';
    }
    return '设置';
  }

  private handleBack(): void {
    if (this.section !== '') {
      this.section = '';
      return;
    }
    this.getUIContext().getRouter().back();
  }

  private hostContext(): common.UIAbilityContext | null {
    const context = this.getUIContext().getHostContext();
    return context as common.UIAbilityContext;
  }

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

  private onContactTap(): void {
    copyTextToPasteboard(AppConstants.SUPPORT_EMAIL);
    ToastQueue.show('联系邮箱已复制');
    this.showContact = true;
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
    const hasAny = this.store.recipes.length + this.store.mix.length + this.store.diaryEntries.length > 0;
    ToastQueue.show(hasAny ? '正在生成备份…' : '当前没有可备份的内容');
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
    if (preview.recipeCount === 0 && preview.diaryCount === 0 && preview.payload.mix.length === 0) {
      ToastQueue.show('这个备份里没有可恢复的数据');
      return;
    }
    this.restorePreview = preview;
  }

  private applyRestore(overwrite: boolean): void {
    const preview = this.restorePreview;
    this.restorePreview = null;
    this.confirmOverwrite = false;
    if (!preview) {
      return;
    }
    this.store.applyBackup(preview, overwrite);
    ToastQueue.show(overwrite ? '已按备份全部覆盖' : '已合并备份里的配方与记录');
  }

  private currentDavDraft(): WebDavConfig {
    return {
      enabled: this.davUrl.trim().length > 0,
      url: this.davUrl.trim(),
      username: this.davUser.trim(),
      password: this.davPass,
      autoSync: this.davAutoSync,
      lastSyncAt: this.dav.config.lastSyncAt,
      lastStatus: this.dav.config.lastStatus
    };
  }

  private async saveDavDraft(): Promise<void> {
    await this.dav.saveConfig(this.store, this.currentDavDraft());
  }

  private async testDavConnection(): Promise<void> {
    if (this.davBusy) {
      return;
    }
    this.davBusy = true;
    await this.saveDavDraft();
    const res = await this.dav.testConnection(this.currentDavDraft());
    this.davBusy = false;
    ToastQueue.show(res.message);
  }

  private async syncDavNow(): Promise<void> {
    if (this.davBusy) {
      return;
    }
    this.davBusy = true;
    await this.saveDavDraft();
    const res = await this.dav.syncNow(this.store, false);
    this.davBusy = false;
    ToastQueue.show(res.message);
  }

  private formatSyncTime(ms: number): string {
    if (ms <= 0) {
      return '';
    }
    const d = new Date(ms);
    return `${formatLocalYmd(d)} ${formatHhMm(d.getHours(), d.getMinutes())}`;
  }

  private proSheetOptions(): SheetOptions {
    const wide = this.store.breakpoint !== 'sm';
    return {
      detents: [wide ? SheetSize.FIT_CONTENT : SheetSize.MEDIUM, SheetSize.LARGE],
      dragBar: true,
      showClose: false,
      preferType: wide ? SheetType.CENTER : SheetType.BOTTOM,
      width: wide ? 560 : undefined,
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: () => {
        this.store.showProSheet = false;
      }
    };
  }

  @Builder
  proSheet() {
    ProSheet()
  }

  @Builder
  proCard() {
    Row({ space: 14 }) {
      Image($r('app.media.ic_brand_sleep'))
        .width(46)
        .height(46)
        .borderRadius(12)
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.store.isPro ? '已解锁 Pro' : '解锁治愈睡眠 Pro')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.store.isPro ? $r('app.color.ink_primary') : $r('app.color.pro_gold_text'))
          if (this.store.isPro) {
            ProBadge()
          }
        }
        Text(this.store.isPro ? '全部助眠音 · 6 轨混音 · 自定义呼吸与床头钟已开启' : '40+ 无缝助眠音 · 6 轨自由混音 · 一次买断')
          .fontSize(13)
          .fontColor($r('app.color.ink_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (!this.store.isPro && this.proPriceText.length > 0) {
        Text(this.proPriceText)
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.on_accent'))
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(999)
          .backgroundColor($r('app.color.pro_gold'))
      }
    }
    .width('100%')
    .padding(16)
    .borderRadius(20)
    .backgroundColor($r('app.color.bg_card'))
    .accessibilityText(this.store.isPro ? '已解锁 Pro' : '查看 Pro 权益并购买')
    .onClick(() => this.openPro())
  }

  @Builder
  hub() {
    Column({ space: Space.m }) {
      this.proCard()
      SettingsGroup({ inset: 0 }) {
        SettingsRow({
          title: '播放与提醒',
          subtitle: '渐弱、耳机暂停、就寝提醒与床头钟',
          showArrow: true,
          isLast: false,
          onRowClick: (): void => {
            this.section = 'playback';
          }
        })
        SettingsRow({
          title: '数据',
          subtitle: '备份、WebDAV 同步与睡眠记录',
          showArrow: true,
          isLast: false,
          onRowClick: (): void => {
            this.section = 'data';
          }
        })
        SettingsRow({
          title: '关于',
          subtitle: '协议、联系与版本',
          showArrow: true,
          isLast: true,
          onRowClick: (): void => {
            this.section = 'about';
          }
        })
      }
      Blank().height(Space.xl)
    }
    .width('100%')
  }

  @Builder
  sectionView() {
    Column({ space: 0 }) {
      if (this.section === 'playback') {
        SectionTitle({ text: '助眠偏好', inset: 0 })
        SettingsGroup({ inset: 0 }) {
          SettingsRow({
            title: '结束时平滑渐弱',
            valueText: `${this.store.settings.fadeSeconds} 秒`,
            showArrow: true,
            onRowClick: () => {
              this.fadeOpen = !this.fadeOpen;
            }
          })
          if (this.fadeOpen) {
            Row({ space: 8 }) {
              ForEach(AppConstants.FADE_SECONDS_OPTIONS, (seconds: number) => {
                Button(`${seconds} 秒`)
                  .fontSize(13)
                  .fontWeight(this.store.settings.fadeSeconds === seconds ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(this.store.settings.fadeSeconds === seconds ? $r('app.color.on_accent') : $r('app.color.ink_secondary'))
                  .height(44)
                  .padding({ left: 16, right: 16 })
                  .borderRadius(22)
                  .backgroundColor(this.store.settings.fadeSeconds === seconds ? $r('app.color.accent_strong') : $r('app.color.bg_primary'))
                  .onClick(() => {
                    this.store.setFadeSeconds(seconds);
                    this.fadeOpen = false;
                  })
              }, (seconds: number) => `${seconds}`)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 8, bottom: 12 })
          }
          SettingsRow({
            title: '智能声景递减',
            subtitle: '后半程将细节音轨温和降半',
            showToggle: true,
            toggleOn: this.store.settings.smartStageFade,
            onToggle: (on: boolean) => this.store.setSmartStageFade(on)
          })
          SettingsRow({
            title: '耳机断开自动暂停',
            showToggle: true,
            toggleOn: this.store.settings.pauseOnHeadsetDisconnect,
            onToggle: (on: boolean) => this.store.setPauseOnHeadsetDisconnect(on)
          })
          SettingsRow({
            title: '就寝轻提醒',
            showToggle: true,
            toggleOn: this.store.reminder.enabled,
            onToggle: (on: boolean) => this.applyReminder(on, this.store.reminder.hour, this.store.reminder.minute)
          })
          SettingsRow({
            title: '提醒时间',
            valueText: `${this.pad(this.store.reminder.hour)}:${this.pad(this.store.reminder.minute)}`,
            showArrow: true,
            rowEnabled: this.store.reminder.enabled,
            isLast: true,
            onRowClick: () => this.pickTime()
          })
        }

        SectionTitle({ text: '呼吸与床头工具', inset: 0 })
        SettingsGroup({ inset: 0 }) {
          SettingsRow({
            title: '床头微光时钟',
            showArrow: true,
            isPro: !this.store.isPro,
            onRowClick: () => this.openBedsideClock()
          })
          SettingsRow({
            title: '呼吸提示音',
            showToggle: true,
            toggleOn: this.store.settings.breatheTone,
            onToggle: (on: boolean) => this.store.setBreatheTone(on)
          })
          SettingsRow({
            title: '闭眼轻震动',
            showToggle: true,
            toggleOn: this.store.settings.breatheHaptics,
            onToggle: (on: boolean) => this.store.setBreatheHaptics(on)
          })
          SettingsRow({
            title: '减弱循环光效',
            showToggle: true,
            toggleOn: this.store.settings.reduceMotion,
            isLast: true,
            onToggle: (on: boolean) => this.store.setReduceMotion(on)
          })
        }

        SectionTitle({ text: '桌面服务卡片', inset: 0 })
        Column({ space: Space.xxs }) {
          Text('支持 1×2 迷你条、2×2 一键入睡与 2×4 助眠看板')
            .fontSize(Type.body)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ink_primary'))
            .width('100%')
          Text('在系统桌面长按「治愈睡眠」图标 → 点击「服务卡片」，即可将喜欢的尺寸添加到桌面。')
            .fontSize(Type.bodySm)
            .lineHeight(20)
            .fontColor($r('app.color.ink_secondary'))
            .width('100%')
        }
        .width('100%')
        .padding(Space.m)
        .borderRadius(Radius.card)
        .backgroundColor($r('app.color.bg_card'))

        Blank().height(Space.xl)
      } else if (this.section === 'data') {
        SectionTitle({ text: '本地备份', inset: 0 })
        SettingsGroup({ inset: 0 }) {
          SettingsRow({
            title: '导出本地备份',
            subtitle: '保存我的配方、睡眠日记与偏好',
            showArrow: true,
            onRowClick: () => {
              this.exportBackup().catch(() => ToastQueue.show('导出失败'));
            }
          })
          SettingsRow({
            title: '从备份文件恢复',
            subtitle: '支持智能合并或完整覆盖',
            showArrow: true,
            isLast: true,
            onRowClick: () => {
              this.pickRestore().catch(() => ToastQueue.show('读取失败'));
            }
          })
        }

        SectionTitle({ text: 'WebDAV 云同步（可选）', inset: 0 })
        Column({ space: Space.s }) {
          TextInput({ text: this.davUrl, placeholder: 'WebDAV 地址（如 https://dav.jianguoyun.com/dav/cozysleep/）' })
            .height(46)
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.ink_primary'))
            .placeholderColor($r('app.color.ink_secondary'))
            .caretColor($r('app.color.accent_text'))
            .backgroundColor($r('app.color.bg_primary'))
            .borderRadius(Radius.control)
            .border({ width: 1, color: $r('app.color.field_border') })
            .onChange((v: string) => {
              this.davUrl = v;
            })
          TextInput({ text: this.davUser, placeholder: '用户名 / 邮箱' })
            .height(46)
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.ink_primary'))
            .placeholderColor($r('app.color.ink_secondary'))
            .caretColor($r('app.color.accent_text'))
            .backgroundColor($r('app.color.bg_primary'))
            .borderRadius(Radius.control)
            .border({ width: 1, color: $r('app.color.field_border') })
            .onChange((v: string) => {
              this.davUser = v;
            })
          TextInput({ text: this.davPass, placeholder: '应用密码 / Token' })
            .type(InputType.Password)
            .height(46)
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.ink_primary'))
            .placeholderColor($r('app.color.ink_secondary'))
            .caretColor($r('app.color.accent_text'))
            .backgroundColor($r('app.color.bg_primary'))
            .borderRadius(Radius.control)
            .border({ width: 1, color: $r('app.color.field_border') })
            .onChange((v: string) => {
              this.davPass = v;
            })

          Row() {
            Column({ space: 2 }) {
              Text('启动时自动同步')
                .fontSize(Type.body)
                .fontColor($r('app.color.ink_primary'))
              Text('合并自定义配方、睡眠日记与偏好')
                .fontSize(Type.caption)
                .fontColor($r('app.color.ink_secondary'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.davAutoSync })
              .selectedColor($r('app.color.accent_strong'))
              .accessibilityText('启动时自动同步')
              .onChange((on: boolean) => {
                this.davAutoSync = on;
                this.saveDavDraft().catch(() => {
                });
              })
          }
          .width('100%')
          .constraintSize({ minHeight: 48 })

          Row({ space: Space.s }) {
            CozyButton({
              text: this.davBusy ? '连接中…' : '测试连接',
              kind: 'ghost',
              compact: true,
              fill: false,
              active: !this.davBusy,
              onTap: () => {
                this.testDavConnection().catch(() => {
                  this.davBusy = false;
                });
              }
            })
              .layoutWeight(1)
            CozyButton({
              text: this.davBusy ? '同步中…' : '立即同步',
              compact: true,
              fill: false,
              active: !this.davBusy,
              onTap: () => {
                this.syncDavNow().catch(() => {
                  this.davBusy = false;
                });
              }
            })
              .layoutWeight(1)
          }
          .width('100%')

          if (this.dav.config.lastStatus.length > 0) {
            Text(`${this.dav.config.lastStatus}${this.dav.config.lastSyncAt > 0 ? ' · ' + this.formatSyncTime(this.dav.config.lastSyncAt) : ''}`)
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
              .width('100%')
          }
        }
        .width('100%')
        .padding(Space.m)
        .borderRadius(Radius.card)
        .backgroundColor($r('app.color.bg_card'))

        SectionTitle({ text: '睡眠统计概览', inset: 0 })
        Row({ space: 0 }) {
          this.stat(`${this.store.stats.nights}`, '累计陪伴')
          this.stat(`${this.store.stats.streak}`, '连续夜晚')
          this.stat(`${this.store.stats.avgMinutes}`, '平均分钟')
          this.stat(`${this.store.stats.thisWeek}`, '本周')
        }
        .width('100%')
        .padding({ top: 18, bottom: 18 })
        .backgroundColor($r('app.color.bg_card'))
        .borderRadius(20)

        Blank().height(Space.xl)
      } else {
        SettingsGroup({ inset: 0 }) {
          SettingsRow({
            title: '给个好评',
            showArrow: true,
            onRowClick: () => {
              this.rate().catch(() => {
              });
            }
          })
          SettingsRow({
            title: '联系我们',
            subtitle: AppConstants.SUPPORT_EMAIL,
            showArrow: true,
            onRowClick: () => this.onContactTap()
          })
          SettingsRow({
            title: '隐私政策',
            showArrow: true,
            onRowClick: () => this.openLegal('privacy')
          })
          SettingsRow({
            title: '用户服务协议',
            showArrow: true,
            onRowClick: () => this.openLegal('agreement')
          })
          SettingsRow({
            title: '版本',
            valueText: this.version,
            isLast: true,
            onRowClick: () => this.onVersionTap()
          })
        }
        Blank().height(Space.xl)
      }
    }
    .width('100%')
  }

  build() {
    Stack() {
      Column() {
        AppTopBar({
          title: this.topTitle(),
          onBack: () => this.handleBack()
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
            .padding({ left: Space.l, right: Space.l, top: Space.xs })
          }
          .width('100%')
          .height('100%')
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.bg_primary'))
      .bindSheet(this.store.showProSheet, this.proSheet(), this.proSheetOptions())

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
              text: '合并数据',
              compact: true,
              fill: false,
              onTap: () => this.applyRestore(false)
            })
              .layoutWeight(1)
            CozyButton({
              text: '全部覆盖',
              kind: 'danger',
              compact: true,
              fill: false,
              onTap: () => {
                this.confirmOverwrite = true;
              }
            })
              .layoutWeight(1)
          }
          .width('100%')
          CozyButton({
            text: '取消',
            kind: 'ghost',
            compact: true,
            onTap: () => {
              this.restorePreview = null;
            }
          })
        }
        .width('100%')
      }

      ConfirmDialog({
        show: this.confirmOverwrite,
        title: '确认全部覆盖',
        message: '将用备份文件替换当前配方、睡眠记录、偏好与定时，此操作不可撤销。',
        confirmLabel: '确认覆盖',
        danger: true,
        onCancel: () => {
          this.confirmOverwrite = false;
        },
        onConfirm: () => this.applyRestore(true)
      })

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
          Text(`邮箱已复制到剪贴板，欢迎随时来信：\n${AppConstants.SUPPORT_EMAIL}`)
            .fontSize(14)
            .lineHeight(22)
            .fontColor($r('app.color.ink_secondary'))
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
          CozyButton({
            text: '知道了',
            compact: true,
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
            text: '关闭',
            compact: true,
            onTap: () => {
              this.showDiag = false;
            }
          })
        }
        .width('100%')
        .constraintSize({ maxHeight: 420 })
      }

      ToastHost()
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
    const diaryPart = preview.diaryCount > 0 ? `、${preview.diaryCount} 条睡眠日记` : '';
    const mixPart = preview.payload.mix.length > 0 ? `、${preview.payload.mix.length} 轨当前混音` : '';
    return `备份包含 ${preview.recipeCount} 个配方${diaryPart}${mixPart}。\n\n「合并数据」保留现有数据并追加新项；「全部覆盖」将替换全部配方、记录与偏好。`;
  }
}
