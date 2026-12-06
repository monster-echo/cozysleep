/** 模板快捷卡：空状态下让用户一点就产出第一条内容。 */
export interface QuickAction {
  title: string;
  subtitle: string;
}

/**
 * 空状态：插画槽位 + 一句话 + 2–4 张模板快捷卡。
 * 首次启动不做多页引导轮播，直接是带模板的空状态。
 */
@ComponentV2
export struct EmptyState {
  @Param title: string = '';
  @Param message: string = '';
  @Param actions: QuickAction[] = [];
  @Param columns: number = 2;
  @BuilderParam illustration: () => void = this.emptyIllustration;
  @Event onAction: (index: number) => void = () => {};

  @Builder
  emptyIllustration() {
  }

  @Builder
  actionCard(action: QuickAction, index: number) {
    Column({ space: 4 }) {
      Text(action.title)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_primary'))
        .maxLines(1)
      Text(action.subtitle)
        .fontSize(12)
        .fontColor($r('app.color.ink_secondary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(88)
    .padding(12)
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .border({ width: 1, color: $r('app.color.line') })
    .alignItems(HorizontalAlign.Start)
    .justifyContent(FlexAlign.Center)
    .onClick(() => this.onAction(index))
  }

  build() {
    Column({ space: 14 }) {
      this.illustration()
      Text(this.title)
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_primary'))
        .textAlign(TextAlign.Center)
      Text(this.message)
        .fontSize(14)
        .lineHeight(22)
        .fontColor($r('app.color.ink_secondary'))
        .textAlign(TextAlign.Center)
      if (this.actions.length > 0) {
        Grid() {
          ForEach(this.actions, (action: QuickAction, index: number) => {
            GridItem() {
              this.actionCard(action, index)
            }
          }, (action: QuickAction) => action.title)
        }
        .columnsTemplate(this.columns === 1 ? '1fr' : this.columns === 3 ? '1fr 1fr 1fr' : '1fr 1fr')
        .columnsGap(10)
        .rowsGap(10)
        .height(Math.ceil(this.actions.length / this.columns) * 98)
        .width('100%')
        .margin({ top: 6 })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 24, bottom: 24 })
  }
}
