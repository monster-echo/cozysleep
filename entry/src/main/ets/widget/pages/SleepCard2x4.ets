const cardStorage2x4 = new LocalStorage();

/**
 * 2×4「助眠看板」服务卡片：展示连续陪伴夜晚、就寝目标与 3 个一键起播配方槽位。
 */
@Entry(cardStorage2x4)
@Component
struct SleepCard2x4 {
  @LocalStorageProp('name') name: string = '雷雨夜';
  @LocalStorageProp('emoji') emoji: string = '☔';
  @LocalStorageProp('streak') streak: number = 0;
  @LocalStorageProp('bedtimeText') bedtimeText: string = '30 分钟渐弱';
  @LocalStorageProp('slot1Id') slot1Id: string = 'storm_night';
  @LocalStorageProp('slot1Name') slot1Name: string = '雷雨夜';
  @LocalStorageProp('slot1Emoji') slot1Emoji: string = '☔';
  @LocalStorageProp('slot2Id') slot2Id: string = 'seaside';
  @LocalStorageProp('slot2Name') slot2Name: string = '海边露营';
  @LocalStorageProp('slot2Emoji') slot2Emoji: string = '🌊';
  @LocalStorageProp('slot3Id') slot3Id: string = 'winter_fire';
  @LocalStorageProp('slot3Name') slot3Name: string = '冬夜壁炉';
  @LocalStorageProp('slot3Emoji') slot3Emoji: string = '🔥';

  private launchRecipe(id: string): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: { menuCode: 'sleepRecipe', recipeId: id }
    });
  }

  @Builder
  slotButton(id: string, emoji: string, title: string) {
    Column({ space: 4 }) {
      Text(emoji)
        .fontSize(20)
      Text(title)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.ink_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .height(58)
    .padding({ left: 6, right: 6 })
    .justifyContent(FlexAlign.Center)
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_card'))
    .onClick(() => this.launchRecipe(id))
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Text(this.emoji)
          .fontSize(28)
        Column({ space: 2 }) {
          Text(this.name)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_bright'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.bedtimeText)
            .fontSize(12)
            .fontColor($r('app.color.ink_secondary'))
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(this.streak > 0 ? `连续 ${this.streak} 晚` : '点按入睡')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.accent_text'))
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(999)
          .backgroundColor($r('app.color.accent_soft'))
      }
      .width('100%')
      .onClick(() => {
        postCardAction(this, {
          action: 'router',
          abilityName: 'EntryAbility',
          params: { menuCode: 'sleepNow' }
        });
      })

      Blank()

      Row({ space: 8 }) {
        this.slotButton(this.slot1Id, this.slot1Emoji, this.slot1Name)
        this.slotButton(this.slot2Id, this.slot2Emoji, this.slot2Name)
        this.slotButton(this.slot3Id, this.slot3Emoji, this.slot3Name)
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .borderRadius(24)
    .linearGradient({ angle: 160, colors: [[$r('app.color.bg_card2'), 0], [$r('app.color.bg_primary'), 1]] })
  }
}
