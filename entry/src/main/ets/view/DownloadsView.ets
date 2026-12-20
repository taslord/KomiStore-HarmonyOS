import {
  COLOR_ACCENT,
  COLOR_BAD,
  COLOR_CARD,
  COLOR_CARD_LIGHT,
  COLOR_OK,
  COLOR_SURFACE,
  COLOR_TEXT,
  COLOR_TEXT_DIM,
  COLOR_WARN,
  DownloadItem,
  fileKind,
  formatSize
} from '../model/Models';

/** 下载管理页：进度、速度、当前线路、校验结果与重试/取消/导出 */
@Component
export struct DownloadsView {
  @Prop items: DownloadItem[] = [];
  @Prop mirrorEnabled: boolean = true;
  @Prop autoMode: boolean = true;
  onCancel: (id: string) => void = () => {
  };
  onRetry: (id: string) => void = () => {
  };
  onRemove: (id: string) => void = () => {
  };
  onExport: (id: string) => void = () => {
  };
  onClear: () => void = () => {
  };
  onGoSettings: () => void = () => {
  };
  /** 打开选线面板：重新测速并切换下载线路（从已下载的断点继续） */
  onPickLine: (id: string) => void = () => {
  };

  private percent(it: DownloadItem): number {
    if (it.total <= 0) {
      return 0;
    }
    let p: number = Math.floor(it.received * 100 / it.total);
    if (p < 0) {
      p = 0;
    }
    if (p > 100) {
      p = 100;
    }
    return p;
  }

  private statusText(it: DownloadItem): string {
    if (it.status === 'waiting') {
      return '排队中…';
    }
    if (it.status === 'running') {
      if (it.selection === 'auto' && it.attempts > 1) {
        return '下载中 · 线路 ' + it.mirrorName + '（第 ' + it.attempts.toString() + ' 次尝试，已自动切换并续传）';
      }
      return '下载中 · 线路 ' + it.mirrorName + (it.selection === 'auto' ? '' : '（指定线路）');
    }

    if (it.status === 'verifying') {
      return '下载完成，正在校验 SHA-256…';
    }
    if (it.status === 'done') {
      return it.verified ? '已完成 · SHA-256 校验通过' : '已完成';
    }
    if (it.status === 'failed') {
      return '下载失败';
    }
    return '已取消';
  }

  private statusColor(it: DownloadItem): string {
    if (it.status === 'done') {
      return COLOR_OK;
    }
    if (it.status === 'failed') {
      return COLOR_BAD;
    }
    if (it.status === 'verifying') {
      return COLOR_WARN;
    }
    if (it.status === 'canceled') {
      return COLOR_TEXT_DIM;
    }
    return COLOR_ACCENT;
  }

  private isActive(it: DownloadItem): boolean {
    return it.status === 'running' || it.status === 'waiting' || it.status === 'verifying';
  }

  build() {
    Column() {
      Row() {
        Text('下载管理')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(COLOR_TEXT)
          .layoutWeight(1)
        Button('镜像设置')
          .fontSize(13)
          .fontColor(COLOR_ACCENT)
          .backgroundColor(COLOR_CARD)
          .height(34)
          .padding({ left: 12, right: 12 })
          .borderRadius(17)
          .onClick(() => {
            this.onGoSettings();
          })
        Button('清理已结束')
          .fontSize(13)
          .fontColor(COLOR_TEXT_DIM)
          .backgroundColor(COLOR_CARD)
          .height(34)
          .padding({ left: 12, right: 12 })
          .borderRadius(17)
          .margin({ left: 8 })
          .onClick(() => {
            this.onClear();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      // 加速状态提示
      Row() {
        Text(this.mirrorEnabled ? '⚡' : '○')
          .fontSize(16)
          .fontColor(this.mirrorEnabled ? COLOR_ACCENT : COLOR_TEXT_DIM)
        Column() {
          Text(this.mirrorEnabled
            ? (this.autoMode ? '镜像加速已开启 · 自动选择最快线路' : '镜像加速已开启 · 严格使用指定线路，不自动换线')
            : '镜像加速已关闭 · 全部直连 GitHub')
            .fontSize(13)
            .fontColor(COLOR_TEXT)
          Text(this.mirrorEnabled
            ? (this.autoMode
              ? '点下载可查看启动测速的线路延时并选线；自动模式失败自动换线，支持多线程分段与断点续传。'
              : '点下载可查看启动测速的线路延时并选线；当前为手动模式：严格使用指定线路，不会自动换线，支持断点续传。')
            : '如果下载很慢或失败，建议到「设置」里开启镜像加速。')
            .fontSize(12)
            .fontColor(COLOR_TEXT_DIM)
            .margin({ top: 3 })
            .lineHeight(17)
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: 8 })
        .layoutWeight(1)
      }
      .width('100%')
      .padding(12)
      .backgroundColor(COLOR_CARD)
      .borderRadius(14)
      .alignItems(VerticalAlign.Top)

      if (this.items.length === 0) {
        Column() {
          Text('还没有下载任务')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(COLOR_TEXT)
          Text('在「搜索」里打开一个应用，点击资源右侧的「下载」即可开始')
            .fontSize(13)
            .fontColor(COLOR_TEXT_DIM)
            .textAlign(TextAlign.Center)
            .margin({ top: 8, left: 30, right: 30 })
            .lineHeight(19)
          Text('下载的文件保存在应用沙箱里，点「删除(含文件)」或「清理已结束」会连文件一起删掉，释放空间')
            .fontSize(12)
            .fontColor(COLOR_TEXT_DIM)
            .textAlign(TextAlign.Center)
            .margin({ top: 10, left: 30, right: 30 })
            .lineHeight(18)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 12 }) {
          ForEach(this.items, (it: DownloadItem) => {
            ListItem() {
              Column() {
                Text(it.assetName)
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(COLOR_TEXT)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(it.repoFullName + (it.tag !== '' ? ' · ' + it.tag : '') + ' · ' + fileKind(it.assetName))
                  .fontSize(12)
                  .fontColor(COLOR_TEXT_DIM)
                  .margin({ top: 4 })
                  .width('100%')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                // 进度条
                if (this.isActive(it) || it.status === 'done') {
                  Progress({ value: it.status === 'done' ? 100 : this.percent(it), total: 100, type: ProgressType.Linear })
                    .color(it.status === 'done' ? COLOR_OK : COLOR_ACCENT)
                    .backgroundColor(COLOR_CARD_LIGHT)
                    .width('100%')
                    .height(6)
                    .margin({ top: 10 })

                  Row() {
                    Text(formatSize(it.received > 0 ? it.received : 0) + ' / ' + formatSize(it.total > 0 ? it.total : it.size))
                      .fontSize(12)
                      .fontColor(COLOR_TEXT_DIM)
                    if (it.status === 'running') {
                      Text('· ' + formatSize(it.speed) + '/s')
                        .fontSize(12)
                        .fontColor(COLOR_ACCENT)
                        .margin({ left: 6 })
                    }
                    if (it.status === 'running' && it.resumedBytes > 0) {
                      Text('· 已续传 ' + formatSize(it.resumedBytes))
                        .fontSize(12)
                        .fontColor(COLOR_OK)
                        .margin({ left: 6 })
                    }
                    Blank()
                    Text((it.status === 'done' ? 100 : this.percent(it)).toString() + '%')
                      .fontSize(12)
                      .fontColor(COLOR_TEXT_DIM)
                  }
                  .width('100%')
                  .margin({ top: 4 })
                }

                Text(this.statusText(it))
                  .fontSize(12)
                  .fontColor(this.statusColor(it))
                  .width('100%')
                  .margin({ top: 8 })
                  .lineHeight(17)

                if (it.status === 'failed' && it.error !== '') {
                  Text(it.error)
                    .fontSize(12)
                    .fontColor(COLOR_BAD)
                    .width('100%')
                    .margin({ top: 4 })
                    .lineHeight(17)
                }

                if (!this.isActive(it)) {
                  Row() {
                    if (it.status === 'failed' || it.status === 'canceled') {
                      Button('继续 / 重试')
                        .fontSize(13)
                        .fontColor('#0B1F2A')
                        .backgroundColor(COLOR_ACCENT)
                        .height(34)
                        .borderRadius(17)
                        .padding({ left: 16, right: 16 })
                        .onClick(() => {
                          this.onRetry(it.id);
                        })
                      Button('换线路')
                        .fontSize(13)
                        .fontColor(COLOR_ACCENT)
                        .backgroundColor(COLOR_CARD_LIGHT)
                        .height(34)
                        .borderRadius(17)
                        .padding({ left: 14, right: 14 })
                        .margin({ left: 8 })
                        .onClick(() => {
                          this.onPickLine(it.id);
                        })
                    }
                    if (it.status === 'done') {
                      Button('导出 / 另存为')
                        .fontSize(13)
                        .fontColor('#0B1F2A')
                        .backgroundColor(COLOR_ACCENT)
                        .height(34)
                        .borderRadius(17)
                        .padding({ left: 16, right: 16 })
                        .onClick(() => {
                          this.onExport(it.id);
                        })
                    }
                    Blank()
                    Button('删除(含文件)')
                      .fontSize(13)
                      .fontColor(COLOR_TEXT_DIM)
                      .backgroundColor(COLOR_CARD_LIGHT)
                      .height(34)
                      .borderRadius(17)
                      .padding({ left: 14, right: 14 })
                      .onClick(() => {
                        this.onRemove(it.id);
                      })
                  }
                  .width('100%')
                  .margin({ top: 10 })
                } else {
                  Row() {
                    Button('测速换线')
                      .fontSize(13)
                      .fontColor(COLOR_ACCENT)
                      .backgroundColor(COLOR_CARD_LIGHT)
                      .height(34)
                      .borderRadius(17)
                      .padding({ left: 16, right: 16 })
                      .onClick(() => {
                        this.onPickLine(it.id);
                      })
                    Blank()
                    Button('取消')
                      .fontSize(13)
                      .fontColor(COLOR_TEXT)
                      .backgroundColor(COLOR_CARD_LIGHT)
                      .height(34)
                      .borderRadius(17)
                      .padding({ left: 18, right: 18 })
                      .onClick(() => {
                        this.onCancel(it.id);
                      })
                  }
                  .width('100%')
                  .margin({ top: 10 })
                }
              }
              .width('100%')
              .padding(14)
              .backgroundColor(COLOR_CARD)
              .borderRadius(18)
              .alignItems(HorizontalAlign.Start)
            }
          }, (it: DownloadItem, index: number) => it.id + '_' + it.status + '_' + Math.floor(it.received / 1024).toString() + '_' + it.attempts.toString() + '_' + it.selection + '_' + it.mirrorId + '_' + Math.floor(it.resumedBytes / 1024).toString())
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 12, right: 12, top: 10, bottom: 4 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_SURFACE)
  }
}