import { ProBadge } from 'core-shell';
import { AppConstants } from '../common/Constants';
import { SleepRecipe, SoundDef } from '../common/Types';
import { SoundCatalog } from '../data/SoundCatalog';
import { IconBtn } from '../components/CozyUi';
import { SleepStore } from '../services/SleepStore';

/** 每个声音卡片的边长与间距（vp）。 */
const TILE: number = 108;
const GAP: number = 8;

const CATEGORIES: string[] = ['all', 'nature', 'night', 'indoor', 'noise', 'mine'];

/** 分类胶囊：选中态从状态中心读，点了之后才会刷新。 */
@ComponentV2
struct CategoryChip {
  @Param category: string = '';
  @Local store: SleepStore = SleepStore.getInstance();

  build() {
    Text(SoundCatalog.categoryName(this.category))
      .fontSize(13)
      .fontWeight(this.selected() ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.selected() ? $r('app.color.accent_on') : $r('app.color.ink_primary'))
      .height(36)
      .padding({ left: 14, right: 14 })
      .borderRadius(999)
      .backgroundColor(this.selected() ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
      .border({ width: this.selected() ? 1 : 0, color: $r('app.color.accent') })
      .accessibilitySelected(this.selected())
      .onClick(() => {
        this.store.libraryCategory = this.category;
      })
  }

  private selected(): boolean {
    return this.store.libraryCategory === this.category;
  }
}

/**
 * 一个声音卡片。按 soundId 从状态中心取选中态与音量，
 * 不把「选中态」当参数快照传进来——那样点了之后卡片不会刷新。
 */
@ComponentV2
struct SoundTile {
  @Param soundId: string = '';
  @Local store: SleepStore = SleepStore.getInstance();

  build() {
    if (this.defOf()) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack({ alignContent: Alignment.Bottom }) {
          Column({ space: 6 }) {
            Text(this.defOf()!.emoji)
              .fontSize(26)
            Text(this.defOf()!.name)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.ink_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 4, right: 4 })
          }
          .width('100%')
          .height(TILE)
          .justifyContent(FlexAlign.Center)
          .borderRadius(20)
          .padding({ bottom: 10 })
          .backgroundColor(this.selected() ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
          .border({
            width: this.selected() ? 1 : 0,
            color: $r('app.color.accent')
          })
          .accessibilityText(`${this.defOf()!.name}${this.selected() ? '，已加入混音' : ''}${this.defOf()!.free ? '' : '，Pro'}`)
          .onClick(() => this.store.toggleSound(this.soundId))

          // 已加入时底部的音量小条
          Column() {
            Row()
              .width(`${Math.round(this.store.volumeOf(this.soundId) * 100)}%`)
              .height(3)
              .borderRadius(2)
              .backgroundColor($r('app.color.accent_text'))
          }
          .width(48)
          .height(3)
          .borderRadius(2)
          .clip(true)
          .backgroundColor($r('app.color.line_strong'))
          .margin({ bottom: 9 })
          .accessibilityLevel('no')
        }
        .width('100%')
        .height(TILE)

        if (!this.defOf()!.free) {
          ProBadge()
            .margin({ top: 7, right: 7 })
        }
      }
      .width('100%')
      .height(TILE)
    }
  }

  private defOf(): SoundDef | null {
    return SoundCatalog.find(this.soundId);
  }

  private selected(): boolean {
    return this.store.isSoundSelected(this.soundId);
  }
}

/** 「我的配方」里的一张配方卡。 */
@ComponentV2
struct RecipeCard {
  @Param recipeId: string = '';
  /** 内置配方没有删除按钮 */
  @Param builtIn: boolean = true;
  @Local store: SleepStore = SleepStore.getInstance();

  private recipeOf(): SleepRecipe | null {
    if (this.builtIn) {
      return SoundCatalog.recipe(this.recipeId);
    }
    for (const r of this.store.recipes) {
      if (r.id === this.recipeId) {
        return r;
      }
    }
    return null;
  }

  private trackNames(): string {
    const recipe = this.recipeOf();
    if (!recipe) {
      return '';
    }
    const names: string[] = [];
    for (const t of recipe.tracks) {
      const def = SoundCatalog.find(t.soundId);
      if (def) {
        names.push(def.name);
      }
    }
    return names.join(' + ');
  }

  build() {
    if (this.recipeOf()) {
      Row({ space: 12 }) {
        Text(this.recipeOf()!.emoji)
          .fontSize(26)
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(this.recipeOf()!.name)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ink_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (SoundCatalog.isRecipePro(this.recipeOf()!) && !this.store.isPro) {
              ProBadge()
            }
          }
          Text(this.trackNames())
            .fontSize(13)
            .fontColor($r('app.color.ink_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (!this.builtIn) {
          IconBtn({
            icon: $r('sys.symbol.trash'),
            iconSize: 18,
            tint: $r('app.color.danger'),
            label: `删除配方 ${this.recipeOf()!.name}`,
            bg: $r('app.color.transparent'),
            onTap: () => this.store.deleteRecipe(this.recipeId)
          })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 8, top: 12, bottom: 12 })
      .borderRadius(20)
      .backgroundColor($r('app.color.bg_card'))
      .onClick(() => {
        const recipe = this.recipeOf();
        if (recipe) {
          this.store.applyRecipe(recipe, true);
        }
      })
    }
  }
}

/** P2 声音混音库：分类 → 3 列声音网格 / 配方列表；顶栏右侧进混音微调。 */
@ComponentV2
export struct SoundLibraryView {
  @Local store: SleepStore = SleepStore.getInstance();

  private sounds(): SoundDef[] {
    return SoundCatalog.byCategory(this.store.libraryCategory);
  }

  private columns(): number {
    return this.store.breakpoint === 'sm' ? 3 : 4;
  }

  private gridHeight(): number {
    const rows = Math.ceil(this.sounds().length / this.columns());
    return rows * TILE + Math.max(0, rows - 1) * GAP;
  }

  build() {
    Column() {
      Row() {
        Text('声音库')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
        Blank()
        Button(`已选 ${this.store.mix.length} / ${this.store.maxTracks} 轨`)
          .height(36)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.accent_text'))
          .padding({ left: 14, right: 14 })
          .borderRadius(999)
          .backgroundColor($r('app.color.accent_soft'))
          .accessibilityText(`已选 ${this.store.mix.length} 轨，打开混音调节`)
          .onClick(() => {
            this.store.showMixSheet = true;
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 12 })

      Scroll() {
        Row({ space: 8 }) {
          ForEach(CATEGORIES, (category: string) => {
            CategoryChip({ category: category })
          }, (category: string) => category)
        }
        .constraintSize({ minWidth: '100%' })
        .padding({ left: 20, right: 20 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
      .align(Alignment.Start)

      Scroll() {
        Column({ space: 12 }) {
          if (this.store.libraryCategory === 'mine') {
            this.sectionTitle('精选配方')
            ForEach(SoundCatalog.BUILT_IN_RECIPES, (recipe: SleepRecipe) => {
              RecipeCard({ recipeId: recipe.id, builtIn: true })
            }, (recipe: SleepRecipe) => `builtin_${recipe.id}`)
            this.sectionTitle(`我保存的配方${this.store.isPro ? '' : `（免费版最多 ${AppConstants.FREE_MAX_RECIPES} 个）`}`)
            if (this.store.recipes.length === 0) {
              Text('在首页调好混音，点「当前混音」→「保存为我的配方」，下次一点就回到这里。')
                .fontSize(13)
                .lineHeight(20)
                .fontColor($r('app.color.ink_secondary'))
                .padding({ left: 4, right: 4 })
                .width('100%')
            }
            ForEach(this.store.recipes, (recipe: SleepRecipe) => {
              RecipeCard({ recipeId: recipe.id, builtIn: false })
            }, (recipe: SleepRecipe) => `mine_${recipe.id}`)
          } else {
            Grid() {
              ForEach(this.sounds(), (def: SoundDef) => {
                GridItem() {
                  SoundTile({ soundId: def.id })
                }
              }, (def: SoundDef) => def.id)
            }
            .columnsTemplate(this.columns() === 3 ? '1fr 1fr 1fr' : '1fr 1fr 1fr 1fr')
            .columnsGap(GAP)
            .rowsGap(GAP)
            .height(this.gridHeight())
            .width('100%')
            if (this.store.previewing) {
              Text(`正在试听「${this.previewName()}」· 15 秒后自动结束`)
                .fontSize(12)
                .fontColor($r('app.color.ink_secondary'))
                .width('100%')
                .textAlign(TextAlign.Center)
            }
          }
          Blank()
            .height(24)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8 })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(13)
      .fontColor($r('app.color.ink_secondary'))
      .padding({ left: 4, top: 10, bottom: 2 })
      .width('100%')
  }

  private previewName(): string {
    const def = SoundCatalog.find(this.store.previewSoundId);
    return def ? def.name : '';
  }
}
