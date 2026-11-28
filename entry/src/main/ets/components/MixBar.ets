import { Radius, Space, Type } from '../common/Theme';
import { SleepStore } from '../services/SleepStore';

/**
 * 首页底部的「当前混音」入口：emoji 阵容 + 名称 + 轨数 + 箭头。
 * 三轨的细节已经在 emoji 里，不再写第二行说明。
 */
@ComponentV2
export struct MixBar {
  @Local store: SleepStore = SleepStore.getInstance();

  build() {
    Row({ space: Space.xs }) {
      Text(this.store.mixEmoji)
        .fontSize(20)
        .maxLines(1)
      Text(this.store.recipeLabel)
        .fontSize(Type.body)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.ink_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(`${this.store.mix.length} 轨`)
        .fontSize(Type.bodySm)
        .fontColor($r('app.color.ink_secondary'))
        .margin({ left: 2 })
      Blank()
      Image($r('app.media.ic_shell_chevron_right'))
        .width(16)
        .height(16)
        .fillColor($r('app.color.ink_secondary'))
        .accessibilityLevel('no')
    }
    .width('100%')
    .height(56)
    .backgroundColor($r('app.color.bg_card'))
    .borderRadius(Radius.control)
    .padding({ left: Space.m, right: Space.s })
    .accessibilityText(`调节当前混音，共 ${this.store.mix.length} 轨`)
    .onClick(() => {
      this.store.showMixSheet = true;
    })
  }
}
