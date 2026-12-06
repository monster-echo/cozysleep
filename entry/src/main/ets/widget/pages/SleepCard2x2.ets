const cardStorage2x2 = new LocalStorage();

/**
 * 2×2「一键入睡」卡片：纯代码绘制的深夜渐变底，点整卡回到 App 并立即播放当前配方。
 */
@Entry(cardStorage2x2)
@Component
struct SleepCard2x2 {
  @LocalStorageProp('hasRecipe') hasRecipe: boolean = false;
  @LocalStorageProp('name') name: string = '雷雨夜';
  @LocalStorageProp('emoji') emoji: string = '☔';
  @LocalStorageProp('timerText') timerText: string = '30 分钟渐弱';

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column({ space: 6 }) {
        Text(this.emoji)
          .fontSize(34)
        Text(this.name)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_bright'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.timerText)
          .fontSize(12)
          .fontColor($r('app.color.ink_secondary'))
          .maxLines(1)
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .height('100%')
      .padding(16)

      Text('点按入睡')
        .fontSize(12)
        .fontColor($r('app.color.accent_text'))
        .padding({ right: 16, bottom: 14 })
    }
    .width('100%')
    .height('100%')
    .borderRadius(24)
    .linearGradient({ angle: 160, colors: [[$r('app.color.bg_card2'), 0], [$r('app.color.bg_primary'), 1]] })
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: { menuCode: 'sleepNow' }
      });
    })
  }
}
