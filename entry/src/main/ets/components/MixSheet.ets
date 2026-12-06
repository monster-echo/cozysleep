import { ConfirmDialog, SheetHeader } from 'core-shell';
import { Radius, Space, Type } from '../common/Theme';
import { SoundDef } from '../common/Types';
import { SoundCatalog } from '../data/SoundCatalog';
import { SleepStore, TrackView } from '../services/SleepStore';
import { CozyButton, IconBtn } from './CozyUi';

@ComponentV2
struct MixRow {
  @Param soundId: string = '';
  @Param isLast: boolean = false;
  @Local store: SleepStore = SleepStore.getInstance();

  private defOf(): SoundDef | null {
    const _len = this.store.customSounds.length;
    if (_len < 0) {
      return null;
    }
    return SoundCatalog.find(this.soundId);
  }

  private percent(): number {
    return Math.round(this.store.volumeOf(this.soundId) * 100);
  }

  build() {
    if (this.defOf()) {
      Row({ space: Space.s }) {
        Text(this.defOf()!.emoji)
          .fontSize(20)
        Column({ space: 2 }) {
          Text(this.defOf()!.name)
            .fontSize(Type.body)
            .fontColor($r('app.color.ink_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.defOf()!.hint)
            .fontSize(Type.caption)
            .fontColor($r('app.color.ink_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width(88)
        .alignItems(HorizontalAlign.Start)

        Slider({ value: this.store.volumeOf(this.soundId), min: 0, max: 1, step: 0.05 })
          .layoutWeight(1)
          .trackThickness(3)
          .trackColor($r('app.color.field_border'))
          .selectedColor($r('app.color.accent'))
          .blockColor($r('app.color.ink_bright'))
          .blockSize({ width: 20, height: 20 })
          .accessibilityText(`${this.defOf()!.name} 音量`)
          .accessibilityDescription(`${this.percent()}%`)
          .onChange((value: number) => {
            this.store.setVolume(this.soundId, value);
          })

        Text(`${this.percent()}%`)
          .fontSize(Type.bodySm)
          .fontColor($r('app.color.ink_secondary'))
          .width(38)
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
      .constraintSize({ minHeight: 58 })
      .padding({ left: Space.s, right: Space.xxs, top: 4, bottom: 4 })
      .border({ width: { bottom: this.isLast ? 0 : 0.6 }, color: $r('app.color.line') })
    }
  }
}

/**
 * P3 当前混音微调抽屉：各轨独立音量（含提示语）+ 智能声景递减 + 配方保存/口令分享 + 确认重置。
 * 根节点不设 height('100%')，Scroll 限高以确保 MEDIUM 半屏下底部按钮始终可触达。
 */
@ComponentV2
export struct MixSheet {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local naming: boolean = false;
  @Local draftName: string = '';
  @Local confirmReset: boolean = false;

  build() {
    Stack() {
      Column({ space: Space.s }) {
        Column() {
          SheetHeader({
            title: '调节当前混音',
            rightLabel: this.store.trackViews.length > 0 ? '复制口令' : '',
            onRightAction: () => {
              this.store.copyRecipeShareCode(null);
            }
          })
        }
        .width('100%')
        .padding({ left: Space.m, right: Space.m, top: Space.xs })

        Scroll() {
          Column({ space: Space.s }) {
            Column() {
              if (this.store.trackViews.length === 0) {
                Text('还没有选声音，去「声音库」挑几个吧')
                  .fontSize(Type.body)
                  .lineHeight(22)
                  .fontColor($r('app.color.ink_secondary'))
                  .padding({ top: 18, bottom: 18, left: Space.s, right: Space.s })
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
            .borderRadius(Radius.card)
            .border({ width: 1, color: $r('app.color.line') })
            .padding({ left: Space.s, right: Space.xs })

            // 智能声景递减开关
            Row({ space: Space.s }) {
              Column({ space: 2 }) {
                Text('智能声景递减')
                  .fontSize(Type.body)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.ink_primary'))
                Text('定时后半程将鸟鸣、炉火等细节音降半，保留平稳雨噪')
                  .fontSize(Type.caption)
                  .fontColor($r('app.color.ink_secondary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.store.settings.smartStageFade })
                .selectedColor($r('app.color.accent_strong'))
                .accessibilityText('智能声景递减')
                .onChange((on: boolean) => this.store.setSmartStageFade(on))
            }
            .width('100%')
            .constraintSize({ minHeight: 54 })
            .padding({ left: Space.m, right: Space.m, top: Space.xs, bottom: Space.xs })
            .borderRadius(Radius.card)
            .backgroundColor($r('app.color.bg_card'))
          }
          .width('100%')
          .padding({ left: Space.m, right: Space.m })
        }
        .width('100%')
        .constraintSize({ maxHeight: 300 })
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Column({ space: Space.s }) {
          if (this.store.trackViews.length > 0) {
            if (this.naming) {
              Row({ space: Space.xs }) {
                TextInput({ placeholder: '给这个配方起个名字', text: this.draftName })
                  .maxLength(20)
                  .layoutWeight(1)
                  .height(46)
                  .fontSize(Type.body)
                  .fontColor($r('app.color.ink_primary'))
                  .placeholderColor($r('app.color.ink_secondary'))
                  .caretColor($r('app.color.accent_text'))
                  .backgroundColor($r('app.color.bg_card'))
                  .borderRadius(Radius.control)
                  .border({ width: 1, color: $r('app.color.field_border') })
                  .onChange((value: string) => {
                    this.draftName = value;
                  })
                CozyButton({
                  text: '保存',
                  compact: true,
                  fill: false,
                  onTap: () => {
                    if (this.store.saveCurrentAsRecipe(this.draftName)) {
                      this.naming = false;
                      this.draftName = '';
                      this.store.showMixSheet = false;
                    }
                  }
                })
                CozyButton({
                  text: '取消',
                  kind: 'ghost',
                  compact: true,
                  fill: false,
                  onTap: () => {
                    this.naming = false;
                  }
                })
              }
              .width('100%')
            } else {
              Row({ space: Space.xs }) {
                CozyButton({
                  text: '保存为我的配方',
                  fill: false,
                  onTap: () => {
                    this.naming = true;
                  }
                })
                  .layoutWeight(1)
                if (this.store.currentCustomRecipe !== null) {
                  CozyButton({
                    text: '更新配方',
                    kind: 'ghost',
                    fill: false,
                    onTap: () => {
                      const cur = this.store.currentCustomRecipe;
                      if (cur) {
                        this.store.updateCustomRecipe(cur.id, cur.name, true);
                        this.store.showMixSheet = false;
                      }
                    }
                  })
                }
              }
              .width('100%')
            }

            CozyButton({
              text: '全部静音重置',
              kind: 'ghost',
              onTap: () => {
                this.confirmReset = true;
              }
            })
          }
        }
        .width('100%')
        .padding({ left: Space.m, right: Space.m, top: Space.xxs, bottom: Space.l })
      }
      .width('100%')

      ConfirmDialog({
        show: this.confirmReset,
        title: '清空当前混音',
        message: '确定清空当前全部音轨并暂停播放吗？',
        confirmLabel: '确认重置',
        danger: true,
        onCancel: () => {
          this.confirmReset = false;
        },
        onConfirm: () => {
          this.confirmReset = false;
          this.store.clearMix();
          this.naming = false;
          this.store.showMixSheet = false;
        }
      })
    }
    .width('100%')
  }
}
