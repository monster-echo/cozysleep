import { IapProductDisplay } from '../IapService';

export interface ProBenefit {
  icon: Resource;
  title: string;
  desc: string;
}

/**
 * Pro 购买页统一模板：顶部品牌区 → 标题 → 权益列表（含副标题） → 购买按钮（同步到真实价格后可点） → 重试 / 恢复购买。
 */
@ComponentV2
export struct ProStoreView {
  @Param title: string = '';
  @Param subtitle: string = '一次买断 · 永久使用';
  @Param benefits: ProBenefit[] = [];
  @Param comparison: string[] = [];
  @Param product: IapProductDisplay | undefined = undefined;
  /** 价格是否来自应用市场查询结果；未同步时禁用主购买按钮，避免以未知价格发起下单 */
  @Param priceKnown: boolean = false;
  @Param catalogLoading: boolean = false;
  @Param isPro: boolean = false;
  @Param busy: boolean = false;
  @Param iapSupported: boolean = true;
  @Param statusMsg: string = '';
  @BuilderParam hero: () => void = this.emptyHero;
  @Event onBuy: () => void = () => {};
  @Event onRestore: () => void = () => {};
  @Event onRetryCatalog: () => void = () => {};

  @Local comparisonOpen: boolean = false;

  @Builder
  emptyHero() {
  }

  private canBuy(): boolean {
    return !this.busy && !this.isPro && this.iapSupported && !this.catalogLoading;
  }

  private buyLabel(): string {
    if (this.busy) {
      return '处理中…';
    }
    if (this.isPro) {
      return '已解锁';
    }
    if (!this.iapSupported) {
      return '立即解锁';
    }
    if (this.catalogLoading) {
      return '正在获取商品…';
    }
    const price = this.priceKnown && this.product ? this.product.priceText : '';
    return price ? `${price} 立即解锁` : '立即解锁';
  }

  @Builder
  benefitRow(benefit: ProBenefit) {
    Row({ space: 12 }) {
      Column() {
        Image(benefit.icon)
          .width(24)
          .height(24)
          .fillColor($r('app.color.accent_text'))
      }
      .width(44)
      .height(44)
      .borderRadius(14)
      .backgroundColor($r('app.color.accent_soft'))
      .justifyContent(FlexAlign.Center)

      Column({ space: 3 }) {
        Text(benefit.title)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
        if (benefit.desc.length > 0) {
          Text(benefit.desc)
            .fontSize(13)
            .lineHeight(19)
            .fontColor($r('app.color.ink_secondary'))
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
  }

  build() {
    Column({ space: 16 }) {
      this.hero()

      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .textAlign(TextAlign.Center)
        Text(this.subtitle)
          .fontSize(13)
          .fontColor($r('app.color.ink_secondary'))
          .textAlign(TextAlign.Center)
      }
      .width('100%')

      Column() {
        ForEach(this.benefits, (benefit: ProBenefit) => {
          this.benefitRow(benefit)
        }, (benefit: ProBenefit) => benefit.title)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(20)

      if (this.comparison.length > 0) {
        Column({ space: 10 }) {
          Row() {
            Text('免费版与 Pro 对比')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.ink_primary'))
              .layoutWeight(1)
            Text(this.comparisonOpen ? '收起' : '展开')
              .fontSize(13)
              .fontColor($r('app.color.accent_text'))
          }
          .width('100%')
          .constraintSize({ minHeight: 44 })
          .onClick(() => {
            this.comparisonOpen = !this.comparisonOpen;
          })
          if (this.comparisonOpen) {
            ForEach(this.comparison, (row: string) => {
              Text(row)
                .fontSize(13)
                .lineHeight(21)
                .fontColor($r('app.color.ink_secondary'))
                .width('100%')
            }, (row: string) => row)
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor($r('app.color.bg_card'))
        .borderRadius(20)
        .alignItems(HorizontalAlign.Start)
      }

      if (this.statusMsg) {
        Text(this.statusMsg)
          .fontSize(13)
          .lineHeight(20)
          .fontColor($r('app.color.ink_primary'))
          .padding(12)
          .width('100%')
          .borderRadius(12)
          .backgroundColor($r('app.color.accent_soft'))
      }

      Button(this.buyLabel())
        .width('100%')
        .height(50)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.on_accent'))
        .backgroundColor(this.isPro ? $r('app.color.pro_gold') : $r('app.color.accent_strong'))
        .borderRadius(16)
        .enabled(this.canBuy())
        .opacity(this.canBuy() || this.isPro ? 1 : 0.45)
        .accessibilityText(this.canBuy() || this.isPro ? this.buyLabel() : '暂不可购买')
        .onClick(() => this.onBuy())

      if (!this.isPro && this.iapSupported && !this.catalogLoading && !this.priceKnown) {
        Button('重新获取商品信息')
          .width('100%')
          .height(44)
          .fontSize(15)
          .fontColor($r('app.color.accent_text'))
          .backgroundColor($r('app.color.accent_soft'))
          .borderRadius(14)
          .enabled(!this.busy)
          .onClick(() => this.onRetryCatalog())
      }

      if (!this.isPro && this.iapSupported) {
        Button('恢复购买')
          .width('100%')
          .height(44)
          .fontSize(15)
          .fontColor($r('app.color.ink_primary'))
          .backgroundColor(Color.Transparent)
          .borderRadius(14)
          .border({ width: 1, color: $r('app.color.field_border') })
          .enabled(!this.busy)
          .onClick(() => this.onRestore())
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 16, bottom: 32 })
  }
}
