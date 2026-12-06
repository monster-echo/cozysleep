import { MixTrack, SleepRecipe, SoundCategory, SoundDef } from '../common/Types';

/**
 * 声音目录：42 段环境音（12 免费 + 30 Pro）与内置配方。
 *
 * 音频全部由 scripts/gen-sounds.py 离线合成，文件名与这里的 id 一一对应
 * （scripts/check-sounds.py 会核对）。改这里不用改引擎。
 */
export class SoundCatalog {
  static readonly CATEGORIES: SoundCategory[] = ['nature', 'night', 'indoor', 'noise'];

  static readonly ALL: SoundDef[] = [
    // —— 自然 ——
    { id: 'rain_light', name: '小雨', emoji: '☔', category: 'nature', free: true,
      file: 'sounds/rain_light.wav', preGain: 1, hint: '细密的雨丝落在屋檐上' },
    { id: 'ocean_waves', name: '海浪', emoji: '🌊', category: 'nature', free: true,
      file: 'sounds/ocean_waves.wav', preGain: 1, hint: '一遍遍漫上沙滩的浪' },
    { id: 'stream', name: '溪流', emoji: '🏞️', category: 'nature', free: true,
      file: 'sounds/stream.wav', preGain: 1, hint: '山间潺潺的溪水' },
    { id: 'breeze', name: '微风', emoji: '🍃', category: 'nature', free: true,
      file: 'sounds/breeze.wav', preGain: 1, hint: '拂过树梢的林间风' },
    { id: 'thunder', name: '远雷', emoji: '⚡', category: 'nature', free: true,
      file: 'sounds/thunder.wav', preGain: 1, hint: '天边滚过的闷雷' },
    { id: 'rain_heavy', name: '暴雨', emoji: '🌂', category: 'nature', free: false,
      file: 'sounds/rain_heavy.wav', preGain: 1, hint: '酣畅的夏日暴雨' },
    { id: 'rain_window', name: '雨打窗户', emoji: '💧', category: 'nature', free: false,
      file: 'sounds/rain_window.wav', preGain: 1, hint: '雨点敲着玻璃淌下来' },
    { id: 'rain_leaves', name: '雨打树叶', emoji: '🌿', category: 'nature', free: false,
      file: 'sounds/rain_leaves.wav', preGain: 1, hint: '雨落在浓密的枝叶上' },
    { id: 'campfire', name: '篝火', emoji: '⛺', category: 'nature', free: false,
      file: 'sounds/campfire.wav', preGain: 1, hint: '噼啪作响的户外篝火' },
    { id: 'forest_birds', name: '森林鸟鸣', emoji: '🐦', category: 'nature', free: false,
      file: 'sounds/forest_birds.wav', preGain: 1, hint: '远处零星的鸟叫' },
    { id: 'waterfall', name: '瀑布', emoji: '💦', category: 'nature', free: false,
      file: 'sounds/waterfall.wav', preGain: 1, hint: '宽厚连绵的水声' },
    { id: 'lake_lap', name: '湖面细浪', emoji: '🌕', category: 'nature', free: false,
      file: 'sounds/lake_lap.wav', preGain: 1, hint: '轻轻拍岸的细浪' },
    { id: 'eaves_drip', name: '屋檐滴水', emoji: '🚰', category: 'nature', free: false,
      file: 'sounds/eaves_drip.wav', preGain: 1, hint: '一下一下的水滴声' },
    { id: 'wind_chimes', name: '檐下风铃', emoji: '🎐', category: 'nature', free: false,
      file: 'sounds/wind_chimes.wav', preGain: 1, hint: '偶尔响起的几声风铃' },
    { id: 'howling_wind', name: '呼啸寒风', emoji: '🌪️', category: 'nature', free: false,
      file: 'sounds/howling_wind.wav', preGain: 1, hint: '窗外呼啸的北风' },
    { id: 'whale_song', name: '鲸鱼低吟', emoji: '🐋', category: 'nature', free: false,
      file: 'sounds/whale_song.wav', preGain: 1, hint: '深海里悠长的鲸歌' },
    // —— 夜晚 ——
    { id: 'crickets', name: '夏夜虫鸣', emoji: '🦗', category: 'night', free: true,
      file: 'sounds/crickets.wav', preGain: 0.85, hint: '草丛里断续的蟋蟀声' },
    { id: 'cicadas', name: '盛夏蝉鸣', emoji: '☀️', category: 'night', free: false,
      file: 'sounds/cicadas.wav', preGain: 0.6, hint: '连绵起伏的蝉声' },
    { id: 'frogs', name: '蛙声', emoji: '🐸', category: 'night', free: false,
      file: 'sounds/frogs.wav', preGain: 1, hint: '池塘边此起彼伏的蛙鸣' },
    { id: 'owl', name: '猫头鹰', emoji: '🦉', category: 'night', free: false,
      file: 'sounds/owl.wav', preGain: 1, hint: '夜里咕咕的猫头鹰' },
    { id: 'nightingale', name: '夜莺轻唱', emoji: '🎵', category: 'night', free: false,
      file: 'sounds/nightingale.wav', preGain: 1, hint: '婉转清亮的夜莺' },
    // —— 室内 ——
    { id: 'fireplace', name: '壁炉', emoji: '🔥', category: 'indoor', free: true,
      file: 'sounds/fireplace.wav', preGain: 1, hint: '暖融融的炉火与轻响' },
    { id: 'fan', name: '电风扇', emoji: '🌀', category: 'indoor', free: true,
      file: 'sounds/fan.wav', preGain: 1, hint: '老风扇的嗡嗡声' },
    { id: 'aircon', name: '空调', emoji: '❄️', category: 'indoor', free: true,
      file: 'sounds/aircon.wav', preGain: 1, hint: '平稳的空调送风声' },
    { id: 'washing_machine', name: '洗衣机', emoji: '🧺', category: 'indoor', free: true,
      file: 'sounds/washing_machine.wav', preGain: 0.9, hint: '滚筒规律地转动' },
    { id: 'wall_clock', name: '老挂钟', emoji: '🕰️', category: 'indoor', free: false,
      file: 'sounds/wall_clock.wav', preGain: 0.8, hint: '滴答、滴答' },
    { id: 'page_turn', name: '翻书声', emoji: '📖', category: 'indoor', free: false,
      file: 'sounds/page_turn.wav', preGain: 1, hint: '偶尔翻过一页书' },
    { id: 'night_train', name: '深夜列车', emoji: '🚃', category: 'indoor', free: false,
      file: 'sounds/night_train.wav', preGain: 1, hint: '车轮规律的哐当声' },
    { id: 'cabin_hum', name: '客舱嗡鸣', emoji: '✈️', category: 'indoor', free: false,
      file: 'sounds/cabin_hum.wav', preGain: 1, hint: '机舱里低沉的背景声' },
    { id: 'humidifier', name: '加湿器', emoji: '💨', category: 'indoor', free: false,
      file: 'sounds/humidifier.wav', preGain: 1, hint: '细细的水雾声' },
    { id: 'heartbeat', name: '心跳声', emoji: '❤️', category: 'indoor', free: false,
      file: 'sounds/heartbeat.wav', preGain: 1, hint: '平稳舒缓的心跳' },
    { id: 'hair_dryer', name: '吹风机', emoji: '💇', category: 'indoor', free: false,
      file: 'sounds/hair_dryer.wav', preGain: 1, hint: '恒定柔和的呼呼风声' },
    { id: 'music_box', name: '八音盒摇篮曲', emoji: '🎶', category: 'indoor', free: false,
      file: 'sounds/music_box.wav', preGain: 1, hint: '轻轻的一首摇篮曲' },
    { id: 'shower', name: '热水淋浴', emoji: '🚿', category: 'indoor', free: false,
      file: 'sounds/shower.wav', preGain: 1, hint: '花洒落下的水声' },
    { id: 'vinyl_crackle', name: '老式唱片', emoji: '💿', category: 'indoor', free: false,
      file: 'sounds/vinyl_crackle.wav', preGain: 1, hint: '唱片的沙沙与爆点' },
    { id: 'cat_purr', name: '猫咪呼噜', emoji: '🐱', category: 'indoor', free: false,
      file: 'sounds/cat_purr.wav', preGain: 1, hint: '身边打呼噜的猫' },
    // —— 纯噪音 ——
    { id: 'white', name: '白噪音', emoji: '⚪', category: 'noise', free: true,
      file: 'sounds/white.wav', preGain: 0.9, hint: '全频段均匀的沙沙声' },
    { id: 'pink', name: '粉红噪音', emoji: '🌸', category: 'noise', free: true,
      file: 'sounds/pink.wav', preGain: 1, hint: '比白噪音更柔和' },
    { id: 'brown', name: '棕噪音', emoji: '🟫', category: 'noise', free: false,
      file: 'sounds/brown.wav', preGain: 1, hint: '低沉浑厚的嗡鸣' },
    { id: 'gray', name: '灰噪音', emoji: '🔘', category: 'noise', free: false,
      file: 'sounds/gray.wav', preGain: 0.9, hint: '各频段听感一样响' },
    { id: 'binaural_3', name: '双耳节拍 · 深睡', emoji: '🎧', category: 'noise', free: false,
      file: 'sounds/binaural_3.wav', preGain: 0.55, hint: '3Hz，建议佩戴耳机' },
    { id: 'binaural_6', name: '双耳节拍 · 放松', emoji: '🎧', category: 'noise', free: false,
      file: 'sounds/binaural_6.wav', preGain: 0.55, hint: '6Hz，建议佩戴耳机' }
  ];

  /** 首页精选的 5 个配方（前 3 个免费版完整可用）。 */
  static readonly FEATURED: string[] = ['storm_night', 'seaside', 'winter_fire', 'night_train', 'pink_sleep'];

  static readonly BUILT_IN_RECIPES: SleepRecipe[] = [
    { id: 'storm_night', name: '雷雨夜', emoji: '☔', isBuiltIn: true, createdAt: 0, tracks: [
      { soundId: 'rain_light', volume: 0.75 }, { soundId: 'thunder', volume: 0.5 },
      { soundId: 'fireplace', volume: 0.45 }] },
    { id: 'seaside', name: '海边露营', emoji: '🌊', isBuiltIn: true, createdAt: 0, tracks: [
      { soundId: 'ocean_waves', volume: 0.8 }, { soundId: 'breeze', volume: 0.45 }] },
    { id: 'winter_fire', name: '冬夜壁炉', emoji: '🔥', isBuiltIn: true, createdAt: 0, tracks: [
      { soundId: 'fireplace', volume: 0.7 }, { soundId: 'breeze', volume: 0.35 }] },
    { id: 'night_train', name: '深夜列车', emoji: '🚃', isBuiltIn: true, createdAt: 0, tracks: [
      { soundId: 'night_train', volume: 0.7 }, { soundId: 'rain_light', volume: 0.45 }] },
    { id: 'pink_sleep', name: '粉红深睡', emoji: '〰️', isBuiltIn: true, createdAt: 0, tracks: [
      { soundId: 'pink', volume: 0.6 }, { soundId: 'fan', volume: 0.35 }] },
    { id: 'summer_pond', name: '夏夜池塘', emoji: '🐸', isBuiltIn: true, createdAt: 0, tracks: [
      { soundId: 'crickets', volume: 0.6 }, { soundId: 'frogs', volume: 0.5 },
      { soundId: 'lake_lap', volume: 0.35 }] },
    { id: 'forest_morning', name: '森林清晨', emoji: '🐦', isBuiltIn: true, createdAt: 0, tracks: [
      { soundId: 'forest_birds', volume: 0.55 }, { soundId: 'stream', volume: 0.45 },
      { soundId: 'breeze', volume: 0.4 }] },
    { id: 'rain_window', name: '雨夜车窗', emoji: '💧', isBuiltIn: true, createdAt: 0, tracks: [
      { soundId: 'rain_window', volume: 0.75 }, { soundId: 'cabin_hum', volume: 0.3 }] },
    { id: 'deep_whale', name: '深海鲸歌', emoji: '🐋', isBuiltIn: true, createdAt: 0, tracks: [
      { soundId: 'whale_song', volume: 0.6 }, { soundId: 'brown', volume: 0.3 }] }
  ];

  /** 呼吸提示音（非循环）。 */
  static readonly CUE_IN: string = 'sounds/breath_in.wav';
  static readonly CUE_HOLD: string = 'sounds/breath_hold.wav';
  static readonly CUE_OUT: string = 'sounds/breath_out.wav';
  static readonly CUE_DONE: string = 'sounds/breath_done.wav';

  /** 稳态连续底噪 ID 集合；不在此集合内的归为细节/瞬态音轨，参与「智能声景递减」。 */
  private static readonly STEADY_IDS: Set<string> = new Set<string>([
    'rain_light', 'rain_heavy', 'rain_window', 'rain_leaves',
    'ocean_waves', 'stream', 'waterfall', 'lake_lap', 'breeze',
    'fan', 'aircon', 'cabin_hum', 'humidifier', 'hair_dryer', 'shower',
    'white', 'pink', 'brown', 'gray', 'binaural_3', 'binaural_6'
  ]);

  private static customDefs: SoundDef[] = [];

  static setCustomSounds(defs: SoundDef[]): void {
    SoundCatalog.customDefs = defs.slice();
  }

  static customSounds(): SoundDef[] {
    return SoundCatalog.customDefs.slice();
  }

  static isTransient(id: string): boolean {
    if (id.startsWith('custom_')) {
      return false;
    }
    return !SoundCatalog.STEADY_IDS.has(id);
  }

  static allValidIds(): string[] {
    const ids: string[] = [];
    for (const d of SoundCatalog.ALL) {
      ids.push(d.id);
    }
    for (const c of SoundCatalog.customDefs) {
      ids.push(c.id);
    }
    return ids;
  }

  static find(id: string): SoundDef | null {
    for (const def of SoundCatalog.ALL) {
      if (def.id === id) {
        return def;
      }
    }
    for (const def of SoundCatalog.customDefs) {
      if (def.id === id) {
        return def;
      }
    }
    return null;
  }

  static byCategory(category: string): SoundDef[] {
    if (category === 'all') {
      return SoundCatalog.ALL.concat(SoundCatalog.customDefs);
    }
    if (category === 'custom') {
      return SoundCatalog.customDefs.slice();
    }
    return SoundCatalog.ALL.filter((def: SoundDef) => def.category === category);
  }

  static recipe(id: string): SleepRecipe | null {
    for (const recipe of SoundCatalog.BUILT_IN_RECIPES) {
      if (recipe.id === id) {
        return recipe;
      }
    }
    return null;
  }

  /** 配方里只要有一轨是 Pro 声音，整个配方就按 Pro 处理。 */
  static isRecipePro(recipe: SleepRecipe): boolean {
    for (const track of recipe.tracks) {
      const def = SoundCatalog.find(track.soundId);
      if (def && !def.free) {
        return true;
      }
    }
    return false;
  }

  /** 配方里各轨的小图标，拼成一串（如「☔ 🌩️ 🔥」）。 */
  static emojiOf(track: MixTrack): string {
    const def = SoundCatalog.find(track.soundId);
    return def ? def.emoji : '🎵';
  }

  static categoryName(category: string): string {
    if (category === 'nature') {
      return '自然';
    }
    if (category === 'night') {
      return '夜晚';
    }
    if (category === 'indoor') {
      return '室内';
    }
    if (category === 'noise') {
      return '纯噪音';
    }
    if (category === 'custom') {
      return '本机导入';
    }
    if (category === 'mine') {
      return '我的配方';
    }
    return '全部';
  }
}
