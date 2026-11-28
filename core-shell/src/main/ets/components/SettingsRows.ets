import { ProBadge } from './ProBadge';

/** 分组小标题（caption 字号，次要文字色）。 */
@ComponentV2
export struct SectionTitle {
  @Param text: string = '';
  @Param inset: number = 16;

  build() {
    Text(this.text)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.ink_secondary'))
      .width('100%')
      .padding({ left: this.inset, right: this.inset, top: 18, bottom: 8 })
      .accessibilityLevel('no')
  }
}

/** 设置分组卡片：圆角 20 的卡片底，内容由调用方用 SettingsRow 填充。 */
@ComponentV2
export struct SettingsGroup {
  @BuilderParam content: () => void = this.emptyContent;
  @Param inset: number = 16;

  @Builder
  emptyContent() {
  }

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .padding({ left: this.inset, right: this.inset })
    .backgroundColor($r('app.color.bg_card'))
    .borderRadius(20)
  }
}

/**
 * 设置行：标题 + 副标题，右侧三选一——数值文字、开关、箭头。
 * 行高不小于 48，整行可点；标记 Pro 的行在标题右侧带金色角标。
 */
@ComponentV2
export struct SettingsRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param valueText: string = '';
  @Param showArrow: boolean = false;
  @Param showToggle: boolean = false;
  @Param toggleOn: boolean = false;
  @Param isPro: boolean = false;
  /** 危险操作：标题变红，不带箭头 */
  @Param danger: boolean = false;
  @Param rowEnabled: boolean = true;
  @Param isLast: boolean = false;
  @Event onToggle: (on: boolean) => void = () => {};
  @Event onRowClick: () => void = () => {};

  build() {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.title)
            .fontSize(15)
            // 禁用行用次要文字色表示，不用整体透明度（会同时拉低文字对比度）
            .fontColor(this.danger ? $r('app.color.danger')
              : this.rowEnabled ? $r('app.color.ink_primary') : $r('app.color.ink_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.isPro) {
            ProBadge()
          }
        }
        if (this.subtitle) {
          Text(this.subtitle)
            .fontSize(13)
            .lineHeight(18)
            .fontColor($r('app.color.ink_secondary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.showToggle) {
        Toggle({ type: ToggleType.Switch, isOn: this.toggleOn })
          .selectedColor($r('app.color.accent_strong'))
          .enabled(this.rowEnabled)
          .accessibilityText(this.title)
          .onChange((on: boolean) => this.onToggle(on))
      } else if (this.valueText) {
        Text(this.valueText)
          .fontSize(15)
          .fontColor($r('app.color.ink_secondary'))
          .maxLines(1)
          .flexShrink(1)
      }

      if (this.showArrow) {
        Image($r('app.media.ic_shell_chevron_right'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.ink_secondary'))
          .accessibilityLevel('no')
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .border({ width: { bottom: this.isLast ? 0 : 0.6 }, color: $r('app.color.line') })
    .onClick(() => {
      if (this.rowEnabled) {
        this.onRowClick();
      }
    })
  }
}
