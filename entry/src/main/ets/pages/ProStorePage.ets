import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { IapCatalog, IapProductDisplay, IapService, ProStoreView } from 'core-iap';
import { AppTopBar, PageShell, ToastHost } from 'core-shell';
import { SleepStore } from '../services/SleepStore';

/** P6 Pro 购买页：顶部品牌区 → 权益详情 → 立即解锁 / 重新获取 / 恢复购买。 */
@Entry
@ComponentV2
struct ProStorePage {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local product: IapProductDisplay | undefined = undefined;
  @Local priceKnown: boolean = false;
  @Local catalogLoading: boolean = false;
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
    this.loadCatalog();
    if (!this.store.isPro) {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.store.silentRestorePro(context).then((restored: boolean) => {
        if (restored) {
          this.statusMsg = '已为你自动恢复历史买断权益';
        }
      }).catch(() => {
      });
    }
  }

  private loadCatalog(): void {
    if (!this.iapSupported || this.catalogLoading) {
      return;
    }
    this.catalogLoading = true;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    IapService.queryProducts(context, [SleepStore.PRODUCT]).then((catalog: IapCatalog) => {
      if (catalog.items.length > 0) {
        this.product = catalog.items[0];
      }
      this.priceKnown = catalog.fromStore;
      this.catalogLoading = false;
    }).catch((e: Error) => {
      this.catalogLoading = false;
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
    const res = await this.store.buyProAction(context);
    this.busy = false;
    this.statusMsg = res.message;
    if (!res.success && res.alreadyOwned) {
      await this.restore();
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
    .linearGradient({
      angle: 135,
      colors: [[$r('app.color.pro_hero_start'), 0], [$r('app.color.pro_hero_end'), 1]]
    })
    .border({ width: 1, color: $r('app.color.pro_hero_border') })
  }

  build() {
    Stack() {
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
                {
                  icon: $r('app.media.ic_benefit_sound'),
                  title: '40+ 无缝循环助眠音与双耳节拍',
                  desc: '暴雨、篝火、深夜列车、鲸歌与 3Hz/6Hz 双耳节拍完整解锁'
                },
                {
                  icon: $r('app.media.ic_benefit_mix'),
                  title: '最多 6 轨自由混音，配方不限数量',
                  desc: '随心叠加细腻环境音，永久收藏你的专属入睡配方'
                },
                {
                  icon: $r('app.media.ic_benefit_breathe'),
                  title: '6 种呼吸模式、自定义节拍与床头微光钟',
                  desc: '解锁箱式放松、生理叹息、4-8 松弛、自定义呼吸秒数与暖色床头钟'
                },
                {
                  icon: $r('app.media.ic_benefit_card'),
                  title: '桌面多尺寸服务卡片 Pro 配方直达',
                  desc: '在桌面 1×2、2×2、2×4 卡片一键起播任意 Pro 专属混音配方'
                }
              ],
              product: this.product,
              priceKnown: this.priceKnown,
              catalogLoading: this.catalogLoading,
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
              },
              onRetryCatalog: () => {
                this.loadCatalog();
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

      ToastHost()
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
