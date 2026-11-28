/**
 * 治愈睡眠的共用样式与小部件。
 * 配色全部走 color.json 的令牌：强制深色、无大面积纯白（features.md §2）。
 */

/*
 * 说明：ArkTS 的 @Styles 不能跨文件导出，所以这里不提供样式函数。
 * 几处共用的属性链（卡片底、页面滚动容器）直接写在各组件里。
 */

/** 圆形图标按钮（46×46，触控面积够大）。 */
@ComponentV2
export struct IconBtn {
  @Param icon: Resource = $r('sys.symbol.gearshape');
  /** 不能叫 size：会和组件内置的 size 属性重名 */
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

/** 文字按钮：primary = 夜蓝实底，ghost = 描边，gold = Pro。 */
@ComponentV2
export struct CozyButton {
  @Param text: string = '';
  @Param kind: string = 'primary';
  /** 不能叫 enabled：会和组件内置的 enabled 属性重名 */
  @Param active: boolean = true;
  @Param compact: boolean = false;
  /** 默认撑满父容器；紧凑场景（行内按钮）传 false */
  @Param fill: boolean = true;
  @Event onTap: () => void = () => {};

  private bgColor(): ResourceColor {
    if (this.kind === 'ghost') {
      return Color.Transparent;
    }
    if (this.kind === 'gold') {
      return $r('app.color.pro_gold');
    }
    return $r('app.color.accent_strong');
  }

  build() {
    Button(this.text)
      .width(this.fill ? '100%' : undefined)
      .height(this.compact ? 40 : 48)
      .fontSize(this.compact ? 14 : 16)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.kind === 'ghost' ? $r('app.color.ink_primary') : $r('app.color.on_accent'))
      .backgroundColor(this.bgColor())
      .borderRadius(this.compact ? 14 : 16)
      .border({ width: this.kind === 'ghost' ? 1 : 0, color: $r('app.color.line_strong') })
      .enabled(this.active)
      .opacity(this.active ? 1 : 0.5)
      .onClick(() => this.onTap())
  }
}
