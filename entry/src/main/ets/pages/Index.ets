import { common } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Api } from '../service/Api';
import { DownloadManager } from '../service/DownloadManager';
import { HealthStore, MirrorTester } from '../service/Mirrors';
import { SettingsStore } from '../service/SettingsStore';
import {
  Asset,
  COLOR_ACCENT,
  COLOR_BG,
  COLOR_TEXT_DIM,
  DownloadItem,
  MirrorHealth,
  Release,
  Repo,
  Settings,
  cleanMarkdown,
  cloneSettings,
  emptyRepo
} from '../model/Models';
import { SearchView } from '../view/SearchView';
import { DownloadsView } from '../view/DownloadsView';
import { SettingsView } from '../view/SettingsView';
import { RepoDetailView } from '../view/RepoDetailView';
import { DownloadPicker } from '../view/DownloadPicker';

const TAB_TITLES: string[] = ['搜索', '下载', '设置'];

@Entry
@Component
struct Index {
  // 底部手势导航条占用高度（vp），由本页直接查询窗口避让区域得到，用于把标签栏顶到安全区内
  @State bottomInset: number = 0;

  @State tab: number = 0;

  // 详情页（叠加在主界面之上，主界面保持存活，返回后搜索结果不丢失）
  @State detailVisible: boolean = false;
  @State detailRepo: Repo = emptyRepo();
  @State detailReleases: Release[] = [];
  @State detailReadme: string = '';
  @State detailLoading: boolean = false;
  @State detailError: string = '';

  // 设置与镜像健康状态（启动时测速写入，下载选线面板直接展示）
  @State settings: Settings = SettingsStore.get();
  @State health: MirrorHealth[] = [];
  @State testing: boolean = false;

  // 下载列表
  @State downloads: DownloadItem[] = [];

  // 下载选线面板
  @State pickerVisible: boolean = false;
  @State pickerTitle: string = '';
  @State pickerSelection: string = 'auto';
  @State pickerActionLabel: string = '开始下载';
  private pickerTaskId: string = '';
  private pendingRepo: string = '';
  private pendingTag: string = '';
  private pendingAsset: Asset | null = null;

  private ctx: common.UIAbilityContext | null = null;

  aboutToAppear(): void {
    const host: common.Context | undefined = this.getUIContext().getHostContext();
    if (host !== undefined) {
      this.ctx = host as common.UIAbilityContext;
    }
    if (this.ctx === null) {
      return;
    }
    const c: common.UIAbilityContext = this.ctx;
    SettingsStore.init(c);
    this.settings = SettingsStore.get();
    // 延迟到首帧渲染之后再读取并写入安全区高度，确保状态更新能触发界面重排
    setTimeout(() => {
      this.loadSafeArea(c);
    }, 300);
    DownloadManager.init(c);
    DownloadManager.onUpdate = (items: DownloadItem[]) => {
      this.downloads = items;
    };
    DownloadManager.onHealthUpdate = (h: MirrorHealth) => {
      this.mergeHealth(h);
    };
    this.downloads = DownloadManager.snapshot();
    this.health = HealthStore.snapshot();
    // 启动时检测全部代理线路的延时/速度，结果供下载选线面板直接展示
    this.runSpeedTest(false);
  }

  /** 读取窗口底部避让区域（手势导航条/三键导航栏高度），避免底部标签栏被系统导航条挡住 */
  private loadSafeArea(c: common.UIAbilityContext): void {
    try {
      window.getLastWindow(c).then((win: window.Window) => {
        try {
          hilog.info(0x0001, 'KomiUI', 'loadSafeArea got window');
          this.readBottomInset(win);
          win.on('avoidAreaChange', () => {
            try {
              this.readBottomInset(win);
            } catch (e2) {
              hilog.warn(0x0001, 'KomiUI', 'avoidAreaChange refresh failed ' + JSON.stringify(e2));
            }
          });
        } catch (e) {
          hilog.warn(0x0001, 'KomiUI', 'loadSafeArea inner error ' + JSON.stringify(e));
        }
      }).catch((e: BusinessError) => {
        hilog.warn(0x0001, 'KomiUI', 'getLastWindow failed ' + JSON.stringify(e));
      });
    } catch (e) {
      hilog.warn(0x0001, 'KomiUI', 'loadSafeArea error ' + JSON.stringify(e));
    }
  }

  private readBottomInset(win: window.Window): void {
    const sys: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
    const nav: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
    const px: number = Math.max(sys.bottomRect.height, nav.bottomRect.height);
    const density: number = display.getDefaultDisplaySync().densityPixels;
    const vp: number = density > 0 ? px / density : px / 2;
    hilog.info(0x0001, 'KomiUI', 'bottomInset px=' + px + ' density=' + density + ' vp=' + vp);
    this.bottomInset = vp;
  }

  onBackPress(): boolean {
    if (this.pickerVisible) {
      this.pickerVisible = false;
      return true;
    }
    if (this.detailVisible) {
      this.closeDetail();
      return true;
    }
    if (this.tab !== 0) {
      this.tab = 0;
      return true;
    }
    return false;
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2200 });
    } catch (e) {
      // 忽略提示异常
    }
  }

  private mergeHealth(h: MirrorHealth): void {
    const list: MirrorHealth[] = [];
    let replaced: boolean = false;
    for (let i = 0; i < this.health.length; i++) {
      if (this.health[i].id === h.id) {
        list.push(h);
        replaced = true;
      } else {
        list.push(this.health[i]);
      }
    }
    if (!replaced) {
      list.push(h);
    }
    this.health = list;
    // 如果选线面板正开着，实时刷新面板里的数据
    if (this.pickerVisible) {
      this.health = list.slice();
    }
  }

  /** 测速全部线路：启动时自动调用一次，选线面板/设置页也可手动触发 */
  private async runSpeedTest(showToast: boolean): Promise<void> {
    if (this.testing) {
      return;
    }
    this.testing = true;
    try {
      await MirrorTester.testAll(this.settings, (h: MirrorHealth) => {
        this.mergeHealth(h);
      });
      if (showToast) {
        this.toast('测速完成，延时与速度已更新');
      }
    } catch (e) {
      if (showToast) {
        this.toast('测速过程中出现异常');
      }
    }
    this.testing = false;
  }

  private async openDetail(repo: Repo): Promise<void> {
    this.detailRepo = repo;
    this.detailReleases = [];
    this.detailReadme = '';
    this.detailError = '';
    this.detailLoading = true;
    this.detailVisible = true;
    await this.loadDetail();
  }

  private async loadDetail(): Promise<void> {
    const repo: Repo = this.detailRepo;
    const parts: string[] = repo.fullName.split('/');
    if (parts.length < 2) {
      this.detailError = '仓库名称无效';
      this.detailLoading = false;
      return;
    }
    this.detailLoading = true;
    this.detailError = '';
    try {
      const rel: Release[] = await Api.getReleases(parts[0], parts[1]);
      const rd: string = await Api.getReadme(parts[0], parts[1]);
      if (!this.detailVisible || this.detailRepo.id !== repo.id) {
        return;
      }
      this.detailReleases = rel;
      this.detailReadme = cleanMarkdown(rd);
    } catch (e) {
      const err = e as Error;
      if (this.detailVisible && this.detailRepo.id === repo.id) {
        this.detailError = err.message === undefined ? '获取版本信息失败' : err.message;
      }
    }
    if (this.detailVisible && this.detailRepo.id === repo.id) {
      this.detailLoading = false;
    }
  }

  private closeDetail(): void {
    this.detailVisible = false;
    this.detailLoading = false;
  }

  private defaultSelection(): string {
    if (!this.settings.mirrorEnabled) {
      return 'direct';
    }
    if (this.settings.autoMode) {
      return 'auto';
    }
    return this.settings.selectedMirrorId;
  }

  private lineName(id: string): string {
    if (id === 'auto') {
      return '自动选择';
    }
    return MirrorTester.findMirror(id, this.settings).name;
  }

  /** 点击「下载」：先打开选线面板（显示启动时测得的各线路延时/速度），选好线路再真正开始下载 */
  private handleDownload(asset: Asset, tag: string): void {
    this.pendingRepo = this.detailRepo.fullName;
    this.pendingTag = tag;
    this.pendingAsset = asset;
    this.pickerTaskId = '';
    this.pickerTitle = asset.name;
    this.pickerSelection = this.defaultSelection();
    this.pickerActionLabel = '开始下载';
    this.pickerVisible = true;
  }

  /** 下载中/下载失败的任务点「测速换线」：沿用同一面板，确认后从已下载的断点继续 */
  private openPickerForTask(id: string): void {
    let target: DownloadItem | null = null;
    for (let i = 0; i < this.downloads.length; i++) {
      if (this.downloads[i].id === id) {
        target = this.downloads[i];
        break;
      }
    }
    if (target === null) {
      return;
    }
    this.pickerTaskId = id;
    this.pickerTitle = target.assetName;
    this.pickerSelection = !this.settings.mirrorEnabled
      ? 'direct'
      : (target.selection === '' ? this.defaultSelection() : target.selection);
    this.pickerActionLabel = '使用此线路并继续下载';
    this.pickerVisible = true;
  }

  private onPickerConfirm(selection: string): void {
    this.pickerVisible = false;
    // 让设置里的「自动选线模式」与本次选择保持一致：
    // 手动点选具体线路 -> 自动选线模式关闭并把该线路设为指定线路；选「自动选择线路」 -> 重新开启自动选线模式
    this.applySelectionToSettings(selection);
    if (this.pickerTaskId === '') {
      const a: Asset | null = this.pendingAsset;
      if (a === null) {
        return;
      }
      DownloadManager.start(this.pendingRepo, this.pendingTag, a.name, a.downloadUrl, a.size, a.digest, selection);
      this.toast('已开始下载：' + a.name + '（线路：' + this.lineName(selection) + '）');
    } else {
      DownloadManager.switchMirror(this.pickerTaskId, selection);
      this.toast('已切换到「' + this.lineName(selection) + '」，将从断点继续下载');
    }
  }

  /** 根据选线面板的选择同步全局设置：具体线路=手动模式，auto=自动模式 */
  private applySelectionToSettings(selection: string): void {
    const cur: Settings = this.settings;
    if (!cur.mirrorEnabled) {
      return;
    }
    if (selection === 'auto') {
      if (!cur.autoMode) {
        const s: Settings = cloneSettings(cur);
        s.autoMode = true;
        SettingsStore.save(s);
        this.settings = s;
      }
      return;
    }
    if (cur.autoMode || cur.selectedMirrorId !== selection) {
      const s: Settings = cloneSettings(cur);
      s.autoMode = false;
      s.selectedMirrorId = selection;
      SettingsStore.save(s);
      this.settings = s;
    }
  }

  private async handleExport(id: string): Promise<void> {
    const c: common.UIAbilityContext | null = this.ctx;
    if (c === null) {
      return;
    }
    try {
      const ok: boolean = await DownloadManager.exportFile(id, c);
      if (ok) {
        this.toast('已导出到所选位置');
      }
    } catch (e) {
      const err = e as Error;
      this.toast(err.message === undefined ? '导出失败' : err.message);
    }
  }

  private openUrl(url: string): void {
    const c: common.UIAbilityContext | null = this.ctx;
    if (c === null) {
      return;
    }
    c.openLink(url).catch(() => {
      this.toast('无法打开浏览器');
    });
  }

  private onSettingsChange(s: Settings): void {
    SettingsStore.save(s);
    this.settings = s;
  }

  private onSettingsReset(): void {
    const d: Settings = SettingsStore.reset();
    this.settings = d;
    this.toast('已恢复默认设置');
    this.runSpeedTest(false);
  }

  private activeDownloadCount(): number {
    let n: number = 0;
    for (let i = 0; i < this.downloads.length; i++) {
      const st: string = this.downloads[i].status;
      if (st === 'running' || st === 'waiting' || st === 'verifying') {
        n++;
      }
    }
    return n;
  }

  private tabTitle(index: number): string {
    if (index === 1) {
      const n: number = this.activeDownloadCount();
      return n > 0 ? '下载 ' + n.toString() : '下载';
    }
    return TAB_TITLES[index];
  }

  @Builder
  TabBar() {
    Row() {
      ForEach(TAB_TITLES, (title: string, index: number) => {
        Column() {
          Text(this.tab === index ? '●' : '○')
            .fontSize(11)
            .fontColor(this.tab === index ? COLOR_ACCENT : COLOR_TEXT_DIM)
          Text(this.tabTitle(index))
            .fontSize(12)
            .fontWeight(this.tab === index ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.tab === index ? COLOR_ACCENT : COLOR_TEXT_DIM)
            .margin({ top: 3 })
        }
        .layoutWeight(1)
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          // 详情页/选线面板打开时忽略标签栏点击，防止触摸穿透把当前搜索页切走
          if (this.detailVisible || this.pickerVisible) {
            return;
          }
          this.tab = index;
        })
      }, (title: string, index: number) => title + '_' + this.tab.toString() + '_' + this.tabTitle(index))
    }
    .width('100%')
    .height(58)
    .backgroundColor('#11171E')
  }

  @Builder
  MainTabs() {
    Column() {
      // 三个页面常驻组件树，仅切换可见性：切走再切回、查看详情后返回，搜索词和搜索结果都不会丢
      Stack() {
        SearchView({
          onOpen: (repo: Repo) => {
            this.openDetail(repo);
          }
        })
          .width('100%')
          .height('100%')
          .visibility(this.tab === 0 ? Visibility.Visible : Visibility.None)
          .enabled(this.tab === 0)

        DownloadsView({
          items: this.downloads,
          mirrorEnabled: this.settings.mirrorEnabled,
          autoMode: this.settings.autoMode,
          onCancel: (id: string) => {
            DownloadManager.cancel(id);
          },
          onRetry: (id: string) => {
            DownloadManager.retry(id);
          },
          onRemove: (id: string) => {
            DownloadManager.remove(id);
          },
          onExport: (id: string) => {
            this.handleExport(id);
          },
          onClear: () => {
            DownloadManager.clearFinished();
          },
          onGoSettings: () => {
            this.tab = 2;
          },
          onPickLine: (id: string) => {
            this.openPickerForTask(id);
          }
        })
          .width('100%')
          .height('100%')
          .visibility(this.tab === 1 ? Visibility.Visible : Visibility.None)
          .enabled(this.tab === 1)

        SettingsView({
          settings: this.settings,
          health: this.health,
          testing: this.testing,
          onChange: (s: Settings) => {
            this.onSettingsChange(s);
          },
          onTest: () => {
            this.runSpeedTest(true);
          },
          onReset: () => {
            this.onSettingsReset();
          },
          onToast: (msg: string) => {
            this.toast(msg);
          }
        })
          .width('100%')
          .height('100%')
          .visibility(this.tab === 2 ? Visibility.Visible : Visibility.None)
          .enabled(this.tab === 2)
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
    // 详情页/选线面板打开时，禁用底层主界面，防止点击穿透到主界面标签栏
    .enabled(!this.detailVisible && !this.pickerVisible)
  }

  build() {
    Stack() {
      // 主界面始终保留在组件树中：返回详情后搜索结果、滚动位置都不会丢
      Column() {
        this.MainTabs()
        this.TabBar()
      }
      .width('100%')
      .height('100%')

      if (this.detailVisible) {
        RepoDetailView({
          repo: this.detailRepo,
          releases: this.detailReleases,
          readme: this.detailReadme,
          loading: this.detailLoading,
          errorMsg: this.detailError,
          onBack: () => {
            this.closeDetail();
          },
          onRetry: () => {
            this.loadDetail();
          },
          onDownload: (asset: Asset, tag: string) => {
            this.handleDownload(asset, tag);
          },
          onOpenUrl: (url: string) => {
            this.openUrl(url);
          }
        })
          .width('100%')
          .height('100%')
      }

      if (this.pickerVisible) {
        DownloadPicker({
          title: this.pickerTitle,
          initialSelection: this.pickerSelection,
          settings: this.settings,
          health: this.health,
          testing: this.testing,
          actionLabel: this.pickerActionLabel,
          onConfirm: (selection: string) => {
            this.onPickerConfirm(selection);
          },
          onClose: () => {
            this.pickerVisible = false;
          },
          onTest: () => {
            this.runSpeedTest(true);
          }
        })
          .width('100%')
          .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_BG)
  }
}