import { eq, ok, suite } from './harness';
import {
  AutoSleepSession,
  BREATH_SESSION_MINUTES,
  SleepDiaryEntry,
  UTF8_BOM,
  WIND_DOWN_ITEMS,
  buildCustomBreathPhases,
  buildTrendSeries,
  calculateSleepCycles,
  computeCaffeineCutoff,
  computeCombinedStats,
  computeSleepDurationMinutes,
  computeSleepScore,
  formatCustomCadenceSummary,
  formatDurationText,
  formatSleepDiaryCsv,
  formatSleepDiaryMarkdown,
  isValidAutoSleepSession,
  mergeDiaryEntries,
  normalizeBreathSessionMinutes,
  normalizeCustomBreathCadence,
  normalizeDiaryEntry,
  resolveWindDownState,
  shiftSleepDate,
  sleepDayKey,
  toggleWindDownItem
} from '../entry/src/main/ets/model/SleepDiaryLogic';

suite('05:00 AM sleep-day boundary & duration math', () => {
  const nightBeforeMidnight = new Date(2026, 11, 5, 23, 40, 0).getTime();
  const afterMidnightSameNight = new Date(2026, 11, 6, 0, 30, 0).getTime();
  const lateDawnSameNight = new Date(2026, 11, 6, 4, 59, 0).getTime();
  const nextMorningBoundary = new Date(2026, 11, 6, 5, 0, 0).getTime();

  eq(sleepDayKey(nightBeforeMidnight), '2026-12-05', '23:40 maps to Dec 05');
  eq(sleepDayKey(afterMidnightSameNight), '2026-12-05', '00:30 maps to same night Dec 05');
  eq(sleepDayKey(lateDawnSameNight), '2026-12-05', '04:59 still maps to Dec 05');
  eq(sleepDayKey(nextMorningBoundary), '2026-12-06', '05:00 transitions to Dec 06');

  eq(shiftSleepDate('2026-12-01', -1), '2026-11-30', 'month boundary backward shift');
  eq(computeSleepDurationMinutes('23:30', '07:15'), 465, 'cross-midnight duration 7h 45m');
  eq(computeSleepDurationMinutes('01:10', '08:10'), 420, 'same-morning duration 7h');
  eq(formatDurationText(465), '7 小时 45 分', 'duration label formatting');
});

suite('90-minute sleep cycle calculator & caffeine cutoff', () => {
  const planWake = calculateSleepCycles('wakeAt', '07:00');
  eq(planWake.options.length, 3, '3 cycle options for wakeAt');
  eq(planWake.options[0].cycles, 6, 'first option is 6 cycles (9h)');
  eq(planWake.options[0].time, '21:45', '6 cycles + 15m buffer before 07:00 -> 21:45');
  eq(planWake.options[1].cycles, 5, 'second option is 5 cycles (7.5h)');
  eq(planWake.options[1].time, '23:15', '5 cycles + 15m buffer before 07:00 -> 23:15');
  eq(planWake.options[1].recommended, true, '5 cycles marked as golden recommended');
  eq(planWake.options[2].cycles, 4, 'third option is 4 cycles (6h)');
  eq(planWake.options[2].time, '00:45', '4 cycles + 15m buffer before 07:00 -> 00:45');
  eq(planWake.recommendedBedtime, '23:15', 'recommended bedtime is 23:15');
  eq(planWake.caffeineCutoff, '15:15', 'caffeine cutoff is bedtime - 8h (15:15)');
  eq(computeCaffeineCutoff('00:30'), '16:30', 'caffeine cutoff wraps across midnight');

  const planNow = calculateSleepCycles('sleepNow', '23:00');
  eq(planNow.options.map((o) => o.cycles), [4, 5, 6], 'sleepNow ordered 4, 5, 6 cycles');
  eq(planNow.options[0].time, '05:15', '23:00 + 15m + 6h -> 05:15');
  eq(planNow.options[1].time, '06:45', '23:00 + 15m + 7.5h -> 06:45');
  eq(planNow.options[2].time, '08:15', '23:00 + 15m + 9h -> 08:15');
  eq(planNow.caffeineCutoff, '15:00', 'sleepNow caffeine cutoff is 23:00 - 8h -> 15:00');
});

suite('wind-down checklist persisted per 05:00 sleep-day', () => {
  ok(WIND_DOWN_ITEMS.length >= 4 && WIND_DOWN_ITEMS.length <= 6, '4..6 lightweight wind-down items');
  const t2340 = new Date(2026, 11, 5, 23, 40, 0).getTime();
  const t0030 = new Date(2026, 11, 6, 0, 30, 0).getTime();
  const t0600 = new Date(2026, 11, 6, 6, 0, 0).getTime();

  let st = resolveWindDownState('', t2340);
  eq(st.sleepDate, '2026-12-05', 'initial sleepDate is Dec 05');
  eq(st.completedIds.length, 0, 'starts unchecked');

  st = toggleWindDownItem(st, 'dim_lights', t2340);
  st = toggleWindDownItem(st, 'breathe_once', t0030);
  eq(st.sleepDate, '2026-12-05', '00:30 AM stays on Dec 05 sleep-day');
  eq(st.completedIds, ['dim_lights', 'breathe_once'], 'both items remain checked past midnight');

  const reloadedSameNight = resolveWindDownState(JSON.stringify(st), t0030);
  eq(reloadedSameNight.completedIds, ['dim_lights', 'breathe_once'], 'persisted JSON reloads cleanly before 05:00');

  const nextDayReset = resolveWindDownState(JSON.stringify(st), t0600);
  eq(nextDayReset.sleepDate, '2026-12-06', 'after 05:00 AM transitions to Dec 06');
  eq(nextDayReset.completedIds.length, 0, 'checklist resets cleanly for new sleep-day');
});

suite('0-100 sleep score & CSV UTF-8 BOM export', () => {
  const emptyScore = computeSleepScore([]);
  eq(emptyScore.score, 0, 'empty entries -> score 0');

  // Optimal regular nights across midnight (23:50 and 00:05 are only 15 mins apart!)
  const n1 = normalizeDiaryEntry({
    id: 'n1',
    sleepDate: '2026-12-04',
    bedtime: '23:50',
    wakeTime: '07:50',
    quality: 5,
    wakeState: '充沛',
    tags: ['阅读'],
    note: '深睡整晚, 无梦',
    recipeName: '雷雨夜',
    createdAt: 100,
    updatedAt: 100
  }) as SleepDiaryEntry;
  const n2 = normalizeDiaryEntry({
    id: 'n2',
    sleepDate: '2026-12-05',
    bedtime: '00:05',
    wakeTime: '08:05',
    quality: 5,
    wakeState: '充沛',
    tags: ['呼吸练习'],
    note: '状态"极佳"',
    recipeName: '海边露营',
    createdAt: 200,
    updatedAt: 200
  }) as SleepDiaryEntry;

  const optimal = computeSleepScore([n1, n2]);
  eq(optimal.durationScore, 45, '8h sleep hits full 45/45 duration score');
  eq(optimal.qualityScore, 35, '5-star rating hits full 35/35 quality score');
  eq(optimal.regularityScore, 20, 'cross-midnight 23:50 vs 00:05 recognized as regular (20/20)');
  eq(optimal.score, 100, 'optimal sleeper gets 100/100');
  eq(optimal.grade, '优佳', 'grade is 优佳');

  // Short & irregular sleep
  const bad1 = normalizeDiaryEntry({
    id: 'b1',
    sleepDate: '2026-12-04',
    bedtime: '22:00',
    wakeTime: '02:30',
    quality: 2,
    wakeState: '疲惫',
    tags: ['压力'],
    note: '=bad_formula',
    createdAt: 100,
    updatedAt: 100
  }) as SleepDiaryEntry;
  const bad2 = normalizeDiaryEntry({
    id: 'b2',
    sleepDate: '2026-12-05',
    bedtime: '03:00',
    wakeTime: '07:30',
    quality: 2,
    wakeState: '疲惫',
    tags: ['晚睡看屏'],
    note: '',
    createdAt: 200,
    updatedAt: 200
  }) as SleepDiaryEntry;
  const poor = computeSleepScore([bad1, bad2]);
  ok(poor.score < 55 && poor.regularityScore <= 6, 'short & erratic bedtime yields low score');

  const autoRec: AutoSleepSession = {
    startedAt: new Date(2026, 11, 5, 23, 30, 0).getTime(),
    endedAt: new Date(2026, 11, 6, 0, 0, 0).getTime(),
    recipeName: '雷雨夜',
    kind: 'sleep'
  };
  const csv = formatSleepDiaryCsv([n1, n2, bad1], [autoRec]);
  ok(csv.startsWith(UTF8_BOM), 'CSV starts with UTF-8 BOM (\\uFEFF)');
  ok(csv.indexOf('记录类型,归属夜晚,入睡或开始时间') > 0, 'CSV includes Chinese header columns');
  ok(csv.indexOf('"深睡整晚, 无梦"') > 0, 'CSV escapes commas in quotes');
  ok(csv.indexOf('"状态""极佳"""') > 0, 'CSV doubles inner double-quotes per RFC-4180');
  ok(csv.indexOf("'=bad_formula") > 0, 'CSV guards leading = against formula injection');
  ok(csv.indexOf('自动陪伴,2026-12-05') > 0, 'CSV includes valid auto-sleep session row');
});

suite('custom breathing cadence clamping & 0-second hold filtering', () => {
  eq(BREATH_SESSION_MINUTES, [1, 3, 5, 10, 15, 20], 'session minutes options match spec');
  eq(normalizeBreathSessionMinutes(15), 15, 'valid 15m preserved');
  eq(normalizeBreathSessionMinutes(7), 5, 'unsupported duration falls back to 5m');

  const clamped = normalizeCustomBreathCadence({
    inhaleSec: 1,
    holdInSec: -3,
    exhaleSec: 99,
    holdOutSec: 20
  });
  eq(clamped, { inhaleSec: 2, holdInSec: 0, exhaleSec: 10, holdOutSec: 8 }, 'cadence clamped to [2..8, 0..8, 2..10, 0..8]');

  const skipBothHolds = buildCustomBreathPhases({ inhaleSec: 4, holdInSec: 0, exhaleSec: 8, holdOutSec: 0 });
  eq(skipBothHolds.length, 2, 'both 0s holds skipped cleanly -> 2 active phases');
  eq(skipBothHolds.map((p) => p.kind), ['in', 'out'], 'only inhale and exhale remain');

  const skipOutHold = buildCustomBreathPhases({ inhaleSec: 4, holdInSec: 7, exhaleSec: 8, holdOutSec: 0 });
  eq(skipOutHold.length, 3, '0s holdOut skipped -> 3 active phases');
  eq(skipOutHold.map((p) => p.seconds), [4, 7, 8], '4-7-8 custom cadence matches');

  const fullFour = buildCustomBreathPhases({ inhaleSec: 5, holdInSec: 3, exhaleSec: 7, holdOutSec: 2 });
  eq(fullFour.length, 4, 'all 4 phases active when holds > 0');
  ok(formatCustomCadenceSummary({ inhaleSec: 4, holdInSec: 0, exhaleSec: 6, holdOutSec: 0 }).indexOf('每轮 10s') > 0,
    'summary omits 0s holds and sums cycle seconds');
});

suite('auto-session filtering, streak & combined analytics', () => {
  const shortTap: AutoSleepSession = {
    startedAt: new Date(2026, 11, 3, 23, 0, 0).getTime(),
    endedAt: new Date(2026, 11, 3, 23, 2, 10).getTime(),
    recipeName: '雷雨夜',
    kind: 'sleep'
  };
  const validNight1: AutoSleepSession = {
    startedAt: new Date(2026, 11, 3, 23, 50, 0).getTime(),
    endedAt: new Date(2026, 11, 4, 0, 35, 0).getTime(),
    recipeName: '雷雨夜',
    kind: 'sleep'
  };
  const validNight2AfterMidnight: AutoSleepSession = {
    startedAt: new Date(2026, 11, 5, 0, 20, 0).getTime(), // sleepDay = 2026-12-04!
    endedAt: new Date(2026, 11, 5, 1, 20, 0).getTime(),
    recipeName: '雷雨夜',
    kind: 'sleep'
  };
  const breatheSession: AutoSleepSession = {
    startedAt: new Date(2026, 11, 5, 22, 30, 0).getTime(), // sleepDay = 2026-12-05
    endedAt: new Date(2026, 11, 5, 22, 35, 0).getTime(),
    kind: 'breathe'
  };
  const shortBreathe: AutoSleepSession = {
    startedAt: new Date(2026, 11, 2, 22, 0, 0).getTime(),
    endedAt: new Date(2026, 11, 2, 22, 0, 30).getTime(),
    kind: 'breathe'
  };

  ok(!isValidAutoSleepSession(shortTap), '2m10s playback filtered out (< 3 min)');
  ok(isValidAutoSleepSession(validNight1), '45m playback valid');
  ok(isValidAutoSleepSession(breatheSession), '5m breathing session valid (>= 1 min)');
  ok(!isValidAutoSleepSession(shortBreathe), '30s breathing session filtered out');

  const diaryDec05 = normalizeDiaryEntry({
    id: 'd1',
    sleepDate: '2026-12-05',
    bedtime: '23:20',
    wakeTime: '07:20',
    quality: 5,
    wakeState: '充沛',
    tags: ['阅读', '呼吸练习'],
    note: '雨声很稳，一觉到天亮',
    recipeName: '海边露营',
    createdAt: 100,
    updatedAt: 200
  }) as SleepDiaryEntry;

  const checkNow = new Date(2026, 11, 6, 21, 0, 0).getTime();
  const stats = computeCombinedStats(
    [diaryDec05],
    [shortTap, shortBreathe, validNight1, validNight2AfterMidnight, breatheSession],
    checkNow
  );

  eq(stats.nights, 3, '3 distinct sleep nights (Dec 03, Dec 04 via 00:20 AM, Dec 05)');
  eq(stats.streak, 3, '3-night streak preserved before sleeping on Dec 06');
  eq(stats.avgQuality, 5, 'average quality from diary');
  eq(stats.topRecipe, '雷雨夜', 'most frequent recipe');
  eq(stats.breatheCount, 1, '1 completed breathing session');
  eq(stats.breatheMinutes, 5, '5 breathing minutes');
  ok(stats.sleepScore >= 90, 'combined stats exposes 0-100 sleepScore');

  const trend7 = buildTrendSeries([diaryDec05], [validNight1, validNight2AfterMidnight], 7, checkNow);
  eq(trend7.length, 7, '7-day trend length');
  const dec05Bar = trend7.find((p) => p.dateKey === '2026-12-05');
  ok(dec05Bar !== undefined && dec05Bar.durationMinutes === 480 && dec05Bar.quality === 5, 'diary overrides night duration');

  const trend30 = buildTrendSeries([diaryDec05], [validNight1], 30, checkNow);
  eq(trend30.length, 30, '30-day trend length');

  const md = formatSleepDiaryMarkdown([diaryDec05], [shortTap, validNight1, breatheSession], stats, checkNow);
  ok(md.indexOf('# 治愈睡眠 · 睡眠记录导出') === 0, 'Markdown header present');
  ok(md.indexOf('睡眠综合指数') > 0, 'Markdown includes sleep score');
  ok(md.indexOf('2026-12-05 · ★★★★★（充沛）') >= 0, 'Markdown includes star rating & wake state');
  ok(md.indexOf('雨声很稳，一觉到天亮') >= 0, 'Markdown includes diary note');
});

suite('diary merge conflict resolution', () => {
  const older = normalizeDiaryEntry({
    id: 'same_id',
    sleepDate: '2026-12-04',
    bedtime: '23:50',
    wakeTime: '07:00',
    quality: 3,
    wakeState: '一般',
    tags: [],
    note: 'old',
    createdAt: 100,
    updatedAt: 100
  }) as SleepDiaryEntry;
  const newer = normalizeDiaryEntry({
    id: 'same_id',
    sleepDate: '2026-12-04',
    bedtime: '23:30',
    wakeTime: '07:30',
    quality: 5,
    wakeState: '充沛',
    tags: ['运动'],
    note: 'updated',
    createdAt: 100,
    updatedAt: 500
  }) as SleepDiaryEntry;

  const merged = mergeDiaryEntries([older], [newer]);
  eq(merged.length, 1, 'deduplicated by id');
  eq(merged[0].quality, 5, 'newer updatedAt wins');
  eq(merged[0].note, 'updated', 'newer note preserved');
});
