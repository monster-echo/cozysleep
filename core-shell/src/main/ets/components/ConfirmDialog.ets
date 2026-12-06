import { ModalOverlay } from './ModalOverlay';

/** 危险操作确认框：标题 + 说明 + 取消 / 确认，危险按钮采用高对比度 danger_solid。 */
@ComponentV2
export struct ConfirmDialog {
  @Param show: boolean = false;
  @Param title: string = '';
  @Param message: string = '';
  @Param confirmLabel: string = '确定';
  @Param cancelLabel: string = '取消';
  @Param danger: boolean = false;
  @Event onConfirm: () => void = () => {};
  @Event onCancel: () => void = () => {};

  build() {
    ModalOverlay({
      show: this.show,
      onClose: () => this.onCancel()
    }) {
      Column({ space: 16 }) {
        Text(this.title)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink_primary'))
          .width('100%')
        Text(this.message)
          .fontSize(14)
          .lineHeight(22)
          .fontColor($r('app.color.ink_secondary'))
          .width('100%')
        Row({ space: 12 }) {
          Button(this.cancelLabel)
            .layoutWeight(1)
            .height(44)
            .fontSize(15)
            .fontColor($r('app.color.ink_primary'))
            .backgroundColor($r('app.color.bg_primary'))
            .border({ width: 1, color: $r('app.color.field_border') })
            .borderRadius(14)
            .onClick(() => this.onCancel())
          Button(this.confirmLabel)
            .layoutWeight(1)
            .height(44)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.on_accent'))
            .backgroundColor(this.danger ? $r('app.color.danger_solid') : $r('app.color.accent_strong'))
            .borderRadius(14)
            .onClick(() => this.onConfirm())
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('100%')
    }
  }
}
