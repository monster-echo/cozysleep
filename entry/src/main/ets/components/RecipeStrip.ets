import { ProBadge } from 'core-shell';
import { Radius, Space, Type } from '../common/Theme';
import { SleepRecipe } from '../common/Types';
import { SoundCatalog } from '../data/SoundCatalog';
import { SleepStore } from '../services/SleepStore';

/** 一颗配方胶囊；按 id 从目录与状态中心取值，状态变了自动刷新。 */
@ComponentV2
struct RecipePill {
  @Param recipeId: string = '';
  @Local store: SleepStore = SleepStore.getInstance();

  private recipeOf(): SleepRecipe | null {
    return SoundCatalog.recipe(this.recipeId);
  }

  private isSelected(): boolean {
    return this.store.currentRecipeId === this.recipeId;
  }

  private isProRecipe(): boolean {
    const recipe = this.recipeOf();
    return recipe ? SoundCatalog.isRecipePro(recipe) : false;
  }

  build() {
    if (this.recipeOf()) {
      Row({ space: Space.xxs }) {
        Text(this.recipeOf()!.emoji)
          .fontSize(16)
        Text(this.recipeOf()!.name)
          .fontSize(Type.bodySm)
          .fontWeight(this.isSelected() ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.isSelected() ? $r('app.color.accent_on') : $r('app.color.ink_primary'))
        if (this.isProRecipe() && !this.store.isPro) {
          ProBadge()
        }
      }
      .height(40)
      .padding({ left: Space.s, right: Space.s })
      .borderRadius(Radius.pill)
      .backgroundColor(this.isSelected() ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
      .border({ width: this.isSelected() ? 1 : 0, color: $r('app.color.accent') })
      .accessibilityText(`${this.recipeOf()!.name}${this.isProRecipe() && !this.store.isPro ? '，Pro 专属' : ''}`)
      .onClick(() => {
        const recipe = this.recipeOf();
        if (recipe) {
          this.store.applyRecipe(recipe, true);
        }
      })
    }
  }
}

/** 首页顶部的精选配方横滑条：点一下立刻切换并起播。 */
@ComponentV2
export struct RecipeStrip {
  build() {
    Scroll() {
      Row({ space: Space.xs }) {
        ForEach(SoundCatalog.FEATURED, (id: string) => {
          RecipePill({ recipeId: id })
        }, (id: string) => id)
      }
      // minWidth 兜住「内容比视口窄」的情况：否则 Scroll 会把胶囊居中，和左上的标题对不齐
      .constraintSize({ minWidth: '100%' })
      .padding({ left: Space.l, right: Space.l })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .width('100%')
  }
}
