import { BreakpointType } from './Types';

/** 断点与间距约定（设计规范 v1.1 §2.3 / §3）：4 / 8 / 12 / 16 / 24 / 32 六档。 */
export class Layout {
  static readonly GUTTER: number = 16;
  static readonly GUTTER_WIDE: number = 24;
  static readonly RADIUS: number = 20;
  static readonly TOUCH_MIN: number = 48;

  /** 断点只认窗口宽度：sm < 600 ≤ md < 840 ≤ lg。 */
  static resolveBreakpoint(widthVp: number): BreakpointType {
    if (widthVp >= 840) {
      return 'lg';
    }
    if (widthVp >= 600) {
      return 'md';
    }
    return 'sm';
  }

  /** 页面左右留白：手机 16，平板 24。 */
  static pageGutter(bp: BreakpointType): number {
    return bp === 'sm' ? Layout.GUTTER : Layout.GUTTER_WIDE;
  }

  /** 网格列数：手机 1 列、折叠屏 2 列、平板 3 列。 */
  static gridColumns(bp: BreakpointType): number {
    return bp === 'sm' ? 1 : bp === 'md' ? 2 : 3;
  }

  /** 是否使用左侧导航栏（平板横屏 / 2in1）。 */
  static useSideNav(bp: BreakpointType): boolean {
    return bp === 'lg';
  }
}
