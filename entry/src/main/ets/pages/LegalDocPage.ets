import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { AppTopBar, LegalBlock, LegalDocView, PageShell, parseLegalMarkdown } from 'core-shell';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { LegalDocParams } from '../common/Types';

/**
 * 《隐私政策》《用户服务协议》全文：随包内置在 rawfile/legal/*.md，不联网、不跳浏览器。
 * 源文件在仓库 docs/legal/ 下（与棱镜播放器同一套做法）。
 */
@Entry
@ComponentV2
struct LegalDocPage {
  @Local docType: string = 'privacy';
  @Local blocks: LegalBlock[] = [];

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as LegalDocParams | undefined;
    if (params && params.docType === 'agreement') {
      this.docType = 'agreement';
    }
    this.blocks = this.loadBlocks();
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private loadBlocks(): LegalBlock[] {
    const name = this.docType === 'agreement' ? 'legal/terms.md' : 'legal/privacy.md';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const raw = context.resourceManager.getRawFileContentSync(name);
      const text = util.TextDecoder.create('utf-8').decodeToString(raw);
      return parseLegalMarkdown(text);
    } catch (e) {
      hilog.error(0x0001, 'CozyLegal', 'load %{public}s failed: %{public}s', name, JSON.stringify(e));
      const fallback: LegalBlock[] = [{ kind: 'p', text: '协议文本缺失，请更新到最新版本。' }];
      return fallback;
    }
  }

  build() {
    Column() {
      AppTopBar({
        title: this.docType === 'agreement' ? '用户服务协议' : '隐私政策',
        subtitle: '治愈睡眠',
        onBack: () => this.getUIContext().getRouter().back()
      })
      PageShell({ maxWidth: 760 }) {
        Scroll() {
          Column() {
            LegalDocView({ blocks: this.blocks })
            Blank()
              .height(40)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 16, right: 16, top: 8 })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
