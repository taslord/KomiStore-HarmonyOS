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
import { DIRECT_MIRROR, MirrorTester } from '../service/Mirrors';

/**
 * 下载线路选择面板：
 * - 每条线路右侧都有独立的「下载 / 换用」按钮：点击后先对该线路做一次实时延时测速；
 *   测速可用才真正开始（或切换）下载，不可用则无法下载并提示换一条线路。
 * - 「自动选择线路」保持原有逻辑：按启动测速排名自动选线，失败自动换下一条并续传。
 * - 下载过程中也可从这里换线，已下载的部分会保留并续传。
 */
@Component
export struct DownloadPicker {
  @Prop title: string = '';
  @Prop settings: Settings = defaultSettings();
  @Prop health: MirrorHealth[] = [];
  @Prop testing: boolean = false;
  /** 每条线路按钮的文字：新下载为「下载」，下载中换线为「换用」 */
  @Prop actionLabel: string = '下载';
  /** 本次要下载 / 正在下载的真实文件地址，点线路按钮时用它对这条线路现场测速 */
  @Prop assetUrl: string = '';
  onConfirm: (selection: string) => void = () => {
  };
  onClose: () => void = () => {
  };
  onTest: () => void = () => {
  };
  /** 单条线路现场测速结果回传给父组件，用于刷新状态并写入线路健康表 */
  onHealthResult: (h: MirrorHealth) => void = () => {
  };
  /** 正在单独测速的线路 id（空表示没有） */
  @State testingId: string = '';
  @State hint: string = '';

  /** 线路排序：可用线路按延时从低到高；未测速的排中间；不可用的排最下面 */
  private routeDefs(): MirrorDef[] {
    if (!this.settings.mirrorEnabled) {
      return [DIRECT_MIRROR];
    }
    const list: MirrorDef[] = MirrorTester.allMirrors(this.settings).slice();
    list.sort((a: MirrorDef, b: MirrorDef): number => {
      const ha: MirrorHealth | undefined = this.healthOf(a.id);
      const hb: MirrorHealth | undefined = this.healthOf(b.id);
      const ga: number = (ha !== undefined && ha.ok) ? 0 : (ha === undefined ? 1 : 2);
      const gb: number = (hb !== undefined && hb.ok) ? 0 : (hb === undefined ? 1 : 2);
      if (ga !== gb) {
        return ga - gb;
      }
      if (ga === 0 && ha !== undefined && hb !== undefined && ha.latency !== hb.latency) {
        return ha.latency - hb.latency;
      }
      if (a.name === b.name) {
        return 0;
      }
      return a.name < b.name ? -1 : 1;
    });
    return list;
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
    if (this.testingId === id) {
      return '测速中…';
    }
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
    if (this.testingId === id) {
      return COLOR_ACCENT;
    }
    const h: MirrorHealth | undefined = this.healthOf(id);
    if (h === undefined) {
      return COLOR_TEXT_DIM;
    }
    return h.ok ? COLOR_OK : COLOR_BAD;
  }

  private buttonText(id: string): string {
    if (this.testingId === id) {
      return '测速中…';
    }
    return this.actionLabel;
  }

  private anyBusy(): boolean {
    return this.testingId !== '';
  }

  /** 单条线路：现场测速 -> 可用则开始/切换下载，不可用则不能下载并提示 */
  private async testAndUse(m: MirrorDef): Promise<void> {
    if (this.anyBusy()) {
      return;
    }
    this.hint = '';
    this.testingId = m.id;
    try {
      // 用本次要下载的真实文件地址现场测速：能真正读到文件数据才算可用
      const h: MirrorHealth = await MirrorTester.testMirrorForUrl(m, this.assetUrl);
      this.onHealthResult(h);
      if (h.ok) {
        this.testingId = '';
        this.onConfirm(m.id);
        return;
      }
      this.hint = m.name + ' 当前不可用（无法读取该文件），无法下载。请换一条线路，或稍后重新测速再试。';
    } catch (e) {
      this.hint = m.name + ' 测速失败，无法下载。请换一条线路重试。';
    }
    this.testingId = '';
  }

  /** 自动选择线路：保持原有自动选线模式与失败自动换线逻辑不变 */
  private useAuto(): void {
    if (this.anyBusy()) {
      return;
    }
    this.hint = '';
    this.onConfirm('auto');
  }

  @Builder
  AutoRow() {
    Row() {
      Text('⚡')
        .fontSize(15)
        .fontColor(COLOR_ACCENT)
        .margin({ right: 8 })
      Column() {
        Row() {
          Text('自动选择线路')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(COLOR_TEXT)
          if (this.settings.autoMode) {
            Text('当前模式')
              .fontSize(10)
              .fontColor('#0B1F2A')
              .backgroundColor(COLOR_ACCENT)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(8)
              .margin({ left: 6 })
          }
        }
        .alignItems(VerticalAlign.Center)

        Text('按启动测速结果从快到慢自动选线，某条线路失败会自动换下一条并续传')
          .fontSize(11)
          .fontColor(COLOR_TEXT_DIM)
          .margin({ top: 2 })
          .lineHeight(15)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button(this.settings.autoMode ? '自动下载' : '开启并下载')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor('#0B1F2A')
        .backgroundColor(COLOR_ACCENT)
        .height(34)
        .borderRadius(17)
        .padding({ left: 12, right: 12 })
        .margin({ left: 8 })
        .enabled(!this.anyBusy())
        .onClick(() => {
          this.useAuto();
        })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.settings.autoMode ? '#1B3344' : COLOR_CARD)
    .borderRadius(12)
    .border({
      width: this.settings.autoMode ? 1 : 0,
      color: this.settings.autoMode ? COLOR_ACCENT : Color.Transparent
    })
    .margin({ bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  RouteRow(m: MirrorDef) {
    Row() {
      Column() {
        Row() {
          Text(m.name)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(COLOR_TEXT)
            .maxLines(1)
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

        Text('当前状态：' + this.statusLabel(m.id))
          .fontSize(11)
          .fontColor(this.statusColor(m.id))
          .margin({ top: 3 })
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button(this.buttonText(m.id))
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor('#0B1F2A')
        .backgroundColor(this.testingId === m.id ? COLOR_CARD_LIGHT : COLOR_ACCENT)
        .height(34)
        .borderRadius(17)
        .padding({ left: 14, right: 14 })
        .margin({ left: 8 })
        .enabled(!this.anyBusy())
        .onClick(() => {
          this.testAndUse(m);
        })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(COLOR_CARD)
    .borderRadius(12)
    .margin({ bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column() {
      Blank()
        .width('100%')
        .layoutWeight(1)
        .onClick(() => {
          if (!this.anyBusy()) {
            this.onClose();
          }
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
              if (!this.anyBusy()) {
                this.onClose();
              }
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Text(this.settings.mirrorEnabled
          ? '点任意线路右侧的「' + this.actionLabel + '」按钮，会先用本次要下载的真实文件地址对这条线路现场测速：能读到文件数据才会开始（或切换）下载，不可用则无法下载。线路已按延时从低到高排序，不可用的在底部。'
          : '镜像加速已关闭，仅可使用「直连 GitHub」下载；点右侧按钮测速通过后才会开始。可到「设置」里开启镜像加速。')
          .fontSize(11)
          .fontColor(COLOR_TEXT_DIM)
          .lineHeight(16)
          .width('100%')
          .margin({ top: 8 })

        if (this.hint !== '') {
          Text(this.hint)
            .fontSize(12)
            .fontColor(COLOR_BAD)
            .width('100%')
            .lineHeight(17)
            .margin({ top: 8 })
        }

        Scroll() {
          Column() {
            if (this.settings.mirrorEnabled) {
              this.AutoRow()
            }
            ForEach(this.routeDefs(), (m: MirrorDef) => {
              this.RouteRow(m)
            }, (m: MirrorDef) => m.id + '_' + this.testingId + '_' + this.statusLabel(m.id) + '_' + this.settings.autoMode.toString() +
              '_' + this.settings.selectedMirrorId + '_' + this.testing.toString())
          }
          .width('100%')
        }
        .width('100%')
        .height(360)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .margin({ top: 10 })

        Row() {
          Button(this.testing ? '正在测速全部线路…' : '重新测速全部线路（仅更新状态）')
            .fontSize(14)
            .fontColor(COLOR_ACCENT)
            .backgroundColor(COLOR_CARD_LIGHT)
            .height(42)
            .borderRadius(21)
            .layoutWeight(1)
            .enabled(!this.testing && !this.anyBusy())
            .onClick(() => {
              this.hint = '';
              this.onTest();
            })
        }
        .width('100%')
        .margin({ top: 6 })

        Text('测速只在内存里读取真实文件的约 32 KB 片段，不写任何文件，不会在手机里留下残留文件。')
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
    // 关键：遮罩层自身响应触摸（默认模式=自身和子节点都响应、阻塞兄弟节点），
    // 让子节点按钮正常点击，同时禁止点击穿透到底下的详情页/下载按钮
    .onClick(() => {
    })
  }
}