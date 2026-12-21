import { webview } from '@kit.ArkWeb';
import {
  COLOR_ACCENT,
  COLOR_CARD,
  COLOR_SURFACE,
  COLOR_TEXT,
  COLOR_TEXT_DIM
} from '../model/Models';

/**
 * 应用内网页浏览页：点击 README / 仓库详情里的普通链接时在软件内打开，
 * 页面里点到安装包、压缩包等下载链接时交给下载选线面板，用代理线路下载。
 */
@Component
export struct InAppBrowserView {
  @Prop url: string = '';
  onClose: () => void = () => {
  };
  onOpenExternal: (url: string) => void = () => {
  };
  onDownloadLink: (url: string) => void = () => {
  };
  private controller: webview.WebviewController = new webview.WebviewController();
  @State currentUrl: string = '';
  @State loading: boolean = true;
  private alive: boolean = true;

  aboutToAppear(): void {
    this.currentUrl = this.url;
    this.alive = true;
  }

  aboutToDisappear(): void {
    this.alive = false;
  }

  private displayHost(): string {
    const m: RegExpMatchArray | null = this.currentUrl.match(/^https?:\/\/([^\/]+)/i);
    if (m !== null && m[1] !== undefined) {
      return m[1];
    }
    return this.currentUrl === '' ? '网页' : this.currentUrl;
  }

  private checkDownloadLink(url: string): boolean {
    const lower: string = url.toLowerCase();
    const clean: string = lower.split('#')[0].split('?')[0];
    if (/^https?:\/\/(www\.)?github\.com\/[^\/]+\/[^\/]+\/releases\/(download|latest\/download)\//.test(clean)) {
      return true;
    }
    if (/^https?:\/\/(www\.)?github\.com\/[^\/]+\/[^\/]+\/releases\/assets\//.test(clean)) {
      return true;
    }
    if (/^https?:\/\/(www\.)?github\.com\/[^\/]+\/[^\/]+\/raw\//.test(clean)) {
      return true;
    }
    if (/^https?:\/\/(raw|objects|release-assets)\.githubusercontent\.com\//.test(clean)) {
      return true;
    }
    if (/^https?:\/\/codeload\.github\.com\//.test(clean)) {
      return true;
    }
    const last: string = clean.substring(clean.lastIndexOf('/') + 1);
    const dot: number = last.lastIndexOf('.');
    if (dot >= 0) {
      const ext: string = last.substring(dot);
      const exts: string[] = [
        '.apk', '.hap', '.app', '.exe', '.msi', '.msix', '.dmg', '.pkg', '.deb', '.rpm', '.appimage',
        '.zip', '.7z', '.rar', '.tar', '.gz', '.tgz', '.xz', '.bz2', '.zst', '.iso', '.img',
        '.jar', '.war', '.aar', '.ipa', '.bin', '.pdf', '.epub', '.mobi',
        '.mp4', '.mkv', '.avi', '.mov', '.mp3', '.flac', '.wav', '.ogg',
        '.ttf', '.otf', '.woff', '.woff2', '.csv', '.xlsx', '.docx', '.pptx',
        '.psd', '.ai', '.sketch', '.fig'
      ];
      if (exts.indexOf(ext) >= 0) {
        return true;
      }
    }
    return false;
  }

  build() {
    Column() {
      // 顶部导航
      Row() {
        Text('‹ 关闭')
          .fontSize(15)
          .fontColor(COLOR_ACCENT)
          .padding({ top: 8, bottom: 8, right: 10 })
          .onClick(() => {
            this.onClose();
          })
        Text(this.displayHost())
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
        Text('系统浏览器')
          .fontSize(13)
          .fontColor(COLOR_ACCENT)
          .padding({ top: 8, bottom: 8, left: 10 })
          .onClick(() => {
            if (this.currentUrl !== '') {
              this.onOpenExternal(this.currentUrl);
            }
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 4, bottom: 4 })
      .alignItems(VerticalAlign.Center)

      Stack() {
        Web({ src: this.url, controller: this.controller })
          .width('100%')
          .height('100%')
          .backgroundColor(Color.White)
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .fileAccess(false)
          .geolocationAccess(false)
          .onPageEnd(() => {
            if (!this.alive) {
              return;
            }
            this.loading = false;
            try {
              const u: string = this.controller.getUrl();
              if (u !== '' && u !== 'about:blank') {
                this.currentUrl = u;
              }
              // 去掉 target=_blank，避免页面内链接尝试弹新窗口导致点不动
              this.controller.runJavaScript(
                "(function(){var as=document.querySelectorAll('a[target]');for(var i=0;i<as.length;i++){as[i].removeAttribute('target');}})();"
              );
            } catch (e) {
              // 忽略注入失败
            }
          })
          .onLoadIntercept((event) => {
            const target: string = event.data.getRequestUrl();
            if (target.startsWith('http://') || target.startsWith('https://')) {
              if (this.checkDownloadLink(target)) {
                this.onDownloadLink(target);
                return true;
              }
              this.currentUrl = target;
              return false;
            }
            if (target.startsWith('mailto:') || target.startsWith('tel:')) {
              this.onOpenExternal(target);
              return true;
            }
            if (target.startsWith('about:') || target.startsWith('data:')) {
              return false;
            }
            return true;
          })
        if (this.loading) {
          Column() {
            LoadingProgress()
              .width(30)
              .height(30)
              .color(COLOR_ACCENT)
            Text('正在打开网页…')
              .fontSize(12)
              .fontColor(COLOR_TEXT_DIM)
              .margin({ top: 8 })
          }
          .justifyContent(FlexAlign.Center)
          .backgroundColor('#0d1117')
          .width('100%')
          .height('100%')
        }
      }
      .width('100%')
      .layoutWeight(1)
      .backgroundColor(COLOR_CARD)
      .margin({ left: 8, right: 8, bottom: 8 })
      .borderRadius(12)
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_SURFACE)
  }
}