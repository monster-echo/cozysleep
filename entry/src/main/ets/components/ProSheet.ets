import { SheetHeader } from 'core-shell';
import { CozyButton } from './CozyUi';
import { SleepStore } from '../services/SleepStore';


/**
 * 半屏 Pro 预览（设计规范 §4.2）：只在用户主动点到 Pro 功能时出现，
 * 一句原因 + 去购买页的按钮。购买流程在 ProStorePage。
 */
@ComponentV2
export struct ProSheet {
  @Local store: SleepStore = SleepStore.getInstance();

  build() {
    Column({ space: 14 }) {
      Column() {
        SheetHeader({ title: '解锁治愈睡眠 Pro' })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8 })

      Row() {
        Column() {
          SymbolGlyph($r('sys.symbol.lock_fill'))
            .fontSize(26)
            .fontColor([$r('app.color.accent_text')])
        }
        .width(52)
        .height(52)
        .borderRadius(16)
        .backgroundColor($r('app.color.accent_soft'))
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)

      Text(this.store.proReason || '这项功能属于 Pro')
        .fontSize(13)
        .lineHeight(20)
        .fontColor($r('app.color.ink_secondary'))
        .padding({ left: 16, right: 16 })
        .width('100%')

      Column() {
        CozyButton({
          text: '查看 Pro',
          kind: 'gold',
          onTap: () => {
            this.store.showProSheet = false;
            this.getUIContext().getRouter().pushUrl({ url: 'pages/ProStorePage' });
          }
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

    }
    .width('100%')
    .padding({ bottom: 24 })
    .backgroundColor($r('app.color.bg_elevated'))
  }
}
