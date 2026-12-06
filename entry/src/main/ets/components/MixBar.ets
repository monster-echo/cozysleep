import { MixEngine } from 'core-audio';
import { Radius, Space, Type } from '../common/Theme';
import { SleepStore } from '../services/SleepStore';

/**
 * 「当前混音」浮条：emoji 阵容 + 名称 + 轨数 + 可选播放/暂停键 + 箭头。
 * 首页用于拉起混音抽屉；声音库底部开启 showPlayToggle 后可直接一键起播/暂停并微调。
 */
@ComponentV2
export struct MixBar {
  @Param showPlayToggle: boolean = false;
  @Local store: SleepStore = SleepStore.getInstance();
  @Local engine: MixEngine = MixEngine.getInstance();

  build() {
    Row({ space: Space.xs }) {
      Row({ space: Space.xs }) {
        Text(this.store.mixEmoji || '🌙')
          .fontSize(20)
          .maxLines(1)
        Text(this.store.recipeLabel)
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(`${this.store.mix.length}/${this.store.maxTracks} 轨`)
          .fontSize(Type.bodySm)
          .fontColor($r('app.color.ink_secondary'))
          .margin({ left: 2 })
      }
      .layoutWeight(1)
      .height('100%')
      .alignItems(VerticalAlign.Center)
      .accessibilityText(`调节当前混音，共 ${this.store.mix.length} 轨`)
      .onClick(() => {
        this.store.showMixSheet = true;
      })

      if (this.showPlayToggle) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(this.engine.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
            .fontSize(18)
            .fontColor([$r('app.color.on_accent')])
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor($r('app.color.accent_strong'))
        .accessibilityText(this.engine.isPlaying ? '暂停当前混音' : '播放当前混音')
        .onClick(() => {
          this.store.togglePlay().catch(() => {
          });
        })
      } else {
        Image($r('app.media.ic_shell_chevron_right'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.ink_secondary'))
          .accessibilityLevel('no')
          .onClick(() => {
            this.store.showMixSheet = true;
          })
      }
    }
    .width('100%')
    .height(56)
    .backgroundColor($r('app.color.bg_card'))
    .borderRadius(Radius.control)
    .padding({ left: Space.m, right: Space.s })
  }
}
