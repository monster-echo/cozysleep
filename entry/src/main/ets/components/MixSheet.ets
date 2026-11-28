import { SheetHeader } from 'core-shell';
import { SoundDef } from '../common/Types';
import { SoundCatalog } from '../data/SoundCatalog';
import { CozyButton, IconBtn } from './CozyUi';
import { SleepStore, TrackView } from '../services/SleepStore';

/**
 * 混音里的一行：图标 + 名称 + 粗触控音量滑块 + 移除。
 * 音量按 soundId 从状态中心取（不把数值当参数快照传进来，否则拖完不刷新）。
 */
@ComponentV2
struct MixRow {
  @Param soundId: string = '';
  @Param isLast: boolean = false;
  @Local store: SleepStore = SleepStore.getInstance();

  private defOf(): SoundDef | null {
    return SoundCatalog.find(this.soundId);
  }

  private percent(): number {
    return Math.round(this.store.volumeOf(this.soundId) * 100);
  }

  build() {
    if (this.defOf()) {
      Row({ space: 12 }) {
        Text(this.defOf()!.emoji)
          .fontSize(20)
        Text(this.defOf()!.name)
          .fontSize(15)
          .fontColor($r('app.color.ink_primary'))
          .maxLines(1)
          .width(64)

        Slider({ value: this.store.volumeOf(this.soundId), min: 0, max: 1, step: 0.05 })
          .layoutWeight(1)
          .trackThickness(3)
          .trackColor($r('app.color.line_strong'))
          .selectedColor($r('app.color.accent'))
          .blockColor($r('app.color.ink_bright'))
          .blockSize({ width: 20, height: 20 })
          .accessibilityText(`${this.defOf()!.name} 音量`)
          .accessibilityDescription(`${this.percent()}%`)
          .onChange((value: number) => {
            this.store.setVolume(this.soundId, value);
          })

        Text(`${this.percent()}%`)
          .fontSize(13)
          .fontColor($r('app.color.ink_secondary'))
          .width(40)
          .textAlign(TextAlign.End)

        IconBtn({
          icon: $r('sys.symbol.xmark'),
          iconSize: 16,
          tint: $r('app.color.ink_secondary'),
          label: `移除 ${this.defOf()!.name}`,
          bg: $r('app.color.transparent'),
          onTap: () => this.store.removeSound(this.soundId)
        })
      }
      .width('100%')
      .constraintSize({ minHeight: 56 })
      .padding({ left: 12, right: 4 })
      .border({ width: { bottom: this.isLast ? 0 : 0.6 }, color: $r('app.color.line') })
    }
  }
}

/** P3 当前混音微调抽屉：各轨独立音量 + 保存为我的配方 + 全部静音重置。 */
@ComponentV2
export struct MixSheet {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local naming: boolean = false;
  @Local draftName: string = '';

  build() {
    Column() {
      SheetHeader({ title: '调节当前混音' })

      Scroll() {
        Column() {
          if (this.store.trackViews.length === 0) {
            Text('还没有选声音，去「声音库」挑几个吧')
              .fontSize(14)
              .lineHeight(22)
              .fontColor($r('app.color.ink_secondary'))
              .padding({ top: 18, bottom: 18, left: 12, right: 12 })
              .width('100%')
          }
          ForEach(this.store.trackViews, (view: TrackView, index: number) => {
            MixRow({
              soundId: view.track.soundId,
              isLast: index === this.store.trackViews.length - 1
            })
          }, (view: TrackView) => view.track.soundId)
        }
        .width('100%')
        .backgroundColor($r('app.color.bg_card'))
        .borderRadius(20)
        .border({ width: 1, color: $r('app.color.line') })
        .padding({ left: 16, right: 16 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 380 })
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      // 固定在抽屉底部：抽屉再高，动作也贴着拇指
      Column({ space: 12 }) {
        if (this.store.trackViews.length > 0) {
          if (this.naming) {
            Row({ space: 8 }) {
              TextInput({ placeholder: '给这个配方起个名字', text: this.draftName })
                .maxLength(16)
                .layoutWeight(1)
                .height(46)
                .fontSize(15)
                .fontColor($r('app.color.ink_primary'))
                .placeholderColor($r('app.color.ink_secondary'))
                .backgroundColor($r('app.color.bg_card'))
                .borderRadius(14)
                .border({ width: 1, color: $r('app.color.accent') })
                .onChange((value: string) => {
                  this.draftName = value;
                })
              CozyButton({
                text: '保存', compact: true, fill: false,
                onTap: () => {
                  if (this.store.saveCurrentAsRecipe(this.draftName)) {
                    this.naming = false;
                    this.draftName = '';
                    this.store.showMixSheet = false;
                  }
                }
              })
              CozyButton({
                text: '取消', kind: 'ghost', compact: true, fill: false,
                onTap: () => {
                  this.naming = false;
                }
              })
            }
            .width('100%')
          } else {
            CozyButton({
              text: '保存为我的配方',
              onTap: () => {
                this.naming = true;
              }
            })
          }
        }
        CozyButton({
          text: '全部静音重置', kind: 'ghost',
          onTap: () => {
            this.store.clearMix();
            this.naming = false;
            this.store.showMixSheet = false;
          }
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
    }
    .width('100%')
    .height('100%')
  }
}
