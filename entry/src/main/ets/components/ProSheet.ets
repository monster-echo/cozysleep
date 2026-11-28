import { ProBenefit } from 'core-iap';
import { ProBadge } from 'core-shell';
import { AppConstants } from '../common/Constants';
import { CozyButton } from './CozyUi';
import { SleepStore } from '../services/SleepStore';

const BENEFITS: ProBenefit[] = [
  { icon: $r('sys.symbol.waveform'), title: '解锁全部 40+ 无缝循环助眠音与双耳节拍', desc: '自然、夜晚、室内、纯噪音四大类，持续更新' },
  { icon: $r('sys.symbol.wind'), title: '最多 6 轨自由混音，配方不限数量', desc: '调配并永久保存你的专属入睡组合' },
  { icon: $r('sys.symbol.heart'), title: '全部呼吸引导模式与床头微光时钟', desc: '箱式放松呼吸 · 极暗暖色夜间时钟' },
  { icon: $r('sys.symbol.rectangle_grid_1x2'), title: '迷你入睡条桌面卡片', desc: '睡前点一下桌面，直接播放今晚配方' }
];

/**
 * 半屏 Pro 预览（设计规范 §4.2）：只在用户主动点到 Pro 功能时出现，
 * 一句原因 + 权益摘要 + 去购买页的按钮。购买流程在 ProStorePage。
 */
@ComponentV2
export struct ProSheet {
  @Local store: SleepStore = SleepStore.getInstance();

  build() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        Text('解锁治愈睡眠 Pro')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .layoutWeight(1)
        ProBadge()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 18 })

      Text(this.store.proReason || '这项功能属于 Pro')
        .fontSize(13)
        .lineHeight(20)
        .fontColor($r('app.color.ink_secondary'))
        .padding({ left: 16, right: 16 })
        .width('100%')

      Column() {
        Column({ space: 10 }) {
        ForEach(BENEFITS, (benefit: ProBenefit) => {
          Row({ space: 12 }) {
            SymbolGlyph(benefit.icon)
              .fontSize(20)
              .fontColor([$r('app.color.accent_text')])
              .width(24)
            Text(benefit.title)
              .fontSize(14)
              .fontColor($r('app.color.ink_primary'))
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }, (benefit: ProBenefit) => benefit.title)
        }
        .width('100%')
        .padding(16)
        .borderRadius(18)
        .backgroundColor($r('app.color.bg_card'))
        .border({ width: 1, color: $r('app.color.line') })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      Column() {
        CozyButton({
          text: `查看全部权益 · ${AppConstants.PRO_PRICE_TEXT} 一次买断`,
          kind: 'gold',
          onTap: () => {
            this.store.showProSheet = false;
            this.getUIContext().getRouter().pushUrl({ url: 'pages/ProStorePage' });
          }
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      Text('一次买断 · 无订阅 · 无广告 · 同一华为账号手机 / 平板 / 电脑通用')
        .fontSize(12)
        .fontColor($r('app.color.ink_secondary'))
        .textAlign(TextAlign.Center)
        .padding({ left: 24, right: 24, bottom: 28 })
    }
    .width('100%')
    .backgroundColor($r('app.color.bg_elevated'))
  }
}
