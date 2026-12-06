export class AppConstants {
  static readonly BUNDLE_NAME: string = 'tech.zhongbei.cozysleep';
  static readonly PREFS_NAME: string = 'cozy_prefs';
  static readonly APP_NAME: string = '治愈睡眠';

  /** 华为 IAP 非消耗型商品；上架前需在 AGC 配置同名商品。 */
  static readonly IAP_PRO_LIFETIME: string = 'cozysleep_pro_lifetime';
  /** 没从应用市场同步到价格时的本地占位文案，不当作真实售价展示。 */
  static readonly PRO_PRICE_TEXT: string = '¥18';

  static readonly FREE_MAX_TRACKS: number = 3;
  static readonly PRO_MAX_TRACKS: number = 6;
  static readonly FREE_MAX_RECIPES: number = 2;
  static readonly DEFAULT_VOLUME: number = 0.6;
  static readonly DEFAULT_TIMER_MINUTES: number = 30;
  static readonly DEFAULT_NAP_MINUTES: number = 20;
  /** 快捷定时（分钟）；0 = 整夜循环。 */
  static readonly TIMER_MINUTES: number[] = [15, 30, 45, 60, 90, 120];
  /** 午间小憩快捷时长（分钟）。 */
  static readonly NAP_MINUTES: number[] = [15, 20, 30, 45, 60];
  static readonly FADE_SECONDS_OPTIONS: number[] = [30, 60, 120];
  /** Pro 声音的试听时长 */
  static readonly PREVIEW_MS: number = 15000;
  static readonly MAX_RECORDS: number = 400;
  static readonly MAX_DIARY_ENTRIES: number = 730;
  /** 本机导入单个 WAV 上限：25 MB */
  static readonly MAX_CUSTOM_WAV_BYTES: number = 25 * 1024 * 1024;

  static readonly SUPPORT_EMAIL: string = 'hello@zhongbei.tech';
  static readonly POLICY_EFFECTIVE_DATE: string = '2026年12月6日';

  static readonly WIDGET_2X2: string = 'cozy_sleep_2x2';
  static readonly WIDGET_1X2: string = 'cozy_sleep_1x2';
  static readonly WIDGET_2X4: string = 'cozy_sleep_2x4';
}
