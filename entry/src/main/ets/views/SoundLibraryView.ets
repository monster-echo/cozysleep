import { ConfirmDialog, EmptyState, ModalOverlay, ProBadge } from 'core-shell';
import { AppConstants } from '../common/Constants';
import { Radius, Space, Type } from '../common/Theme';
import { SleepRecipe, SoundDef } from '../common/Types';
import { CozyButton, IconBtn } from '../components/CozyUi';
import { MixBar } from '../components/MixBar';
import { SoundCatalog } from '../data/SoundCatalog';
import { SleepStore } from '../services/SleepStore';

const TILE: number = 122;
const GAP: number = 8;

const CATEGORIES: string[] = ['all', 'nature', 'night', 'indoor', 'noise', 'custom', 'mine'];

@ComponentV2
struct CategoryChip {
  @Param category: string = '';
  @Local store: SleepStore = SleepStore.getInstance();

  build() {
    Button(SoundCatalog.categoryName(this.category))
      .fontSize(Type.bodySm)
      .fontWeight(this.selected() ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.selected() ? $r('app.color.accent_on') : $r('app.color.ink_primary'))
      .height(44)
      .padding({ left: Space.m, right: Space.m })
      .borderRadius(Radius.pill)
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

@ComponentV2
struct SoundTile {
  @Param soundId: string = '';
  @Event onDeleteCustom: (def: SoundDef) => void = () => {};
  @Local store: SleepStore = SleepStore.getInstance();

  build() {
    if (this.defOf()) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack({ alignContent: Alignment.Bottom }) {
          Column({ space: 4 }) {
            Text(this.defOf()!.emoji)
              .fontSize(26)
            Text(this.defOf()!.name)
              .fontSize(Type.bodySm)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.ink_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 6, right: 6 })
            Text(this.defOf()!.hint)
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 6, right: 6 })
          }
          .width('100%')
          .height(TILE)
          .justifyContent(FlexAlign.Center)
          .borderRadius(Radius.card)
          .padding({ bottom: 12 })
          .backgroundColor(this.selected() ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
          .border({
            width: this.selected() ? 1 : 0,
            color: $r('app.color.accent')
          })
          .accessibilityText(`${this.defOf()!.name}，${this.defOf()!.hint}${this.selected() ? '，已加入混音' : ''}${this.defOf()!.free ? '' : '，Pro'}`)
          .onClick(() => this.store.toggleSound(this.soundId))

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
          .margin({ bottom: 8 })
          .accessibilityLevel('no')
        }
        .width('100%')
        .height(TILE)

        if (!this.defOf()!.free) {
          ProBadge()
            .margin({ top: 7, right: 7 })
        } else if (this.defOf()!.category === 'custom') {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(12)
              .fontColor([$r('app.color.ink_secondary')])
          }
          .width(44)
          .height(44)
          .backgroundColor(Color.Transparent)
          .accessibilityText(`移除本机音频 ${this.defOf()!.name}`)
          .onClick(() => {
            const d = this.defOf();
            if (d) {
              this.onDeleteCustom(d);
            }
          })
        }
      }
      .width('100%')
      .height(TILE)
    }
  }

  private defOf(): SoundDef | null {
    const _len = this.store.customSounds.length;
    if (_len < 0) {
      return null;
    }
    return SoundCatalog.find(this.soundId);
  }

  private selected(): boolean {
    return this.store.isSoundSelected(this.soundId);
  }
}

@ComponentV2
struct RecipeCard {
  @Param recipeId: string = '';
  @Param builtIn: boolean = true;
  @Event onRequestEdit: (recipe: SleepRecipe) => void = () => {};
  @Event onRequestDelete: (recipe: SleepRecipe) => void = () => {};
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

  private subtitleText(): string {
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
    const timerSuffix = typeof recipe.defaultTimerMinutes === 'number'
      ? ` · ${this.store.timerText(recipe.defaultTimerMinutes)}`
      : '';
    return `${names.join(' + ')}${timerSuffix}`;
  }

  build() {
    if (this.recipeOf()) {
      Row({ space: Space.s }) {
        Text(this.recipeOf()!.emoji)
          .fontSize(26)
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(this.recipeOf()!.name)
              .fontSize(Type.body)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ink_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (SoundCatalog.isRecipePro(this.recipeOf()!) && !this.store.isPro) {
              ProBadge()
            }
          }
          Text(this.subtitleText())
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.ink_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        IconBtn({
          icon: $r('sys.symbol.share'),
          iconSize: 18,
          tint: $r('app.color.ink_secondary'),
          label: `复制配方口令 ${this.recipeOf()!.name}`,
          bg: $r('app.color.transparent'),
          onTap: () => {
            const r = this.recipeOf();
            if (r) {
              this.store.copyRecipeShareCode(r);
            }
          }
        })

        if (!this.builtIn) {
          IconBtn({
            icon: $r('sys.symbol.square_and_pencil'),
            iconSize: 18,
            tint: $r('app.color.ink_secondary'),
            label: `编辑配方 ${this.recipeOf()!.name}`,
            bg: $r('app.color.transparent'),
            onTap: () => {
              const r = this.recipeOf();
              if (r) {
                this.onRequestEdit(r);
              }
            }
          })
          IconBtn({
            icon: $r('sys.symbol.trash'),
            iconSize: 18,
            tint: $r('app.color.danger'),
            label: `删除配方 ${this.recipeOf()!.name}`,
            bg: $r('app.color.transparent'),
            onTap: () => {
              const r = this.recipeOf();
              if (r) {
                this.onRequestDelete(r);
              }
            }
          })
        }
      }
      .width('100%')
      .padding({ left: Space.m, right: Space.xxs, top: Space.s, bottom: Space.s })
      .borderRadius(Radius.card)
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

/** P2 声音混音库：搜索 → 分类 → 3/4 列声音网格 / 本机导入 / 配方管理 → 底部常驻迷你混音条。 */
@ComponentV2
export struct SoundLibraryView {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local searchQuery: string = '';

  @Local showCodeImport: boolean = false;
  @Local importCodeDraft: string = '';
  @Local importCodeErr: string = '';

  @Local editTarget: SleepRecipe | null = null;
  @Local editNameDraft: string = '';

  @Local deleteRecipeTarget: SleepRecipe | null = null;
  @Local deleteCustomTarget: SoundDef | null = null;

  private filteredSounds(): SoundDef[] {
    const _customCount = this.store.customSounds.length;
    if (_customCount < 0) {
      return [];
    }
    const q = this.searchQuery.trim().toLowerCase();
    if (q.length > 0) {
      return SoundCatalog.byCategory('all').filter((def: SoundDef) => {
        return def.name.toLowerCase().indexOf(q) >= 0
          || def.hint.toLowerCase().indexOf(q) >= 0
          || SoundCatalog.categoryName(def.category).toLowerCase().indexOf(q) >= 0;
      });
    }
    return SoundCatalog.byCategory(this.store.libraryCategory);
  }

  private columns(): number {
    return this.store.breakpoint === 'sm' ? 3 : 4;
  }

  private gridHeight(list: SoundDef[]): number {
    const rows = Math.ceil(list.length / this.columns());
    return rows * TILE + Math.max(0, rows - 1) * GAP;
  }

  private previewName(): string {
    const def = SoundCatalog.find(this.store.previewSoundId);
    return def ? def.name : '';
  }

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(Type.bodySm)
      .fontColor($r('app.color.ink_secondary'))
      .padding({ left: Space.xxs, top: Space.xs, bottom: 2 })
      .width('100%')
  }

  build() {
    Stack() {
      Column() {
        Row({ space: Space.xs }) {
          Text('声音库')
            .fontSize(Type.page)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
          Blank()
          Button('导入口令')
            .height(44)
            .fontSize(Type.bodySm)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ink_primary'))
            .padding({ left: Space.s, right: Space.s })
            .borderRadius(Radius.pill)
            .backgroundColor($r('app.color.bg_card'))
            .border({ width: 1, color: $r('app.color.field_border') })
            .onClick(() => {
              this.importCodeDraft = '';
              this.importCodeErr = '';
              this.showCodeImport = true;
            })
          Button('导入 WAV')
            .height(44)
            .fontSize(Type.bodySm)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.accent_text'))
            .padding({ left: Space.s, right: Space.s })
            .borderRadius(Radius.pill)
            .backgroundColor($r('app.color.accent_soft'))
            .onClick(() => {
              this.store.importLocalWav().catch(() => {
              });
            })
        }
        .width('100%')
        .padding({ left: Space.l, right: Space.l, top: Space.xs, bottom: Space.xs })

        // 原生深色搜索框（显式设定文字/占位/图标/光标/填充/边框对比度）
        Column() {
          Search({ value: this.searchQuery, placeholder: '搜索雨声、双耳节拍、壁炉…' })
            .height(44)
            .width('100%')
            .backgroundColor($r('app.color.bg_card'))
            .fontColor($r('app.color.ink_primary'))
            .placeholderColor($r('app.color.ink_secondary'))
            .textFont({ size: Type.body })
            .placeholderFont({ size: Type.bodySm })
            .searchIcon({ size: 16, color: $r('app.color.ink_secondary') })
            .cancelButton({
              style: CancelButtonStyle.INPUT,
              icon: { size: 16, color: $r('app.color.ink_secondary') }
            })
            .caretStyle({ width: 2, color: $r('app.color.accent_text') })
            .borderRadius(Radius.control)
            .border({ width: 1, color: $r('app.color.field_border') })
            .onChange((val: string) => {
              this.searchQuery = val;
            })
        }
        .width('100%')
        .padding({ left: Space.l, right: Space.l, bottom: Space.xs })

        if (this.searchQuery.trim().length === 0) {
          Scroll() {
            Row({ space: Space.xs }) {
              ForEach(CATEGORIES, (category: string) => {
                CategoryChip({ category: category })
              }, (category: string) => category)
            }
            .constraintSize({ minWidth: '100%' })
            .padding({ left: Space.l, right: Space.l })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .align(Alignment.Start)
        }

        Scroll() {
          Column({ space: Space.s }) {
            if (this.searchQuery.trim().length === 0 && this.store.libraryCategory === 'mine') {
              this.sectionTitle(`我保存的配方${this.store.isPro ? '' : `（免费版最多 ${AppConstants.FREE_MAX_RECIPES} 个）`}`)
              if (this.store.recipes.length === 0) {
                Text('调好喜欢的混音后，点底部混音条「保存为我的配方」，或点右上角导入好友分享的 CSLP1 口令。')
                  .fontSize(Type.bodySm)
                  .lineHeight(20)
                  .fontColor($r('app.color.ink_secondary'))
                  .padding({ left: Space.xxs, right: Space.xxs })
                  .width('100%')
              }
              ForEach(this.store.recipes, (recipe: SleepRecipe) => {
                RecipeCard({
                  recipeId: recipe.id,
                  builtIn: false,
                  onRequestEdit: (r: SleepRecipe) => {
                    this.editTarget = r;
                    this.editNameDraft = r.name;
                  },
                  onRequestDelete: (r: SleepRecipe) => {
                    this.deleteRecipeTarget = r;
                  }
                })
              }, (recipe: SleepRecipe) => `mine_${recipe.id}_${recipe.name}_${recipe.defaultTimerMinutes ?? -1}`)

              this.sectionTitle('精选配方')
              ForEach(SoundCatalog.BUILT_IN_RECIPES, (recipe: SleepRecipe) => {
                RecipeCard({ recipeId: recipe.id, builtIn: true })
              }, (recipe: SleepRecipe) => `builtin_${recipe.id}`)
            } else if (this.searchQuery.trim().length === 0 && this.store.libraryCategory === 'custom'
              && this.store.customSounds.length === 0) {
              EmptyState({
                title: '尚无本机导入音频',
                message: '支持从本机选择标准 WAV 音频（最大 25 MB），零存储权限拷入沙箱无缝混音。',
                columns: 1,
                actions: [{ title: '选择 WAV 音频文件', subtitle: '支持 8/16/24/32-bit PCM 与 Float WAV' }],
                onAction: (_idx: number) => {
                  this.store.importLocalWav().catch(() => {
                  });
                }
              })
            } else if (this.filteredSounds().length === 0) {
              EmptyState({
                title: '没有匹配的声音',
                message: '换个关键词试试，或清空搜索查看全部分类。',
                columns: 1,
                actions: [{ title: '清空搜索', subtitle: '返回查看全部 40+ 环境音' }],
                onAction: (_idx: number) => {
                  this.searchQuery = '';
                }
              })
            } else {
              Grid() {
                ForEach(this.filteredSounds(), (def: SoundDef) => {
                  GridItem() {
                    SoundTile({
                      soundId: def.id,
                      onDeleteCustom: (target: SoundDef) => {
                        this.deleteCustomTarget = target;
                      }
                    })
                  }
                }, (def: SoundDef) => def.id)
              }
              .columnsTemplate(this.columns() === 3 ? '1fr 1fr 1fr' : '1fr 1fr 1fr 1fr')
              .columnsGap(GAP)
              .rowsGap(GAP)
              .height(this.gridHeight(this.filteredSounds()))
              .width('100%')

              if (this.store.previewing) {
                Text(`正在试听「${this.previewName()}」· 15 秒后自动结束`)
                  .fontSize(Type.bodySm)
                  .fontColor($r('app.color.ink_secondary'))
                  .width('100%')
                  .textAlign(TextAlign.Center)
              }
            }
            Blank()
              .height(Space.m)
          }
          .width('100%')
          .padding({ left: Space.l, right: Space.l, top: Space.xs })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        // 底部常驻迷你混音条（直接播放/暂停 + 打开混音抽屉）
        Column() {
          MixBar({ showPlayToggle: true })
        }
        .width('100%')
        .padding({ left: Space.l, right: Space.l, top: Space.xs, bottom: Space.xs })
        .backgroundColor($r('app.color.bg_primary'))
      }
      .width('100%')
      .height('100%')

      // 导入 CSLP1 配方口令弹层
      ModalOverlay({
        show: this.showCodeImport,
        onClose: () => {
          this.showCodeImport = false;
        }
      }) {
        Column({ space: Space.s }) {
          Text('导入配方口令')
            .fontSize(Type.title)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
            .width('100%')
          TextInput({ text: this.importCodeDraft, placeholder: '粘贴 CSLP1:... 配方口令' })
            .height(46)
            .fontSize(Type.body)
            .fontColor($r('app.color.ink_primary'))
            .placeholderColor($r('app.color.ink_secondary'))
            .caretColor($r('app.color.accent_text'))
            .backgroundColor($r('app.color.bg_primary'))
            .borderRadius(Radius.control)
            .border({ width: 1, color: $r('app.color.field_border') })
            .onChange((val: string) => {
              this.importCodeDraft = val;
              this.importCodeErr = '';
            })
          if (this.importCodeErr.length > 0) {
            Text(this.importCodeErr)
              .fontSize(Type.bodySm)
              .fontColor($r('app.color.danger'))
              .width('100%')
          }
          Row({ space: Space.s }) {
            CozyButton({
              text: '取消',
              kind: 'ghost',
              compact: true,
              fill: false,
              onTap: () => {
                this.showCodeImport = false;
              }
            })
              .layoutWeight(1)
            CozyButton({
              text: '导入配方',
              compact: true,
              fill: false,
              onTap: () => {
                const err = this.store.importRecipeShareCode(this.importCodeDraft);
                if (err.length === 0) {
                  this.showCodeImport = false;
                  this.store.libraryCategory = 'mine';
                } else {
                  this.importCodeErr = err;
                }
              }
            })
              .layoutWeight(1)
          }
          .width('100%')
        }
        .width('100%')
      }

      // 重命名 / 更新自定义配方弹层
      ModalOverlay({
        show: this.editTarget !== null,
        onClose: () => {
          this.editTarget = null;
        }
      }) {
        Column({ space: Space.s }) {
          Text('编辑我的配方')
            .fontSize(Type.title)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
            .width('100%')
          TextInput({ text: this.editNameDraft, placeholder: '配方名称' })
            .maxLength(20)
            .height(46)
            .fontSize(Type.body)
            .fontColor($r('app.color.ink_primary'))
            .placeholderColor($r('app.color.ink_secondary'))
            .caretColor($r('app.color.accent_text'))
            .backgroundColor($r('app.color.bg_primary'))
            .borderRadius(Radius.control)
            .border({ width: 1, color: $r('app.color.field_border') })
            .onChange((val: string) => {
              this.editNameDraft = val;
            })
          CozyButton({
            text: '仅保存新名称',
            compact: true,
            onTap: () => {
              if (this.editTarget) {
                this.store.updateCustomRecipe(this.editTarget.id, this.editNameDraft, false);
              }
              this.editTarget = null;
            }
          })
          if (this.store.mix.length > 0) {
            CozyButton({
              text: '用当前混音与定时更新此配方',
              kind: 'ghost',
              compact: true,
              onTap: () => {
                if (this.editTarget) {
                  this.store.updateCustomRecipe(this.editTarget.id, this.editNameDraft, true);
                }
                this.editTarget = null;
              }
            })
          }
          CozyButton({
            text: '取消',
            kind: 'ghost',
            compact: true,
            onTap: () => {
              this.editTarget = null;
            }
          })
        }
        .width('100%')
      }

      ConfirmDialog({
        show: this.deleteRecipeTarget !== null,
        title: '删除我的配方',
        message: this.deleteRecipeTarget ? `确定删除配方「${this.deleteRecipeTarget.name}」吗？` : '',
        confirmLabel: '删除',
        danger: true,
        onCancel: () => {
          this.deleteRecipeTarget = null;
        },
        onConfirm: () => {
          if (this.deleteRecipeTarget) {
            this.store.deleteRecipe(this.deleteRecipeTarget.id);
          }
          this.deleteRecipeTarget = null;
        }
      })

      ConfirmDialog({
        show: this.deleteCustomTarget !== null,
        title: '移除本机导入音频',
        message: this.deleteCustomTarget ? `确定移除「${this.deleteCustomTarget.name}」吗？` : '',
        confirmLabel: '移除',
        danger: true,
        onCancel: () => {
          this.deleteCustomTarget = null;
        },
        onConfirm: () => {
          if (this.deleteCustomTarget) {
            this.store.deleteCustomSound(this.deleteCustomTarget.id);
          }
          this.deleteCustomTarget = null;
        }
      })
    }
    .width('100%')
    .height('100%')
  }
}
