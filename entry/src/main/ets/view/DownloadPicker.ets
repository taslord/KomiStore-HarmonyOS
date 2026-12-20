import {
  COLOR_ACCENT,
  COLOR_BAD,
  COLOR_CARD,
  COLOR_CARD_LIGHT,
  COLOR_OK,
  COLOR_SURFACE,
  COLOR_TEXT,
  COLOR_TEXT_DIM,
  MirrorDef,
  MirrorHealth,
  Settings,
  defaultSettings,
  formatSize
} from '../model/Models';
import { MirrorTester } from '../service/Mirrors';

/**
 * 下载线路选择面板：
 * - 打开时直接展示软件启动时测得的各线路延时/速度（也可点「重新测速」现场再测）；
 * - 可手动指定任意一条线路（真实使用该线路），开启自动选线模式时还可选「自动选择」；
 * - 下载过程中也可从这里换线，已下载的部分会保留并续传。
 */
@Component
export struct DownloadPicker {
  @Prop title: string = '';
  @Prop initialSelection: string = 'auto';
  @Prop settings: Settings = defaultSettings();
  @Prop health: MirrorHealth[] = [];
  @Prop testing: boolean = false;
  @Prop actionLabel: string = '开始下载';
  onConfirm: (selection: string) => void = () => {
  };
  onClose: () => void = () => {
  };
  onTest: () => void = () => {
  };
  @State selected: string = '';

  aboutToAppear(): void {
    this.selected = this.normalize(this.initialSelection);
  }

  private normalize(v: string): string {
    if (!this.settings.mirrorEnabled) {
      return 'direct';
    }
    if (v === '' || v === 'auto') {
      return 'auto';
    }
    return MirrorTester.hasMirror(v, this.settings) ? v : 'direct';
  }

  private mirrors(): MirrorDef[] {
    return MirrorTester.allMirrors(this.settings);
  }

  private healthOf(id: string): MirrorHealth | undefined {
    for (let i = 0; i < this.health.length; i++) {
      if (this.health[i].id === id) {
        return this.health[i];
      }
    }
    return undefined;
  }

  private statusLabel(id: string): string {
    const h: MirrorHealth | undefined = this.healthOf(id);
    if (h === undefined) {
      return this.testing ? '测速中…' : '未测速';
    }
    if (h.ok) {
      let s: string = h.latency.toString() + ' ms';
      if (h.speed > 0) {
        s += ' · 约 ' + formatSize(h.speed) + '/s';
      }
      return s;
    }
    return '不可用';
  }

  private statusColor(id: string): string {
    const h: MirrorHealth | undefined = this.healthOf(id);
    if (h === undefined) {
      return COLOR_TEXT_DIM;
    }
    return h.ok ? COLOR_OK : COLOR_BAD;
  }

  private showAuto(): boolean {
    return this.settings.mirrorEnabled;
  }

  @Builder
  AutoRow() {
    Row() {
      Text(this.selected === 'auto' ? '●' : '○')
        .fontSize(16)
        .fontColor(this.selected === 'auto' ? COLOR_ACCENT : COLOR_TEXT_DIM)
        .margin({ right: 8 })
      Column() {
        Text('自动选择线路')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(COLOR_TEXT)
        Text(this.settings.autoMode
          ? '按启动测速结果从快到慢自动选线，某条线路失败会自动换下一条并续传'
          : '选择后会自动开启「自动选线模式」，按测速从快到慢自动选线，失败自动换下一条并续传')
          .fontSize(11)
          .fontColor(COLOR_TEXT_DIM)
          .margin({ top: 2 })
          .lineHeight(15)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.selected === 'auto' ? '#1B3344' : COLOR_CARD)
    .borderRadius(12)
    .border({
      width: this.selected === 'auto' ? 1 : 0,
      color: this.selected === 'auto' ? COLOR_ACCENT : Color.Transparent
    })
    .margin({ bottom: 8 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.selected = 'auto';
    })
  }

  build() {
    Column() {
      Blank()
        .width('100%')
        .layoutWeight(1)
        .onClick(() => {
          this.onClose();
        })

      Column() {
        Row() {
          Column() {
            Text('选择下载线路')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(COLOR_TEXT)
            Text(this.title)
              .fontSize(12)
              .fontColor(COLOR_TEXT_DIM)
              .margin({ top: 3 })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('关闭')
            .fontSize(14)
            .fontColor(COLOR_TEXT_DIM)
            .padding(8)
            .onClick(() => {
              this.onClose();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Text(this.settings.mirrorEnabled
          ? '延时为软件启动时的测速结果；觉得慢可以点「重新测速」现场测试速度，再选一条线路。选「自动选择线路」会开启自动选线模式；手动点选某条具体线路会自动关闭自动选线模式，之后仍可回到本面板选「自动选择线路」重新开启。'
          : '镜像加速已关闭，将直接连接 GitHub 下载。可到「设置」里开启镜像加速。')
          .fontSize(11)
          .fontColor(COLOR_TEXT_DIM)
          .lineHeight(16)
          .width('100%')
          .margin({ top: 8 })

        if (this.settings.mirrorEnabled) {
          Scroll() {
            Column() {
              if (this.showAuto()) {
                this.AutoRow()
              }
              ForEach(this.mirrors(), (m: MirrorDef) => {
                Row() {
                  Text(this.selected === m.id ? '●' : '○')
                    .fontSize(16)
                    .fontColor(this.selected === m.id ? COLOR_ACCENT : COLOR_TEXT_DIM)
                    .margin({ right: 8 })
                  Column() {
                    Row() {
                      Text(m.name)
                        .fontSize(14)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(COLOR_TEXT)
                      if (m.id === 'direct') {
                        Text('官方')
                          .fontSize(10)
                          .fontColor(COLOR_ACCENT)
                          .backgroundColor('#17384A')
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(8)
                          .margin({ left: 6 })
                      }
                      if (!this.settings.autoMode && this.settings.selectedMirrorId === m.id) {
                        Text('设置中指定')
                          .fontSize(10)
                          .fontColor('#0B1F2A')
                          .backgroundColor(COLOR_ACCENT)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(8)
                          .margin({ left: 6 })
                      }
                    }
                    .alignItems(VerticalAlign.Center)

                    Text(m.note)
                      .fontSize(11)
                      .fontColor(COLOR_TEXT_DIM)
                      .margin({ top: 2 })
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Text(this.statusLabel(m.id))
                    .fontSize(12)
                    .fontColor(this.statusColor(m.id))
                    .margin({ left: 8 })
                }
                .width('100%')
                .padding(12)
                .backgroundColor(this.selected === m.id ? '#1B3344' : COLOR_CARD)
                .borderRadius(12)
                .border({
                  width: this.selected === m.id ? 1 : 0,
                  color: this.selected === m.id ? COLOR_ACCENT : Color.Transparent
                })
                .margin({ bottom: 8 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.selected = m.id;
                })
              }, (m: MirrorDef) => m.id + '_' + this.selected + '_' + this.statusLabel(m.id) + '_' + this.testing.toString() + '_' + this.settings.autoMode.toString())
            }
            .width('100%')
          }
          .width('100%')
          .height(330)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .margin({ top: 10 })
        } else {
          Row().height(10)
          Row().height(10)
        }

        Row() {
          Button(this.testing ? '正在测速…' : '重新测速')
            .fontSize(14)
            .fontColor(COLOR_ACCENT)
            .backgroundColor(COLOR_CARD_LIGHT)
            .height(42)
            .borderRadius(21)
            .padding({ left: 16, right: 16 })
            .enabled(!this.testing)
            .onClick(() => {
              this.onTest();
            })
          Button(this.actionLabel)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor('#0B1F2A')
            .backgroundColor(COLOR_ACCENT)
            .height(42)
            .borderRadius(21)
            .layoutWeight(1)
            .margin({ left: 10 })
            .onClick(() => {
              this.onConfirm(this.normalize(this.selected));
            })
        }
        .width('100%')
        .margin({ top: 6 })

        Text('重新测速只会在内存里下载约 2 KB 的测速样本，不会在手机里留下任何文件。')
          .fontSize(10)
          .fontColor(COLOR_TEXT_DIM)
          .margin({ top: 8 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16, bottom: 20 })
      .backgroundColor(COLOR_SURFACE)
      .borderRadius({ topLeft: 20, topRight: 20 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#99000000')
  }
}