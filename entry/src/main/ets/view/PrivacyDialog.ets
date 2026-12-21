import { COLOR_ACCENT, COLOR_CARD, COLOR_CARD_LIGHT, COLOR_TEXT, COLOR_TEXT_DIM } from '../model/Models';

/**
 * 首次启动隐私保护提示（用户主动点击「同意并继续」前，不初始化任何联网/登录/下载服务）
 */
@Component
export struct PrivacyDialog {
  onAgree: () => void = () => {
  };
  onDisagree: () => void = () => {
  };
  onOpenPolicy: () => void = () => {
  };

  @Builder
  Bullet(text: string) {
    Row() {
      Text('•')
        .fontSize(13)
        .fontColor(COLOR_ACCENT)
        .width(14)
        .margin({ top: 1 })
      Text(text)
        .fontSize(13)
        .fontColor(COLOR_TEXT_DIM)
        .lineHeight(20)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .margin({ bottom: 8 })
  }

  build() {
    Stack() {
      // 遮罩
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#CC000000')
        .onClick(() => {
          // 必须明确选择同意或不同意，点击遮罩不关闭
        })

      Column() {
        Text('隐私与权限说明')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(COLOR_TEXT)
          .width('100%')

        Text('欢迎使用 Komi 下载。在你使用前，请先阅读并了解我们如何处理你的信息。')
          .fontSize(13)
          .fontColor(COLOR_TEXT_DIM)
          .lineHeight(20)
          .width('100%')
          .margin({ top: 8, bottom: 12 })

        Scroll() {
          Column() {
            this.Bullet('本应用无需注册账号即可搜索和下载。搜索关键词、仓库名会发送到 GitHub 官方接口（api.github.com）和公开只读后端（api.github-store.org），用于返回搜索结果、Release 资源与 README。')
            this.Bullet('登录 GitHub 采用 GitHub 官方 OAuth 网页授权。登录令牌、账号名与头像地址仅保存在本机应用沙箱，只用于向 GitHub 请求你的账号信息、Star / Fork / Watch 状态及你的仓库列表；退出登录或清除数据即删除。')
            this.Bullet('下载的文件、下载记录、设置、自定义代理线路和线路缓存仅保存在本机应用沙箱。导出文件时由你通过系统文件选择器决定保存位置。')
            this.Bullet('使用镜像加速线路时，文件请求会经过你选择或应用内置的第三方加速线路；这些线路可能看到请求的 GitHub 地址和你的网络 IP。你可以随时在设置里关闭镜像加速，改为直连 GitHub。')
            this.Bullet('本应用不申请通讯录、短信、位置、相机、麦克风等权限，也不集成广告或统计分析 SDK，不会收集设备标识用于追踪。')
            this.Bullet('你可以随时在「设置 → 隐私与合规」查看完整隐私政策、撤回同意或清除本机全部数据。撤回同意后应用将退出，下次启动会重新询问。')

            Text('查看完整《隐私政策》')
              .fontSize(14)
              .fontColor(COLOR_ACCENT)
              .decoration({ type: TextDecorationType.Underline, color: COLOR_ACCENT })
              .padding({ top: 6, bottom: 10 })
              .onClick(() => {
                this.onOpenPolicy();
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Text('点击「同意并继续」即表示你已阅读并同意《隐私政策》。如不同意，应用将退出且不会上传任何信息。')
          .fontSize(11)
          .fontColor(COLOR_TEXT_DIM)
          .lineHeight(16)
          .width('100%')
          .margin({ top: 10, bottom: 12 })

        Row() {
          Button('不同意并退出')
            .fontSize(14)
            .fontColor(COLOR_TEXT)
            .backgroundColor(COLOR_CARD_LIGHT)
            .height(42)
            .borderRadius(21)
            .layoutWeight(1)
            .onClick(() => {
              this.onDisagree();
            })
          Button('同意并继续')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor('#0B1F2A')
            .backgroundColor(COLOR_ACCENT)
            .height(42)
            .borderRadius(21)
            .layoutWeight(1)
            .margin({ left: 10 })
            .onClick(() => {
              this.onAgree();
            })
        }
        .width('100%')
      }
      .width('90%')
      .height('78%')
      .padding(18)
      .backgroundColor(COLOR_CARD)
      .borderRadius(20)
      .border({ width: 1, color: COLOR_CARD_LIGHT })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }
}