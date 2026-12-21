import { webview } from '@kit.ArkWeb';
import { COLOR_ACCENT, COLOR_BG, COLOR_CARD, COLOR_TEXT, COLOR_TEXT_DIM } from '../model/Models';

/**
 * 本地文档查看页：隐私政策 / 开源许可（rawfile 离线 HTML，不联网）
 */
@Component
export struct DocView {
  @Prop kind: string = 'privacy';
  @Prop title: string = '隐私政策';
  onClose: () => void = () => {
  };
  private privacyController: webview.WebviewController = new webview.WebviewController();
  private licensesController: webview.WebviewController = new webview.WebviewController();

  build() {
    Column() {
      Row() {
        Text('‹ 关闭')
          .fontSize(15)
          .fontColor(COLOR_ACCENT)
          .padding({ left: 14, right: 12, top: 10, bottom: 10 })
          .onClick(() => {
            this.onClose();
          })
        Text(this.title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
        Text('本地文档')
          .fontSize(12)
          .fontColor(COLOR_TEXT_DIM)
          .padding({ left: 12, right: 14, top: 10, bottom: 10 })
      }
      .width('100%')
      .backgroundColor(COLOR_CARD)
      .alignItems(VerticalAlign.Center)

      if (this.kind === 'licenses') {
        Web({ src: $rawfile('licenses.html'), controller: this.licensesController })
          .width('100%')
          .layoutWeight(1)
          .backgroundColor('#0B0F14')
          .javaScriptAccess(false)
          .domStorageAccess(false)
          .fileAccess(false)
          .geolocationAccess(false)
      } else {
        Web({ src: $rawfile('privacy.html'), controller: this.privacyController })
          .width('100%')
          .layoutWeight(1)
          .backgroundColor('#0B0F14')
          .javaScriptAccess(false)
          .domStorageAccess(false)
          .fileAccess(false)
          .geolocationAccess(false)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_BG)
  }
}