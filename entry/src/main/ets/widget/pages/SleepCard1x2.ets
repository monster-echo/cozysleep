const cardStorage1x2 = new LocalStorage();

/** 1×2「迷你入睡条」（Pro）：一行放得下的极简版。 */
@Entry(cardStorage1x2)
@Component
struct SleepCard1x2 {
  @LocalStorageProp('hasRecipe') hasRecipe: boolean = false;
  @LocalStorageProp('name') name: string = '雷雨夜';
  @LocalStorageProp('emoji') emoji: string = '🌧️';
  @LocalStorageProp('timerText') timerText: string = '30 分钟渐弱';

  build() {
    Row({ space: 10 }) {
      Text(this.emoji)
        .fontSize(26)
      Column({ space: 2 }) {
        Text(this.name)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor('#DDD6CC')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.timerText)
          .fontSize(12)
          .fontColor('#8E95A8')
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
    .linearGradient({ angle: 90, colors: [['#1A2238', 0], ['#080A0F', 1]] })
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: { menuCode: 'sleepNow' }
      });
    })
  }
}
