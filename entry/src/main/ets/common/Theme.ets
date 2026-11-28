/**
 * 视觉令牌：间距、圆角、字阶、动效。
 *
 * 规则（对应 docs/ui-guidelines.md）：
 * - 间距只用 4 的倍数；页面左右 20，卡片内 16，元素之间 12，区块之间 24/32。
 * - 圆角只有三档：控件 16、卡片 20、胶囊 999。
 * - 字号只有六档，别写中间值。
 * - 能靠位置、形状、动效表达的，不额外写说明文字。
 */
export class Space {
  static readonly xxs: number = 4;
  static readonly xs: number = 8;
  static readonly s: number = 12;
  static readonly m: number = 16;
  static readonly l: number = 20;
  static readonly xl: number = 24;
  static readonly xxl: number = 32;
}

export class Radius {
  static readonly small: number = 12;
  static readonly control: number = 16;
  static readonly card: number = 20;
  static readonly pill: number = 999;
}

export class Type {
  static readonly caption: number = 11;
  static readonly bodySm: number = 13;
  static readonly body: number = 15;
  static readonly title: number = 17;
  static readonly page: number = 22;
  static readonly hero: number = 44;
  static readonly heroGlyph: number = 64;
}

export class Motion {
  /** 状态切换 */
  static readonly fast: number = 160;
  static readonly standard: number = 240;
  /** 播放时的呼吸缩放，一轮 */
  static readonly breathe: number = 3000;
}
