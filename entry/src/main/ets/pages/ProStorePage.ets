import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { IapCatalog, IapProductDisplay, IapService, ProStoreView } from 'core-iap';
import { AppTopBar, PageShell, ToastQueue } from 'core-shell';
import { SleepStore } from '../services/SleepStore';

/** P6 Pro 购买页（统一模板）：顶部品牌区 → 标题 → 权益 → 免费 / Pro 对比 → 立即解锁 → 恢复购买。 */
@Entry
@ComponentV2
struct ProStorePage {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local product: IapProductDisplay | undefined = undefined;
  /** 价格是否真的来自应用市场；没同步到就不展示占位价 */
  @Local priceKnown: boolean = false;
  @Local busy: boolean = false;
  @Local statusMsg: string = '';
  @Local iapSupported: boolean = IapService.isSupported();

  aboutToAppear(): void {
    this.product = {
      productId: SleepStore.PRODUCT.productId,
      title: SleepStore.PRODUCT.title,
      priceText: SleepStore.PRODUCT.priceText,
      description: SleepStore.PRODUCT.description,
      originalPriceText: ''
    };
    if (!this.iapSupported) {
      return;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    IapService.queryProducts(context, [SleepStore.PRODUCT]).then((catalog: IapCatalog) => {
      if (catalog.items.length > 0) {
        this.product = catalog.items[0];
      }
      this.priceKnown = catalog.fromStore;
    }).catch((e: Error) => {
      hilog.warn(0x0001, 'CozyPro', 'queryProducts failed: %{public}s', e.message);
    });
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private async buy(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const message = await this.store.buyPro(context);
    this.busy = false;
    this.statusMsg = message;
    if (this.store.isPro) {
      ToastQueue.show('已解锁 Pro，晚安');
    }
  }

  private async restore(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const message = await this.store.restorePro(context);
    this.busy = false;
    this.statusMsg = message;
  }

  /** 只有市场返回的价格才进文案；没同步到就不写价格 */
  private heroLine(): string {
    const price = this.priceKnown && this.product ? this.product.priceText : '';
    return price ? `${price} 永久解锁` : '永久解锁';
  }

  @Builder
  hero() {
    Column({ space: 8 }) {
      Image($r('app.media.ic_brand_sleep'))
        .width(64)
        .height(64)
        .borderRadius(17)
      Text('一次买断 · 安稳整夜')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_primary'))
      Text(this.heroLine())
        .fontSize(13)
        .fontColor($r('app.color.ink_secondary'))
    }
    .width('100%')
    .padding({ top: 20, bottom: 22 })
    .borderRadius(22)
    .linearGradient({ angle: 135, colors: [['#1D2442', 0], ['#222950', 1]] })
    .border({ width: 1, color: '#3C477A' })
  }

  build() {
    Column() {
      AppTopBar({
        title: '治愈睡眠 Pro',
        onBack: () => this.getUIContext().getRouter().back()
      })
      PageShell({ maxWidth: 760 }) {
        Scroll() {
          ProStoreView({
            title: this.store.isPro ? 'Pro 已永久激活' : '解锁治愈睡眠 Pro',
            subtitle: '一次买断 · 永久使用',
            benefits: [
              { icon: $r('app.media.ic_benefit_sound'), title: '40+ 无缝循环助眠音与双耳节拍',
                desc: '自然雨声、夜晚虫鸣、细腻室内环境音，持续更新' },
              { icon: $r('app.media.ic_benefit_mix'), title: '最多 6 轨自由混音，配方不限数量',
                desc: '调配并永久保存你的专属入睡声音组合' },
              { icon: $r('app.media.ic_benefit_breathe'), title: '全部呼吸引导模式与床头微光时钟',
                desc: '箱式放松呼吸 · 极暗暖色夜间时钟' },
              { icon: $r('app.media.ic_benefit_card'), title: '迷你入睡条桌面卡片',
                desc: '睡前点一下桌面，直接播放今晚配方' }
            ],
            product: this.product,
            priceKnown: this.priceKnown,
            isPro: this.store.isPro,
            busy: this.busy,
            iapSupported: this.iapSupported,
            statusMsg: this.statusMsg,
            hero: this.hero,
            onBuy: () => {
              this.buy().catch(() => {
                this.busy = false;
              });
            },
            onRestore: () => {
              this.restore().catch(() => {
                this.busy = false;
              });
            }
          })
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
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }


}
