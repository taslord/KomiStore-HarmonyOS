import { webview } from '@kit.ArkWeb';

/**
 * README 渲染视图：把 Markdown 原文交给本地 rawfile/readme.html（markdown-it + DOMPurify + GitHub 暗色样式）渲染。
 * 保留 GitHub README 的标题、表格、链接、图片、徽章、代码块、引用、折叠块等排版格式；
 * 外部链接交给系统浏览器打开，不启用任何远程脚本。
 */
@Component
export struct ReadmeWebView {
  @Prop @Watch('onContentChanged') markdown: string = '';
  @Prop @Watch('onContentChanged') owner: string = '';
  @Prop @Watch('onContentChanged') repo: string = '';
  @Prop @Watch('onContentChanged') branch: string = '';
  onOpenLink: (url: string) => void = () => {
  };
  private controller: webview.WebviewController = new webview.WebviewController();
  private pageReady: boolean = false;
  private alive: boolean = true;

  aboutToAppear(): void {
    this.alive = true;
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.pageReady = false;
  }

  onContentChanged(): void {
    if (this.pageReady) {
      this.pushMarkdown();
    }
  }

  private pushMarkdown(): void {
    if (!this.alive || !this.pageReady) {
      return;
    }
    try {
      const payload: string = JSON.stringify({
        markdown: this.markdown,
        owner: this.owner,
        repo: this.repo,
        branch: this.branch
      }).replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029');
      this.controller.runJavaScript('window.renderReadme(' + payload + ');');
    } catch (e) {
      // 页面尚未完成初始化或控制器已释放时忽略，下一次内容变化会重试
    }
  }

  build() {
    Web({ src: $rawfile('readme.html'), controller: this.controller })
      .width('100%')
      .layoutWeight(1)
      .backgroundColor('#0d1117')
      .javaScriptAccess(true)
      .domStorageAccess(false)
      .fileAccess(false)
      .geolocationAccess(false)
      .onPageEnd(() => {
        if (!this.alive) {
          return;
        }
        this.pageReady = true;
        this.pushMarkdown();
      })
      .onLoadIntercept((event) => {
        const url: string = event.data.getRequestUrl();
        if (url.startsWith('http://') || url.startsWith('https://') || url.startsWith('mailto:')) {
          this.onOpenLink(url);
          return true;
        }
        return false;
      })
  }
}