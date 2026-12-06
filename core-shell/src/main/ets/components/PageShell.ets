/**
 * 独立页面的通用窗体：只做「宽度上限 + 居中」。
 * 采用 layoutWeight(1) 填充顶栏下方的剩余高度，避免与 AppTopBar 叠加时溢出视口。
 */
@ComponentV2
export struct PageShell {
  /** 内容宽度上限；<=0 时铺满 */
  @Param maxWidth: number = 760;
  @BuilderParam content: () => void = this.emptyContent;

  @Builder
  emptyContent() {
  }

  build() {
    Row() {
      Column() {
        this.content()
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: this.maxWidth > 0 ? this.maxWidth : '100%' })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }
}
