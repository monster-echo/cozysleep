import { common } from '@kit.AbilityKit';
import { KeyCode } from '@kit.InputKit';
import { PrivacyConsentDialog, PrivacyConsentText, ToastHost } from 'core-shell';
import { Motion, Space, Type } from '../common/Theme';
import { LegalDocParams } from '../common/Types';
import { CozySideRail } from '../components/CozyTabBar';
import { MixSheet } from '../components/MixSheet';
import { ProSheet } from '../components/ProSheet';
import { LaunchIntent } from '../services/LaunchIntent';
import { SleepStore } from '../services/SleepStore';
import { BreatheView } from '../views/BreatheView';
import { SleepHomeView } from '../views/SleepHomeView';
import { SoundLibraryView } from '../views/SoundLibraryView';

/** 首启隐私弹窗文案：说清楚「不录音、不上传、纯本地」。 */
const CONSENT: PrivacyConsentText = {
  appName: '治愈睡眠',
  tagline: '极暗护眼 · 无干扰 · 纯本地白噪音混音',
  points: [
    '不申请麦克风、定位、通讯录等敏感权限，不录音、不做睡眠监测、不上传任何数据。',
    '声音全部内置在安装包里；配方、偏好与入睡记录只保存在本机，卸载即清。没有账号，也没有服务器。',
    '网络只在你购买或恢复 Pro 时由华为应用内支付使用，其余功能开着飞行模式照常可用。'
  ]
};

/**
 * 应用外壳：手机 / 折叠屏用原生 Tabs（可横滑）；平板横屏与 2in1 换成左侧导航栏。
 * 混音微调与 Pro 预览是两个半模态；首启隐私同意弹窗盖在最上层。
 */
@Entry
@ComponentV2
struct Index {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local consentVisible: boolean = false;

  aboutToAppear(): void {
    this.consentVisible = !this.store.privacyAccepted;
    this.applyIntent(LaunchIntent.take());
    // 2in1：空格播放 / 暂停，根节点拿到按键（个别设备上申请焦点会抛错，不影响其它功能）
    try {
      this.getUIContext().getFocusController().requestFocus('cozyRoot');
    } catch (_e) {
      // 无焦点也只是用不了空格键
    }
  }

  onPageShow(): void {
    // 桌面卡片 / 就寝提醒把已在后台的 App 拉回前台时走这里，而不会重新 aboutToAppear
    this.applyIntent(LaunchIntent.take());
    this.store.refreshStats();
  }

  private applyIntent(code: string): void {
    if (code === LaunchIntent.SLEEP_NOW && this.store.privacyAccepted) {
      this.store.quickSleep().catch(() => {
      });
    } else if (code === LaunchIntent.BEDTIME) {
      this.store.tab = 0;
    }
  }

  @Builder
  mixSheet() {
    MixSheet()
  }

  @Builder
  proSheet() {
    ProSheet()
  }

  @Builder
  brandLogo() {
    Image($r('app.media.ic_brand_sleep'))
      .width(40)
      .height(40)
      .borderRadius(12)
      .accessibilityLevel('no')
  }

  /** Tab 栏只放图标和两个字：睡前不需要多读。 */
  @Builder
  tabItem(index: number, icon: Resource, label: string) {
    Column({ space: Space.xxs }) {
      SymbolGlyph(icon)
        .fontSize(22)
        .fontColor([this.store.tab === index ? $r('app.color.accent_text') : $r('app.color.ink_secondary')])
      Text(label)
        .fontSize(Type.caption)
        .fontWeight(this.store.tab === index ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(this.store.tab === index ? $r('app.color.accent_text') : $r('app.color.ink_secondary'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .accessibilityText(label)
  }

  /** 半模态的尺寸：手机从底部升起铺满宽度；平板 / 2in1 居中、定宽。 */
  private sheetOptions(fitContent: boolean, dragBar: boolean, onClose: () => void): SheetOptions {
    const wide = this.store.breakpoint !== 'sm';
    const options: SheetOptions = {
      height: fitContent && wide ? SheetSize.FIT_CONTENT : SheetSize.MEDIUM,
      dragBar: dragBar,
      showClose: false,
      preferType: wide ? SheetType.CENTER : SheetType.BOTTOM,
      width: wide ? 560 : undefined,
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: onClose
    };
    return options;
  }

  build() {
    Stack() {
      Row() {
        if (this.store.breakpoint === 'lg') {
          CozySideRail({
            onSelect: (index: number) => {
              this.store.tab = index;
            }
          })
        }
        // 外层 Row 把内容列在剩余宽度里水平居中；内容列限宽 760，宽屏下标题与网格左缘对齐
        Row() {
          Column() {
            Tabs({ barPosition: BarPosition.End, index: this.store.tab }) {
              TabContent() {
                SleepHomeView()
              }
              .tabBar(this.tabItem(0, $r('sys.symbol.moon_fill'), '入睡'))

              TabContent() {
                SoundLibraryView()
              }
              .tabBar(this.tabItem(1, $r('sys.symbol.waveform'), '声音库'))

              TabContent() {
                BreatheView()
              }
              .tabBar(this.tabItem(2, $r('sys.symbol.wind'), '呼吸'))
            }
            .width('100%')
            .layoutWeight(1)
            .barMode(BarMode.Fixed)
            .barHeight(this.store.breakpoint === 'lg' ? 0 : 56)
            .barBackgroundColor($r('app.color.bar_tab'))
            .divider({ strokeWidth: 0.6, color: $r('app.color.line') })
            .animationDuration(Motion.standard)
            .onChange((index: number) => {
              this.store.tab = index;
            })
          }
          .width('100%')
          .height('100%')
          .bindSheet(this.store.showProSheet, this.proSheet(),
            this.sheetOptions(true, true, () => {
              this.store.showProSheet = false;
            }))
        }
        .layoutWeight(1)
        .height('100%')
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.bg_primary'))

      ToastHost()

      PrivacyConsentDialog({
        show: this.consentVisible,
        text: CONSENT,
        logo: this.brandLogo,
        onAccept: () => {
          this.store.acceptPrivacy();
          this.consentVisible = false;
        },
        onDecline: () => {
          const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
          context.terminateSelf().catch(() => {
          });
        },
        onOpenDoc: (docType: string) => {
          const params: LegalDocParams = { docType: docType };
          this.getUIContext().getRouter().pushUrl({ url: 'pages/LegalDocPage', params: params });
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .id('cozyRoot')
    .focusable(true)
    .onKeyEvent((event: KeyEvent) => {
      if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_SPACE) {
        this.store.togglePlay().catch(() => {
        });
      }
    })
    .bindSheet(this.store.showMixSheet, this.mixSheet(),
      this.sheetOptions(true, false, () => {
        this.store.showMixSheet = false;
      }))
  }
}
