import { Radius, Space, Type } from '../common/Theme';
import { SleepStore } from '../services/SleepStore';

/**
 * 平板横屏 / 2in1：左侧竖排导航。
 * 手机用原生 Tabs 的底部栏（见 pages/Index.ets），这里只保留宽屏形态。
 */
@ComponentV2
export struct CozySideRail {
  @Local store: SleepStore = SleepStore.getInstance();
  @Event onSelect: (index: number) => void = () => {};

  @Builder
  item(index: number, icon: Resource, label: string) {
    Column({ space: Space.xxs }) {
      SymbolGlyph(icon)
        .fontSize(24)
        .fontColor([this.store.tab === index ? $r('app.color.accent_text') : $r('app.color.ink_secondary')])
      Text(label)
        .fontSize(Type.caption)
        .fontWeight(this.store.tab === index ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(this.store.tab === index ? $r('app.color.accent_text') : $r('app.color.ink_secondary'))
    }
    .width('100%')
    .height(68)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Radius.control)
    .backgroundColor(this.store.tab === index ? $r('app.color.accent_soft') : Color.Transparent)
    .accessibilityText(label)
    .accessibilitySelected(this.store.tab === index)
    .onClick(() => {
      this.onSelect(index);
    })
  }

  build() {
    Column({ space: Space.xxs }) {
      Image($r('app.media.ic_brand_sleep'))
        .width(40)
        .height(40)
        .borderRadius(Radius.small)
        .margin({ top: Space.m, bottom: Space.s })
      this.item(0, $r('sys.symbol.moon_fill'), '入睡')
      this.item(1, $r('sys.symbol.waveform'), '声音库')
      this.item(2, $r('sys.symbol.wind'), '呼吸')
      this.item(3, $r('sys.symbol.calendar'), '记录')
      Blank()
    }
    .width(88)
    .height('100%')
    .padding({ left: Space.xs, right: Space.xs, bottom: Space.m })
    .backgroundColor($r('app.color.bar_tab'))
    .border({ width: { right: 0.6 }, color: $r('app.color.line') })
  }
}
