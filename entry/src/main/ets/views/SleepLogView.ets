import { ConfirmDialog, EmptyState, ModalOverlay, SheetHeader, ToastQueue } from 'core-shell';
import { Radius, Space, Type } from '../common/Theme';
import { SleepRecord } from '../common/Types';
import { CozyButton, IconBtn } from '../components/CozyUi';
import {
  CycleCalcMode,
  DailyTrendPoint,
  SLEEP_TAGS,
  SleepCycleOption,
  SleepCyclePlan,
  SleepDiaryEntry,
  SleepScoreResult,
  WAKE_UP_STATES,
  WIND_DOWN_ITEMS,
  WakeUpState,
  WindDownItemDef,
  buildTrendSeries,
  calculateSleepCycles,
  computeSingleEntryScore,
  computeSleepDurationMinutes,
  computeSleepScore,
  formatDurationText,
  formatHhMm,
  formatLocalYmd,
  parseHhMm,
  parseYmdLocal,
  shiftSleepDate,
  sleepDayKey
} from '../model/SleepDiaryLogic';
import { SleepStore } from '../services/SleepStore';

@ComponentV2
export struct SleepLogView {
  @Local store: SleepStore = SleepStore.getInstance();
  @Local subTab: 'diary' | 'cycle' = 'diary';
  @Local rangeDays: number = 7;

  // 睡眠周期推算状态
  @Local cycleMode: CycleCalcMode = 'wakeAt';
  @Local targetWakeTime: string = '07:00';
  @Local sleepNowTime: string = SleepLogView.currentHhMm();
  @Local selectedCycles: number = 5;

  // 导出选择弹层与日记编辑抽屉状态
  @Local showExportModal: boolean = false;
  @Local showEditor: boolean = false;
  @Local editingId: string = '';
  @Local draftDate: string = sleepDayKey(Date.now());
  @Local draftBedtime: string = '23:30';
  @Local draftWakeTime: string = '07:30';
  @Local draftQuality: number = 4;
  @Local draftWakeState: WakeUpState = '平静';
  @Local draftTags: string[] = [];
  @Local draftNote: string = '';
  @Local draftRecipeName: string = '';

  @Local deleteDiaryTarget: SleepDiaryEntry | null = null;
  @Local deleteAutoTarget: SleepRecord | null = null;

  private static currentHhMm(): string {
    const now = new Date();
    return formatHhMm(now.getHours(), now.getMinutes());
  }

  private openNewDiary(): void {
    this.editingId = '';
    this.draftDate = sleepDayKey(Date.now());
    this.draftBedtime = this.store.reminder.enabled
      ? formatHhMm(this.store.reminder.hour, this.store.reminder.minute)
      : '23:30';
    this.draftWakeTime = '07:30';
    this.draftQuality = 4;
    this.draftWakeState = '平静';
    this.draftTags = [];
    this.draftNote = '';
    this.draftRecipeName = this.store.recipeLabel;
    this.showEditor = true;
  }

  private openEditDiary(entry: SleepDiaryEntry): void {
    this.editingId = entry.id;
    this.draftDate = entry.sleepDate;
    this.draftBedtime = entry.bedtime;
    this.draftWakeTime = entry.wakeTime;
    this.draftQuality = entry.quality;
    this.draftWakeState = entry.wakeState;
    this.draftTags = entry.tags.slice();
    this.draftNote = entry.note;
    this.draftRecipeName = entry.recipeName || '';
    this.showEditor = true;
  }

  private openFromAutoSession(rec: SleepRecord): void {
    const start = new Date(rec.startedAt);
    const end = new Date(rec.endedAt);
    this.editingId = '';
    this.draftDate = sleepDayKey(rec.startedAt);
    this.draftBedtime = formatHhMm(start.getHours(), start.getMinutes());
    this.draftWakeTime = formatHhMm(end.getHours(), end.getMinutes());
    this.draftQuality = 4;
    this.draftWakeState = '平静';
    this.draftTags = rec.kind === 'breathe' ? ['呼吸练习'] : [];
    this.draftNote = '';
    this.draftRecipeName = rec.recipeName || this.store.recipeLabel;
    this.showEditor = true;
  }

  private pickSleepDate(): void {
    const cur = parseYmdLocal(this.draftDate);
    this.getUIContext().showDatePickerDialog({
      start: new Date(2024, 0, 1),
      end: new Date(2035, 11, 31),
      selected: cur,
      onDateAccept: (val: Date) => {
        this.draftDate = formatLocalYmd(val);
      }
    });
  }

  private pickClockTime(isBedtime: boolean): void {
    const parsed = parseHhMm(isBedtime ? this.draftBedtime : this.draftWakeTime);
    this.getUIContext().showTimePickerDialog({
      selected: new Date(2000, 0, 1, parsed.hour, parsed.minute, 0),
      useMilitaryTime: true,
      onAccept: (val: TimePickerResult) => {
        const h = typeof val.hour === 'number' ? val.hour : parsed.hour;
        const m = typeof val.minute === 'number' ? val.minute : parsed.minute;
        if (isBedtime) {
          this.draftBedtime = formatHhMm(h, m);
        } else {
          this.draftWakeTime = formatHhMm(h, m);
        }
      }
    });
  }

  private pickCycleAnchorTime(): void {
    const currentStr = this.cycleMode === 'wakeAt' ? this.targetWakeTime : this.sleepNowTime;
    const parsed = parseHhMm(currentStr);
    this.getUIContext().showTimePickerDialog({
      selected: new Date(2000, 0, 1, parsed.hour, parsed.minute, 0),
      useMilitaryTime: true,
      onAccept: (val: TimePickerResult) => {
        const h = typeof val.hour === 'number' ? val.hour : parsed.hour;
        const m = typeof val.minute === 'number' ? val.minute : parsed.minute;
        const formatted = formatHhMm(h, m);
        if (this.cycleMode === 'wakeAt') {
          this.targetWakeTime = formatted;
        } else {
          this.sleepNowTime = formatted;
        }
      }
    });
  }

  private cyclePlan(): SleepCyclePlan {
    const anchor = this.cycleMode === 'wakeAt' ? this.targetWakeTime : this.sleepNowTime;
    return calculateSleepCycles(this.cycleMode, anchor);
  }

  private selectedCycleOption(plan: SleepCyclePlan): SleepCycleOption {
    for (let i = 0; i < plan.options.length; i++) {
      if (plan.options[i].cycles === this.selectedCycles) {
        return plan.options[i];
      }
    }
    return plan.options[1];
  }

  private applyCycleBedtimeReminder(bedtimeHhMm: string): void {
    const p = parseHhMm(bedtimeHhMm);
    this.store.setBedtimeReminder(true, p.hour, p.minute)
      .then((msg: string) => ToastQueue.show(msg))
      .catch(() => ToastQueue.show('就寝提醒设置失败'));
  }

  private toggleTag(tag: string): void {
    const idx = this.draftTags.indexOf(tag);
    const next = this.draftTags.slice();
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(tag);
    }
    this.draftTags = next;
  }

  private saveDraft(): void {
    const ok = this.store.saveDiaryEntry({
      id: this.editingId,
      sleepDate: this.draftDate,
      bedtime: this.draftBedtime,
      wakeTime: this.draftWakeTime,
      quality: this.draftQuality,
      wakeState: this.draftWakeState,
      tags: this.draftTags,
      note: this.draftNote,
      recipeName: this.draftRecipeName || undefined
    });
    if (ok) {
      this.showEditor = false;
      ToastQueue.show(this.editingId ? '已更新睡眠日记' : '已记录昨晚睡眠');
    }
  }

  private openExportPicker(): void {
    if (this.store.diaryEntries.length === 0 && this.store.autoRecords.length === 0) {
      ToastQueue.show('暂无可导出的睡眠记录');
      return;
    }
    this.showExportModal = true;
  }

  private async exportMarkdown(): Promise<void> {
    this.showExportModal = false;
    const ok = await this.store.exportDiaryMarkdown();
    if (ok) {
      ToastQueue.show('已导出 Markdown 睡眠报告');
    }
  }

  private async exportCsv(): Promise<void> {
    this.showExportModal = false;
    const ok = await this.store.exportDiaryCsv();
    if (ok) {
      ToastQueue.show('已导出 CSV 睡眠表格');
    }
  }

  private sleepScore(): SleepScoreResult {
    const _len = this.store.diaryEntries.length;
    if (_len < 0) {
      return computeSleepScore([]);
    }
    return computeSleepScore(this.store.diaryEntries);
  }

  private trendPoints(): DailyTrendPoint[] {
    const _d = this.store.diaryEntries.length;
    const _a = this.store.autoRecords.length;
    if (_d < 0 || _a < 0) {
      return [];
    }
    return buildTrendSeries(this.store.diaryEntries, this.store.autoRecords, this.rangeDays, Date.now());
  }

  private barColor(pt: DailyTrendPoint): Resource {
    if (pt.durationMinutes <= 0) {
      return $r('app.color.bg_card2');
    }
    if (pt.quality >= 4) {
      return $r('app.color.accent');
    }
    if (pt.quality > 0 && pt.quality <= 2) {
      return $r('app.color.pro_gold_text');
    }
    return $r('app.color.accent_strong');
  }

  private barHeightVp(minutes: number): number {
    if (minutes <= 0) {
      return 6;
    }
    const ratio = Math.min(1, minutes / 600);
    return Math.max(12, Math.round(ratio * 108));
  }

  private sheetOpts(onClose: () => void): SheetOptions {
    const wide = this.store.breakpoint !== 'sm';
    return {
      detents: [SheetSize.LARGE],
      dragBar: true,
      showClose: false,
      preferType: wide ? SheetType.CENTER : SheetType.BOTTOM,
      width: wide ? 560 : undefined,
      backgroundColor: $r('app.color.bg_elevated'),
      onDisappear: onClose
    };
  }

  @Builder
  subTabSwitch() {
    Row({ space: Space.xxs }) {
      Button('睡眠日记')
        .layoutWeight(1)
        .height(44)
        .fontSize(Type.bodySm)
        .fontWeight(this.subTab === 'diary' ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.subTab === 'diary' ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
        .backgroundColor(this.subTab === 'diary' ? $r('app.color.accent_soft') : Color.Transparent)
        .borderRadius(Radius.pill)
        .border({ width: this.subTab === 'diary' ? 1 : 0, color: $r('app.color.accent') })
        .accessibilitySelected(this.subTab === 'diary')
        .onClick(() => {
          this.subTab = 'diary';
        })

      Button('周期推算')
        .layoutWeight(1)
        .height(44)
        .fontSize(Type.bodySm)
        .fontWeight(this.subTab === 'cycle' ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.subTab === 'cycle' ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
        .backgroundColor(this.subTab === 'cycle' ? $r('app.color.accent_soft') : Color.Transparent)
        .borderRadius(Radius.pill)
        .border({ width: this.subTab === 'cycle' ? 1 : 0, color: $r('app.color.accent') })
        .accessibilitySelected(this.subTab === 'cycle')
        .onClick(() => {
          this.sleepNowTime = SleepLogView.currentHhMm();
          this.subTab = 'cycle';
        })
    }
    .width('100%')
    .padding(Space.xxs)
    .borderRadius(Radius.pill)
    .backgroundColor($r('app.color.bg_card'))
  }

  @Builder
  scoreMetricChip(label: string, valText: string) {
    Column({ space: Space.xxs }) {
      Text(valText)
        .fontSize(Type.bodySm)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_bright'))
        .fontFeature('"tnum" on')
      Text(label)
        .fontSize(Type.caption)
        .fontColor($r('app.color.ink_secondary'))
    }
    .layoutWeight(1)
    .padding({ top: Space.xs, bottom: Space.xs, left: Space.xxs, right: Space.xxs })
    .borderRadius(Radius.small)
    .backgroundColor($r('app.color.bg_card2'))
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  sleepScoreCard() {
    Column({ space: Space.s }) {
      Row({ space: Space.m }) {
        Column({ space: Space.xxs }) {
          Text(this.sleepScore().score > 0 ? `${this.sleepScore().score}` : '--')
            .fontSize(Type.hero)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_bright'))
            .fontFeature('"tnum" on')
          Text(this.sleepScore().grade)
            .fontSize(Type.caption)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.accent_on'))
            .padding({ left: Space.s, right: Space.s, top: Space.xxs, bottom: Space.xxs })
            .borderRadius(Radius.pill)
            .backgroundColor($r('app.color.accent_soft'))
        }
        .alignItems(HorizontalAlign.Center)
        .padding({ left: Space.xs, right: Space.xs })

        Column({ space: Space.xs }) {
          Text('睡眠综合指数')
            .fontSize(Type.body)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
            .width('100%')
          Text(this.sleepScore().summary)
            .fontSize(Type.caption)
            .lineHeight(18)
            .fontColor($r('app.color.ink_secondary'))
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      Row({ space: Space.xs }) {
        this.scoreMetricChip('时长充足', `${this.sleepScore().durationScore}/45`)
        this.scoreMetricChip('主观质量', `${this.sleepScore().qualityScore}/35`)
        this.scoreMetricChip('入睡规律', `${this.sleepScore().regularityScore}/20`)
      }
      .width('100%')
    }
    .width('100%')
    .padding(Space.m)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
  }

  @Builder
  cycleOptionCard(opt: SleepCycleOption) {
    Row({ space: Space.s }) {
      Column({ space: Space.xxs }) {
        Text(opt.time)
          .fontSize(Type.page)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.selectedCycles === opt.cycles ? $r('app.color.accent_on') : $r('app.color.ink_bright'))
          .fontFeature('"tnum" on')
        Text(this.cycleMode === 'wakeAt' ? '建议上床时间' : '建议起床时间')
          .fontSize(Type.caption)
          .fontColor($r('app.color.ink_secondary'))
      }
      .alignItems(HorizontalAlign.Start)

      Blank()

      Column({ space: Space.xxs }) {
        Text(`${opt.cycles} 个周期 · ${opt.hoursLabel}`)
          .fontSize(Type.bodySm)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ink_primary'))
        Text(opt.badge)
          .fontSize(Type.caption)
          .fontWeight(opt.recommended ? FontWeight.Bold : FontWeight.Regular)
          .fontColor(opt.recommended ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
          .padding({ left: Space.xs, right: Space.xs, top: Space.xxs, bottom: Space.xxs })
          .borderRadius(Radius.pill)
          .backgroundColor(opt.recommended ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .constraintSize({ minHeight: 60 })
    .padding({ left: Space.m, right: Space.m, top: Space.s, bottom: Space.s })
    .borderRadius(Radius.control)
    .backgroundColor(this.selectedCycles === opt.cycles ? $r('app.color.accent_soft') : $r('app.color.bg_card2'))
    .border({ width: this.selectedCycles === opt.cycles ? 1 : 0, color: $r('app.color.accent') })
    .accessibilityText(`${opt.cycles}个周期，${opt.hoursLabel}，${opt.time}，${opt.badge}`)
    .accessibilitySelected(this.selectedCycles === opt.cycles)
    .onClick(() => {
      this.selectedCycles = opt.cycles;
    })
  }

  @Builder
  cycleCalculatorCard() {
    Column({ space: Space.m }) {
      Column({ space: Space.xxs }) {
        Text('90 分钟睡眠周期推算')
          .fontSize(Type.body)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .width('100%')
        Text('已计入 15 分钟入睡缓冲，在浅睡周期末尾醒来更轻盈')
          .fontSize(Type.caption)
          .fontColor($r('app.color.ink_secondary'))
          .width('100%')
      }
      .width('100%')

      // 模式切换：我计划几点起床 vs 我现在准备入睡
      Row({ space: Space.xs }) {
        Button('我计划几点起床')
          .layoutWeight(1)
          .height(44)
          .fontSize(Type.bodySm)
          .fontWeight(this.cycleMode === 'wakeAt' ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.cycleMode === 'wakeAt' ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
          .backgroundColor(this.cycleMode === 'wakeAt' ? $r('app.color.accent_soft') : $r('app.color.bg_card2'))
          .borderRadius(Radius.control)
          .border({ width: this.cycleMode === 'wakeAt' ? 1 : 0, color: $r('app.color.accent') })
          .accessibilitySelected(this.cycleMode === 'wakeAt')
          .onClick(() => {
            this.cycleMode = 'wakeAt';
          })

        Button('我现在准备入睡')
          .layoutWeight(1)
          .height(44)
          .fontSize(Type.bodySm)
          .fontWeight(this.cycleMode === 'sleepNow' ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.cycleMode === 'sleepNow' ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
          .backgroundColor(this.cycleMode === 'sleepNow' ? $r('app.color.accent_soft') : $r('app.color.bg_card2'))
          .borderRadius(Radius.control)
          .border({ width: this.cycleMode === 'sleepNow' ? 1 : 0, color: $r('app.color.accent') })
          .accessibilitySelected(this.cycleMode === 'sleepNow')
          .onClick(() => {
            this.sleepNowTime = SleepLogView.currentHhMm();
            this.cycleMode = 'sleepNow';
          })
      }
      .width('100%')

      // 锚点时刻选择
      Row({ space: Space.s }) {
        Column({ space: Space.xxs }) {
          Text(this.cycleMode === 'wakeAt' ? '计划起床时间' : '准备入睡时间')
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.ink_primary'))
          Text('点按时间可自由调整')
            .fontSize(Type.caption)
            .fontColor($r('app.color.ink_secondary'))
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        if (this.cycleMode === 'sleepNow') {
          Button('此刻')
            .height(44)
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.accent_text'))
            .backgroundColor($r('app.color.accent_soft'))
            .borderRadius(Radius.pill)
            .padding({ left: Space.s, right: Space.s })
            .onClick(() => {
              this.sleepNowTime = SleepLogView.currentHhMm();
            })
        }

        Button(this.cycleMode === 'wakeAt' ? this.targetWakeTime : this.sleepNowTime)
          .height(44)
          .fontSize(Type.title)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_bright'))
          .backgroundColor($r('app.color.bg_card'))
          .borderRadius(Radius.control)
          .border({ width: 1, color: $r('app.color.field_border') })
          .padding({ left: Space.m, right: Space.m })
          .onClick(() => this.pickCycleAnchorTime())
      }
      .width('100%')
      .padding(Space.s)
      .borderRadius(Radius.control)
      .backgroundColor($r('app.color.bg_card2'))

      // 3 档周期方案列表
      Column({ space: Space.xs }) {
        ForEach(this.cyclePlan().options, (opt: SleepCycleOption) => {
          this.cycleOptionCard(opt)
        }, (opt: SleepCycleOption) => `${this.cycleMode}_${opt.cycles}_${opt.time}`)
      }
      .width('100%')

      // 今日最晚咖啡因建议时间（bedtime - 8h）
      Row({ space: Space.s }) {
        SymbolGlyph($r('sys.symbol.clock'))
          .fontSize(18)
          .fontColor([$r('app.color.accent_text')])
        Column({ space: Space.xxs }) {
          Text('今日最晚咖啡因建议时间')
            .fontSize(Type.bodySm)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ink_primary'))
          Text('建议睡前 8 小时停止摄入咖啡与浓茶')
            .fontSize(Type.caption)
            .fontColor($r('app.color.ink_secondary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text(this.selectedCycleOption(this.cyclePlan()).caffeineCutoff)
          .fontSize(Type.title)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_bright'))
          .fontFeature('"tnum" on')
      }
      .width('100%')
      .padding(Space.s)
      .borderRadius(Radius.control)
      .backgroundColor($r('app.color.bg_card2'))

      if (this.cycleMode === 'wakeAt') {
        CozyButton({
          text: `设为就寝提醒（${this.selectedCycleOption(this.cyclePlan()).time}）`,
          onTap: () => {
            this.applyCycleBedtimeReminder(this.selectedCycleOption(this.cyclePlan()).time);
          }
        })
      } else {
        CozyButton({
          text: '立即开始今夜助眠音',
          onTap: () => {
            this.store.quickSleep().catch(() => {
            });
          }
        })
      }
    }
    .width('100%')
    .padding(Space.m)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
  }

  @Builder
  windDownRow(item: WindDownItemDef) {
    Row({ space: Space.s }) {
      SymbolGlyph(this.store.isWindDownDone(item.id) ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.circle'))
        .fontSize(22)
        .fontColor([this.store.isWindDownDone(item.id) ? $r('app.color.success') : $r('app.color.ink_secondary')])

      Column({ space: Space.xxs }) {
        Text(item.title)
          .fontSize(Type.body)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.store.isWindDownDone(item.id) ? $r('app.color.ink_secondary') : $r('app.color.ink_primary'))
        Text(item.subtitle)
          .fontSize(Type.caption)
          .fontColor($r('app.color.ink_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (item.action === 'breathe') {
        Button('去呼吸')
          .height(44)
          .fontSize(Type.caption)
          .fontColor($r('app.color.accent_text'))
          .backgroundColor($r('app.color.accent_soft'))
          .borderRadius(Radius.pill)
          .padding({ left: Space.s, right: Space.s })
          .onClick(() => {
            this.store.tab = 2;
          })
      } else if (item.action === 'play') {
        Button('去入睡')
          .height(44)
          .fontSize(Type.caption)
          .fontColor($r('app.color.accent_text'))
          .backgroundColor($r('app.color.accent_soft'))
          .borderRadius(Radius.pill)
          .padding({ left: Space.s, right: Space.s })
          .onClick(() => {
            this.store.tab = 0;
          })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: Space.s, right: Space.s, top: Space.xs, bottom: Space.xs })
    .borderRadius(Radius.control)
    .backgroundColor($r('app.color.bg_card2'))
    .accessibilityText(`${item.title}，${this.store.isWindDownDone(item.id) ? '已完成' : '未完成'}`)
    .accessibilityChecked(this.store.isWindDownDone(item.id))
    .onClick(() => {
      this.store.toggleWindDown(item.id);
    })
  }

  @Builder
  windDownCard() {
    Column({ space: Space.s }) {
      Row() {
        Column({ space: Space.xxs }) {
          Text('睡前放松清单')
            .fontSize(Type.body)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
          Text(`归属今夜（${this.store.windDown.sleepDate} · 凌晨 05:00 自动翻篇）`)
            .fontSize(Type.caption)
            .fontColor($r('app.color.ink_secondary'))
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        Text(`${this.store.windDown.completedIds.length}/${WIND_DOWN_ITEMS.length}`)
          .fontSize(Type.bodySm)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.accent_on'))
          .padding({ left: Space.s, right: Space.s, top: Space.xxs, bottom: Space.xxs })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.accent_soft'))
          .fontFeature('"tnum" on')
      }
      .width('100%')

      Column({ space: Space.xs }) {
        ForEach(WIND_DOWN_ITEMS, (item: WindDownItemDef) => {
          this.windDownRow(item)
        }, (item: WindDownItemDef) => `${item.id}_${this.store.isWindDownDone(item.id)}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding(Space.m)
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
  }

  @Builder
  summaryCard(value: string, label: string) {
    Column({ space: Space.xxs }) {
      Text(value)
        .fontSize(Type.title)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink_bright'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontFeature('"tnum" on')
      Text(label)
        .fontSize(Type.caption)
        .fontColor($r('app.color.ink_secondary'))
        .maxLines(1)
    }
    .layoutWeight(1)
    .padding({ top: Space.m, bottom: Space.m, left: Space.xs, right: Space.xs })
    .borderRadius(Radius.control)
    .backgroundColor($r('app.color.bg_card'))
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  diaryEditorSheet() {
    Column({ space: Space.s }) {
      Column() {
        SheetHeader({ title: this.editingId ? '编辑睡眠记录' : '记录睡眠' })
      }
      .width('100%')
      .padding({ left: Space.l, right: Space.l, top: Space.xs })

      Scroll() {
        Column({ space: Space.m }) {
          // 归属夜晚（05:00 分界）
          Row({ space: Space.xs }) {
            Text('归属夜晚')
              .fontSize(Type.body)
              .fontColor($r('app.color.ink_primary'))
            Blank()
            IconBtn({
              icon: $r('sys.symbol.chevron_left'),
              iconSize: 16,
              label: '前一晚',
              bg: $r('app.color.bg_card2'),
              onTap: () => {
                this.draftDate = shiftSleepDate(this.draftDate, -1);
              }
            })
            Button(this.draftDate)
              .height(44)
              .fontSize(Type.body)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.ink_bright'))
              .backgroundColor($r('app.color.bg_card2'))
              .borderRadius(Radius.control)
              .padding({ left: Space.m, right: Space.m })
              .onClick(() => this.pickSleepDate())
            Button('今夜')
              .height(44)
              .fontSize(Type.bodySm)
              .fontColor($r('app.color.accent_text'))
              .backgroundColor($r('app.color.accent_soft'))
              .borderRadius(Radius.control)
              .padding({ left: Space.s, right: Space.s })
              .onClick(() => {
                this.draftDate = sleepDayKey(Date.now());
              })
          }
          .width('100%')
          .padding(Space.s)
          .borderRadius(Radius.card)
          .backgroundColor($r('app.color.bg_card'))

          // 入睡与醒来时间
          Row({ space: Space.s }) {
            Column({ space: Space.xxs }) {
              Text('入睡时间')
                .fontSize(Type.caption)
                .fontColor($r('app.color.ink_secondary'))
              Text(this.draftBedtime)
                .fontSize(Type.page)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ink_bright'))
                .fontFeature('"tnum" on')
            }
            .layoutWeight(1)
            .height(68)
            .justifyContent(FlexAlign.Center)
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.bg_card'))
            .border({ width: 1, color: $r('app.color.field_border') })
            .accessibilityText(`入睡时间 ${this.draftBedtime}，点击修改`)
            .onClick(() => this.pickClockTime(true))

            Column({ space: Space.xxs }) {
              Text('醒来时间')
                .fontSize(Type.caption)
                .fontColor($r('app.color.ink_secondary'))
              Text(this.draftWakeTime)
                .fontSize(Type.page)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.ink_bright'))
                .fontFeature('"tnum" on')
            }
            .layoutWeight(1)
            .height(68)
            .justifyContent(FlexAlign.Center)
            .borderRadius(Radius.control)
            .backgroundColor($r('app.color.bg_card'))
            .border({ width: 1, color: $r('app.color.field_border') })
            .accessibilityText(`醒来时间 ${this.draftWakeTime}，点击修改`)
            .onClick(() => this.pickClockTime(false))
          }
          .width('100%')

          Text(`预计睡眠时长：${formatDurationText(computeSleepDurationMinutes(this.draftBedtime, this.draftWakeTime))}`)
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.accent_text'))
            .width('100%')

          // 睡眠质量 1..5 星
          Column({ space: Space.xs }) {
            Text('睡眠质量')
              .fontSize(Type.bodySm)
              .fontColor($r('app.color.ink_secondary'))
              .width('100%')
            Row({ space: Space.xs }) {
              ForEach([1, 2, 3, 4, 5], (star: number) => {
                Button() {
                  SymbolGlyph(star <= this.draftQuality ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
                    .fontSize(24)
                    .fontColor([star <= this.draftQuality ? $r('app.color.pro_gold_text') : $r('app.color.ink_secondary')])
                }
                .layoutWeight(1)
                .height(48)
                .borderRadius(Radius.control)
                .backgroundColor(star <= this.draftQuality ? $r('app.color.bg_card2') : $r('app.color.bg_card'))
                .accessibilityText(`${star} 星`)
                .onClick(() => {
                  this.draftQuality = star;
                })
              }, (star: number) => `star_${star}`)
            }
            .width('100%')
          }
          .width('100%')

          // 醒来状态
          Column({ space: Space.xs }) {
            Text('醒来感受')
              .fontSize(Type.bodySm)
              .fontColor($r('app.color.ink_secondary'))
              .width('100%')
            Row({ space: Space.xs }) {
              ForEach(WAKE_UP_STATES, (st: WakeUpState) => {
                Button(st)
                  .layoutWeight(1)
                  .height(44)
                  .fontSize(Type.bodySm)
                  .fontWeight(this.draftWakeState === st ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.draftWakeState === st ? $r('app.color.accent_on') : $r('app.color.ink_primary'))
                  .backgroundColor(this.draftWakeState === st ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
                  .borderRadius(Radius.control)
                  .border({ width: this.draftWakeState === st ? 1 : 0, color: $r('app.color.accent') })
                  .onClick(() => {
                    this.draftWakeState = st;
                  })
              }, (st: WakeUpState) => st)
            }
            .width('100%')
          }
          .width('100%')

          // 影响因素标签
          Column({ space: Space.xs }) {
            Text('睡前因素（可多选）')
              .fontSize(Type.bodySm)
              .fontColor($r('app.color.ink_secondary'))
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(SLEEP_TAGS, (tag: string) => {
                Button(tag)
                  .height(44)
                  .fontSize(Type.bodySm)
                  .fontWeight(this.draftTags.indexOf(tag) >= 0 ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(this.draftTags.indexOf(tag) >= 0 ? $r('app.color.accent_on') : $r('app.color.ink_primary'))
                  .backgroundColor(this.draftTags.indexOf(tag) >= 0 ? $r('app.color.accent_soft') : $r('app.color.bg_card'))
                  .borderRadius(Radius.pill)
                  .border({ width: this.draftTags.indexOf(tag) >= 0 ? 1 : 0, color: $r('app.color.accent') })
                  .padding({ left: Space.m, right: Space.m })
                  .margin({ right: Space.xs, bottom: Space.xs })
                  .onClick(() => this.toggleTag(tag))
              }, (tag: string) => tag)
            }
            .width('100%')
          }
          .width('100%')

          // 简短备注
          Column({ space: Space.xs }) {
            Text('简短备注（选填）')
              .fontSize(Type.bodySm)
              .fontColor($r('app.color.ink_secondary'))
              .width('100%')
            TextInput({ text: this.draftNote, placeholder: '记录梦境或睡前小事（80 字内）' })
              .maxLength(80)
              .height(48)
              .fontSize(Type.body)
              .fontColor($r('app.color.ink_primary'))
              .placeholderColor($r('app.color.ink_secondary'))
              .caretColor($r('app.color.accent_text'))
              .backgroundColor($r('app.color.bg_card'))
              .borderRadius(Radius.control)
              .border({ width: 1, color: $r('app.color.field_border') })
              .onChange((val: string) => {
                this.draftNote = val;
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: Space.l, right: Space.l, bottom: Space.m })
      }
      .width('100%')
      .constraintSize({ maxHeight: 460 })
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Row({ space: Space.s }) {
        CozyButton({
          text: '取消',
          kind: 'ghost',
          fill: false,
          onTap: () => {
            this.showEditor = false;
          }
        })
          .layoutWeight(1)
        CozyButton({
          text: '保存记录',
          fill: false,
          onTap: () => this.saveDraft()
        })
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: Space.l, right: Space.l, bottom: Space.l })
    }
    .width('100%')
    .backgroundColor($r('app.color.bg_elevated'))
  }

  @Builder
  diaryRow(entry: SleepDiaryEntry) {
    Column({ space: Space.xs }) {
      Row({ space: Space.xs }) {
        Text(entry.sleepDate)
          .fontSize(Type.body)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
        Text(`${entry.quality}.0 ★ · ${entry.wakeState}`)
          .fontSize(Type.bodySm)
          .fontColor($r('app.color.pro_gold_text'))
        Text(`${computeSingleEntryScore(entry)} 分`)
          .fontSize(Type.caption)
          .fontColor($r('app.color.accent_on'))
          .padding({ left: Space.xs, right: Space.xs, top: Space.xxs, bottom: Space.xxs })
          .borderRadius(Radius.pill)
          .backgroundColor($r('app.color.accent_soft'))
        Blank()
        IconBtn({
          icon: $r('sys.symbol.trash'),
          iconSize: 18,
          tint: $r('app.color.danger'),
          label: `删除 ${entry.sleepDate} 睡眠记录`,
          bg: $r('app.color.transparent'),
          onTap: () => {
            this.deleteDiaryTarget = entry;
          }
        })
      }
      .width('100%')

      Text(`${entry.bedtime} → ${entry.wakeTime} · ${formatDurationText(entry.durationMinutes)}${entry.recipeName ? ` · ${entry.recipeName}` : ''}`)
        .fontSize(Type.bodySm)
        .fontColor($r('app.color.ink_secondary'))
        .width('100%')

      if (entry.tags.length > 0) {
        Text(entry.tags.join(' · '))
          .fontSize(Type.caption)
          .fontColor($r('app.color.accent_text'))
          .width('100%')
      }

      if (entry.note.length > 0) {
        Text(entry.note)
          .fontSize(Type.bodySm)
          .lineHeight(20)
          .fontColor($r('app.color.ink_primary'))
          .width('100%')
      }
    }
    .width('100%')
    .padding({ left: Space.m, right: Space.xs, top: Space.s, bottom: Space.s })
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
    .onClick(() => this.openEditDiary(entry))
  }

  @Builder
  autoSessionRow(rec: SleepRecord) {
    Row({ space: Space.s }) {
      Column({ space: Space.xxs }) {
        Row({ space: Space.xs }) {
          Text(sleepDayKey(rec.startedAt))
            .fontSize(Type.body)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ink_primary'))
          Text(rec.kind === 'nap' ? '午间小憩' : rec.kind === 'breathe' ? '呼吸练习' : '自动陪伴')
            .fontSize(Type.caption)
            .fontColor($r('app.color.accent_text'))
            .padding({ left: Space.xs, right: Space.xs, top: Space.xxs, bottom: Space.xxs })
            .borderRadius(Radius.pill)
            .backgroundColor($r('app.color.accent_soft'))
        }
        Text(`${this.clockOf(rec.startedAt)} - ${this.clockOf(rec.endedAt)} · ${Math.max(1, Math.round((rec.endedAt - rec.startedAt) / 60000))} 分钟${rec.recipeName ? ` · ${rec.recipeName}` : ''}`)
          .fontSize(Type.bodySm)
          .fontColor($r('app.color.ink_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button('补记')
        .height(44)
        .fontSize(Type.bodySm)
        .fontColor($r('app.color.accent_text'))
        .backgroundColor($r('app.color.accent_soft'))
        .borderRadius(Radius.pill)
        .padding({ left: Space.s, right: Space.s })
        .onClick(() => this.openFromAutoSession(rec))

      IconBtn({
        icon: $r('sys.symbol.trash'),
        iconSize: 18,
        tint: $r('app.color.danger'),
        label: '删除自动陪伴记录',
        bg: $r('app.color.transparent'),
        onTap: () => {
          this.deleteAutoTarget = rec;
        }
      })
    }
    .width('100%')
    .padding({ left: Space.m, right: Space.xs, top: Space.xs, bottom: Space.xs })
    .borderRadius(Radius.card)
    .backgroundColor($r('app.color.bg_card'))
  }

  private clockOf(ms: number): string {
    const d = new Date(ms);
    return formatHhMm(d.getHours(), d.getMinutes());
  }

  @Builder
  diaryContent() {
    Column({ space: Space.m }) {
      // 0–100 睡眠综合指数
      this.sleepScoreCard()

      // 概览四宫格（2×2）
      Row({ space: Space.xs }) {
        this.summaryCard(`${this.store.stats.streak} 晚`, '连续陪伴')
        this.summaryCard(
          this.store.stats.avgMinutes > 0 ? formatDurationText(this.store.stats.avgMinutes) : '--',
          '平均时长'
        )
      }
      .width('100%')

      Row({ space: Space.xs }) {
        this.summaryCard(
          this.store.stats.avgQuality > 0 ? `${this.store.stats.avgQuality.toFixed(1)} ★` : '--',
          '平均质量'
        )
        this.summaryCard(this.store.stats.topRecipe, '最常听配方')
      }
      .width('100%')

      if (this.store.stats.breatheCount > 0) {
        Text(`已完成呼吸放松 ${this.store.stats.breatheCount} 次 · 累计 ${this.store.stats.breatheMinutes} 分钟`)
          .fontSize(Type.bodySm)
          .fontColor($r('app.color.ink_secondary'))
          .width('100%')
          .padding({ left: Space.xxs })
      }

      // 7天 / 30天 睡眠时长与质量柱状图
      Column({ space: Space.s }) {
        Row() {
          Text('时长与质量趋势')
            .fontSize(Type.body)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
          Blank()
          Row({ space: Space.xxs }) {
            Button('近 7 晚')
              .height(44)
              .fontSize(Type.bodySm)
              .fontWeight(this.rangeDays === 7 ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.rangeDays === 7 ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
              .backgroundColor(this.rangeDays === 7 ? $r('app.color.accent_soft') : Color.Transparent)
              .borderRadius(Radius.pill)
              .padding({ left: Space.s, right: Space.s })
              .onClick(() => {
                this.rangeDays = 7;
              })
            Button('近 30 晚')
              .height(44)
              .fontSize(Type.bodySm)
              .fontWeight(this.rangeDays === 30 ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.rangeDays === 30 ? $r('app.color.accent_on') : $r('app.color.ink_secondary'))
              .backgroundColor(this.rangeDays === 30 ? $r('app.color.accent_soft') : Color.Transparent)
              .borderRadius(Radius.pill)
              .padding({ left: Space.s, right: Space.s })
              .onClick(() => {
                this.rangeDays = 30;
              })
          }
        }
        .width('100%')

        Row({ space: this.rangeDays === 7 ? Space.xs : 2 }) {
          ForEach(this.trendPoints(), (pt: DailyTrendPoint) => {
            Column({ space: Space.xxs }) {
              if (this.rangeDays === 7) {
                Text(pt.durationMinutes > 0 ? `${Math.round(pt.durationMinutes / 6) / 10}h` : '')
                  .fontSize(Type.caption)
                  .fontColor($r('app.color.ink_secondary'))
                  .height(16)
              }
              Column()
                .width(this.rangeDays === 7 ? 20 : '80%')
                .height(this.barHeightVp(pt.durationMinutes))
                .borderRadius(this.rangeDays === 7 ? 6 : 3)
                .backgroundColor(this.barColor(pt))
              if (this.rangeDays === 7) {
                Text(pt.shortLabel)
                  .fontSize(Type.caption)
                  .fontColor($r('app.color.ink_secondary'))
                  .maxLines(1)
              }
            }
            .layoutWeight(1)
            .height(this.rangeDays === 7 ? 152 : 116)
            .justifyContent(FlexAlign.End)
            .alignItems(HorizontalAlign.Center)
          }, (pt: DailyTrendPoint) => `${this.rangeDays}_${pt.dateKey}`)
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)

        if (this.rangeDays === 30 && this.trendPoints().length >= 30) {
          Row() {
            Text(this.trendPoints()[0].shortLabel)
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
            Blank()
            Text(this.trendPoints()[14].shortLabel)
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
            Blank()
            Text(this.trendPoints()[29].shortLabel)
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
          }
          .width('100%')
        }

        Row({ space: Space.m }) {
          Row({ space: Space.xs }) {
            Column().width(8).height(8).borderRadius(4).backgroundColor($r('app.color.accent'))
            Text('高质好眠')
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
          }
          Row({ space: Space.xs }) {
            Column().width(8).height(8).borderRadius(4).backgroundColor($r('app.color.accent_strong'))
            Text('平稳 / 自动陪伴')
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
          }
          Row({ space: Space.xs }) {
            Column().width(8).height(8).borderRadius(4).backgroundColor($r('app.color.pro_gold_text'))
            Text('浅眠待改善')
              .fontSize(Type.caption)
              .fontColor($r('app.color.ink_secondary'))
          }
        }
        .width('100%')
      }
      .width('100%')
      .padding(Space.m)
      .borderRadius(Radius.card)
      .backgroundColor($r('app.color.bg_card'))

      // 睡眠日记列表
      if (this.store.diaryEntries.length === 0 && this.store.autoRecords.length === 0) {
        EmptyState({
          title: '还没有睡眠记录',
          message: '醒来花 10 秒记一下昨晚睡眠，或播放助眠音满 3 分钟自动记录陪伴。',
          columns: 1,
          actions: [{ title: '记一晚睡眠', subtitle: '记录入睡时间、星级质量与醒来感受' }],
          onAction: (_idx: number) => this.openNewDiary()
        })
      } else {
        if (this.store.diaryEntries.length > 0) {
          Text('睡眠日记')
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.ink_secondary'))
            .width('100%')
            .padding({ left: Space.xxs, top: Space.xs })
          ForEach(this.store.diaryEntries, (entry: SleepDiaryEntry) => {
            this.diaryRow(entry)
          }, (entry: SleepDiaryEntry) => `${entry.id}_${entry.updatedAt}`)
        }

        if (this.store.autoRecords.length > 0) {
          Text('自动陪伴记录（已滤除短于 3 分钟试听）')
            .fontSize(Type.bodySm)
            .fontColor($r('app.color.ink_secondary'))
            .width('100%')
            .padding({ left: Space.xxs, top: Space.xs })
          ForEach(this.store.autoRecords.slice(0, 30), (rec: SleepRecord) => {
            this.autoSessionRow(rec)
          }, (rec: SleepRecord) => `auto_${rec.startedAt}`)
        }
      }
    }
    .width('100%')
  }

  @Builder
  cycleContent() {
    Column({ space: Space.m }) {
      this.cycleCalculatorCard()
      this.windDownCard()
    }
    .width('100%')
  }

  build() {
    Stack() {
      Column() {
        // 顶栏
        Row({ space: Space.xs }) {
          Text('睡眠记录')
            .fontSize(Type.page)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
          Blank()
          Button('导出')
            .height(44)
            .fontSize(Type.bodySm)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ink_primary'))
            .backgroundColor($r('app.color.bg_card'))
            .borderRadius(Radius.pill)
            .border({ width: 1, color: $r('app.color.field_border') })
            .padding({ left: Space.m, right: Space.m })
            .accessibilityText('导出睡眠记录为 CSV 表格或 Markdown 报告')
            .onClick(() => this.openExportPicker())
          Button('记一晚')
            .height(44)
            .fontSize(Type.bodySm)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.on_accent'))
            .backgroundColor($r('app.color.accent_strong'))
            .borderRadius(Radius.pill)
            .padding({ left: Space.m, right: Space.m })
            .onClick(() => this.openNewDiary())
        }
        .width('100%')
        .padding({ left: Space.l, right: Space.l, top: Space.xs, bottom: Space.s })

        Column() {
          this.subTabSwitch()
        }
        .width('100%')
        .constraintSize({ maxWidth: 680 })
        .padding({ left: Space.l, right: Space.l, bottom: Space.s })

        Scroll() {
          Column() {
            Column({ space: Space.m }) {
              if (this.subTab === 'diary') {
                this.diaryContent()
              } else {
                this.cycleContent()
              }
              Blank().height(Space.xxl)
            }
            .width('100%')
            .constraintSize({ maxWidth: 680 })
            .padding({ left: Space.l, right: Space.l, top: Space.xxs })
          }
          .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('100%')
      .bindSheet(this.showEditor, this.diaryEditorSheet(), this.sheetOpts(() => {
        this.showEditor = false;
      }))

      // 导出格式选择弹层（CSV 表格 / Markdown 报告）
      ModalOverlay({
        show: this.showExportModal,
        onClose: () => {
          this.showExportModal = false;
        }
      }) {
        Column({ space: Space.s }) {
          Text('导出睡眠记录')
            .fontSize(Type.title)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink_primary'))
            .width('100%')
          Text('通过系统安全面板保存到你指定的位置，无需申请存储权限。')
            .fontSize(Type.bodySm)
            .lineHeight(20)
            .fontColor($r('app.color.ink_secondary'))
            .width('100%')
          CozyButton({
            text: '导出 CSV 表格（Excel / WPS）',
            compact: true,
            onTap: () => {
              this.exportCsv().catch(() => ToastQueue.show('导出失败'));
            }
          })
          CozyButton({
            text: '导出 Markdown 报告（.md）',
            kind: 'ghost',
            compact: true,
            onTap: () => {
              this.exportMarkdown().catch(() => ToastQueue.show('导出失败'));
            }
          })
        }
        .width('100%')
      }

      ConfirmDialog({
        show: this.deleteDiaryTarget !== null,
        title: '删除睡眠记录',
        message: this.deleteDiaryTarget ? `确定删除 ${this.deleteDiaryTarget.sleepDate} 的睡眠日记吗？` : '',
        confirmLabel: '删除',
        danger: true,
        onCancel: () => {
          this.deleteDiaryTarget = null;
        },
        onConfirm: () => {
          if (this.deleteDiaryTarget) {
            this.store.deleteDiaryEntry(this.deleteDiaryTarget.id);
            ToastQueue.show('已删除睡眠日记');
          }
          this.deleteDiaryTarget = null;
        }
      })

      ConfirmDialog({
        show: this.deleteAutoTarget !== null,
        title: '删除陪伴记录',
        message: '确定删除这条自动陪伴会话记录吗？',
        confirmLabel: '删除',
        danger: true,
        onCancel: () => {
          this.deleteAutoTarget = null;
        },
        onConfirm: () => {
          if (this.deleteAutoTarget) {
            this.store.deleteAutoRecord(this.deleteAutoTarget.startedAt);
            ToastQueue.show('已删除陪伴记录');
          }
          this.deleteAutoTarget = null;
        }
      })
    }
    .width('100%')
    .height('100%')
  }
}
