/**
 * 治愈睡眠的共用样式与小部件。
 * 配色全部走 color.json 的令牌：强制深色、无大面积纯白，所有触控目标 >= 44vp。
 */

@ComponentV2
export struct IconBtn {
  @Param icon: Resource = $r('sys.symbol.gearshape');
  @Param iconSize: number = 22;
  @Param tint: Resource = $r('app.color.ink_primary');
  @Param label: string = '';
  @Param bg: Resource = $r('app.color.bg_card');
  @Event onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(this.icon)
        .fontSize(this.iconSize)
        .fontColor([this.tint])
    }
    .width(46)
    .height(46)
    .borderRadius(23)
    .backgroundColor(this.bg)
    .accessibilityText(this.label)
    .onClick(() => this.onTap())
  }
}

/** 文字按钮：primary = 夜蓝实底，ghost = 描边，gold = Pro，danger = 危险确认实底。 */
@ComponentV2
export struct CozyButton {
  @Param text: string = '';
  @Param kind: string = 'primary';
  @Param active: boolean = true;
  @Param compact: boolean = false;
  @Param fill: boolean = true;
  @Event onTap: () => void = () => {};

  private bgColor(): ResourceColor {
    if (this.kind === 'ghost') {
      return Color.Transparent;
    }
    if (this.kind === 'gold') {
      return $r('app.color.pro_gold');
    }
    if (this.kind === 'danger') {
      return $r('app.color.danger_solid');
    }
    return $r('app.color.accent_strong');
  }

  build() {
    Button(this.text)
      .width(this.fill ? '100%' : undefined)
      .height(this.compact ? 44 : 48)
      .fontSize(this.compact ? 14 : 16)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.kind === 'ghost' ? $r('app.color.ink_primary') : $r('app.color.on_accent'))
      .backgroundColor(this.bgColor())
      .borderRadius(this.compact ? 14 : 16)
      .border({ width: this.kind === 'ghost' ? 1 : 0, color: $r('app.color.field_border') })
      .enabled(this.active)
      .opacity(this.active ? 1 : 0.5)
      .onClick(() => this.onTap())
  }
}
