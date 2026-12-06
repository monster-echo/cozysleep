const cardStorage1x2 = new LocalStorage();

/** 1×2「迷你入睡条」：一行放得下的极简桌面助眠入口。 */
@Entry(cardStorage1x2)
@Component
struct SleepCard1x2 {
  @LocalStorageProp('hasRecipe') hasRecipe: boolean = false;
  @LocalStorageProp('name') name: string = '雷雨夜';
  @LocalStorageProp('emoji') emoji: string = '☔';
  @LocalStorageProp('timerText') timerText: string = '30 分钟渐弱';

  build() {
    Row({ space: 10 }) {
      Text(this.emoji)
        .fontSize(26)
      Column({ space: 2 }) {
        Text(this.name)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_bright'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.timerText)
          .fontSize(12)
          .fontColor($r('app.color.ink_secondary'))
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .padding({ right: 12 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14 })
    .alignItems(VerticalAlign.Center)
    .borderRadius(24)
    .linearGradient({ angle: 90, colors: [[$r('app.color.bg_card2'), 0], [$r('app.color.bg_primary'), 1]] })
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: { menuCode: 'sleepNow' }
      });
    })
  }
}
