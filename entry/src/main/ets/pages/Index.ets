import { common } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Api } from '../service/Api';
import { DownloadManager } from '../service/DownloadManager';
import { GitHub } from '../service/GitHub';
import { GitHubAuth } from '../service/GitHubAuth';
import { HealthStore, MirrorTester } from '../service/Mirrors';
import { MirrorFeed } from '../service/MirrorFeed';
import { SettingsStore } from '../service/SettingsStore';
import { PrivacyStore } from '../service/PrivacyStore';
import { Translator } from '../service/Translator';
import {
  Asset,
  COLOR_ACCENT,
  COLOR_BG,
  COLOR_TEXT_DIM,
  DownloadItem,
  ForkResult,
  GitHubUser,
  MirrorHealth,
  Release,
  Repo,
  Settings,
  ViewerState,
  cloneSettings,
  emptyRepo
} from '../model/Models';
import { SearchView } from '../view/SearchView';
import { DownloadsView } from '../view/DownloadsView';
import { SettingsView } from '../view/SettingsView';
import { RepoDetailView } from '../view/RepoDetailView';
import { DownloadPicker } from '../view/DownloadPicker';
import { GitHubLoginPanel } from '../view/GitHubLoginPanel';
import { MyView } from '../view/MyView';
import { InAppBrowserView } from '../view/InAppBrowserView';
import { PrivacyDialog } from '../view/PrivacyDialog';
import { DocView } from '../view/DocView';

const TAB_TITLES: string[] = ['搜索', '下载', '设置', '我的'];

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
  @State pickerActionLabel: string = '下载';
  @State pickerTargetUrl: string = '';
  private pickerTaskId: string = '';
  /** 软件内网页（README / 仓库里的普通链接） */
  @State inAppVisible: boolean = false;
  @State inAppUrl: string = '';
  /** 详情页是从哪个底栏标签打开的，返回/从下载页回来时回到对应页面 */
  private detailOriginTab: number = 0;
  /** 从仓库详情点下载并自动跳到下载页后，侧滑返回时回到刚才的仓库详情页 */
  private backToDetailOnBack: boolean = false;
  private pendingRepo: string = '';
  private pendingTag: string = '';
  private pendingAsset: Asset | null = null;

  // 在线线路订阅状态
  @State mirrorFeedCount: number = 0;
  @State mirrorFeedUpdated: string = '';
  @State mirrorFeedRefreshing: boolean = false;

  // GitHub 登录与仓库互动（Star / Fork / Watch）
  @State ghToken: string = '';
  @State githubLogin: string = '';
  @State githubName: string = '';
  @State githubAvatar: string = '';
  /** 「我的」页面刷新计数：切到我的页、登录/退出、Star/Fork 后自增触发刷新 */
  @State myRefreshTick: number = 0;
  @State detailStarred: boolean = false;
  @State detailWatching: boolean = false;
  @State detailForked: boolean = false;
  @State detailActionBusy: string = '';
  @State loginVisible: boolean = false;
  @State loginBusy: boolean = false;
  @State loginError: string = '';
  private pendingAction: string = '';

  // 隐私合规：首次启动先征得同意，同意前不初始化任何联网/登录/下载/翻译服务
  @State privacyVisible: boolean = false;
  @State docVisible: boolean = false;
  @State docKind: string = 'privacy';
  @State docTitle: string = '隐私政策';
  private servicesStarted: boolean = false;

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
    PrivacyStore.init(c);
    SettingsStore.init(c);
    this.settings = SettingsStore.get();
    // 延迟到首帧渲染之后再读取并写入安全区高度，确保状态更新能触发界面重排
    setTimeout(() => {
      this.loadSafeArea(c);
    }, 300);
    if (PrivacyStore.hasConsented()) {
      this.startServicesAfterConsent();
    } else {
      this.privacyVisible = true;
    }
  }

  /** 用户同意隐私政策后再启动网络、登录、下载与本地翻译服务 */
  private startServicesAfterConsent(): void {
    const c: common.UIAbilityContext | null = this.ctx;
    if (c === null || this.servicesStarted) {
      return;
    }
    this.servicesStarted = true;
    // 加载内置离线英汉词库（README 本地翻译，不联网、无次数限制）
    Translator.init(c);
    GitHubAuth.init(c);
    this.syncGithubAuth();
    MirrorFeed.init(c);
    this.syncMirrorFeedInfo();
    DownloadManager.init(c);
    DownloadManager.onUpdate = (items: DownloadItem[]) => {
      this.downloads = items;
    };
    DownloadManager.onHealthUpdate = (h: MirrorHealth) => {
      this.mergeHealth(h);
    };
    this.downloads = DownloadManager.snapshot();
    this.health = HealthStore.snapshot();
    // 首屏渲染完成后稍等片刻再在后台检测全部代理线路的延时/速度，
    // 避免测速请求和用户第一下搜索抢带宽；结果仍供下载选线面板直接展示
    setTimeout(() => {
      this.runSpeedTest(false);
    }, 1200);
    // 后台检查在线线路列表是否有更新（过期或首次启动时拉取）
    this.autoRefreshMirrorFeed();
  }

  private onPrivacyAgree(): void {
    PrivacyStore.accept();
    this.privacyVisible = false;
    this.startServicesAfterConsent();
  }

  private onPrivacyDisagree(): void {
    const c: common.UIAbilityContext | null = this.ctx;
    if (c === null) {
      return;
    }
    c.terminateSelf().catch(() => {
      // 忽略退出异常
    });
  }

  private openDoc(kind: string, title: string): void {
    this.docKind = kind;
    this.docTitle = title;
    this.docVisible = true;
  }

  /** 撤回隐私同意：清除 GitHub 登录令牌并退出应用，下次启动重新展示隐私提示 */
  private withdrawConsent(): void {
    PrivacyStore.withdraw();
    this.logoutGithub();
    this.toast('已撤回隐私同意，应用将退出');
    const c: common.UIAbilityContext | null = this.ctx;
    if (c !== null) {
      setTimeout(() => {
        c.terminateSelf().catch(() => {
          // 忽略退出异常
        });
      }, 400);
    }
  }

  /** 清除本机全部数据：下载文件与记录、GitHub 登录状态、设置、线路缓存；保留隐私同意状态 */
  private clearLocalData(): void {
    GitHubAuth.logout();
    this.syncGithubAuth();
    const d: Settings = SettingsStore.reset();
    this.settings = d;
    DownloadManager.removeAll();
    this.downloads = DownloadManager.snapshot();
    MirrorFeed.clear();
    this.syncMirrorFeedInfo();
    this.health = [];
    this.toast('已清除本机全部数据');
  }

  private syncMirrorFeedInfo(): void {
    this.mirrorFeedCount = MirrorFeed.getCount();
    this.mirrorFeedUpdated = MirrorFeed.getUpdated();
  }

  /** 启动时自动同步在线线路（失败不影响内置线路使用） */
  private async autoRefreshMirrorFeed(): Promise<void> {
    try {
      const changed: boolean = await MirrorFeed.refreshIfNeeded();
      if (changed) {
        this.syncMirrorFeedInfo();
        if (!this.testing) {
          this.runSpeedTest(false);
        }
      }
    } catch (e) {
      // 忽略：在线列表不可用时继续使用内置线路与上次缓存
    }
  }

  /** 设置页手动「从网络更新线路」 */
  private async refreshMirrorsOnline(): Promise<void> {
    if (this.mirrorFeedRefreshing) {
      return;
    }
    this.mirrorFeedRefreshing = true;
    try {
      await MirrorFeed.refresh();
      this.syncMirrorFeedInfo();
      this.toast('在线线路已更新（' + this.mirrorFeedCount.toString() + ' 条），正在重新测速');
      await this.runSpeedTest(false);
    } catch (e) {
      const err = e as Error;
      this.toast(err.message === undefined ? '在线线路更新失败，请稍后重试' : err.message);
    }
    this.mirrorFeedRefreshing = false;
  }

  /** 单条线路现场测速结果：写入健康表并刷新界面 */
  private applyPickerHealth(h: MirrorHealth): void {
    HealthStore.put(h);
    this.mergeHealth(h);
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
    if (this.docVisible) {
      this.docVisible = false;
      return true;
    }
    if (this.privacyVisible) {
      // 未选择同意/不同意前不能通过返回键绕过隐私提示
      return true;
    }
    if (this.loginVisible) {
      if (!this.loginBusy) {
        this.loginVisible = false;
        this.pendingAction = '';
      }
      return true;
    }
    if (this.pickerVisible) {
      this.pickerVisible = false;
      return true;
    }
    if (this.inAppVisible) {
      this.inAppVisible = false;
      return true;
    }
    // 从仓库详情点下载后自动跳到了下载页：侧滑/返回键回到刚才的仓库详情页
    if (this.backToDetailOnBack && this.tab === 1 && !this.detailVisible) {
      this.backToDetailOnBack = false;
      this.tab = this.detailOriginTab;
      this.detailVisible = true;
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
    this.detailOriginTab = this.tab;
    this.detailRepo = repo;
    this.detailReleases = [];
    this.detailReadme = '';
    this.detailError = '';
    this.detailStarred = false;
    this.detailWatching = false;
    this.detailForked = false;
    this.detailActionBusy = '';
    this.detailLoading = true;
    this.backToDetailOnBack = false;
    this.detailVisible = true;
    if (this.ghToken !== '') {
      this.refreshViewerState(repo);
    }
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
      // Release 列表与 README 并行请求，避免串行等待导致详情页打开慢一倍
      const rdTask: Promise<string> = Api.getReadme(parts[0], parts[1], this.ghToken);
      const rel: Release[] = await Api.getReleases(parts[0], parts[1], this.ghToken);
      const rd: string = await rdTask;
      if (!this.detailVisible || this.detailRepo.id !== repo.id) {
        return;
      }
      this.detailReleases = rel;
      this.detailReadme = rd;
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
    this.backToDetailOnBack = false;
  }

  /* ---------- GitHub 登录与 Star / Fork / Watch ---------- */

  private syncGithubAuth(): void {
    this.ghToken = GitHubAuth.getToken();
    const u: GitHubUser | null = GitHubAuth.getUser();
    if (u !== null) {
      this.githubLogin = u.login;
      this.githubName = u.name;
      this.githubAvatar = u.avatarUrl;
    } else {
      this.githubLogin = '';
      this.githubName = '';
      this.githubAvatar = '';
    }
  }

  /** 登录后读取当前仓库的 Star / Watch / Fork 状态 */
  private async refreshViewerState(repo: Repo): Promise<void> {
    const token: string = this.ghToken;
    if (token === '') {
      return;
    }
    const parts: string[] = repo.fullName.split('/');
    if (parts.length < 2) {
      return;
    }
    try {
      const st: ViewerState = await GitHub.getViewerState(parts[0], parts[1], this.githubLogin, token);
      if (this.detailVisible && this.detailRepo.fullName === repo.fullName) {
        this.detailStarred = st.starred;
        this.detailWatching = st.watching;
        this.detailForked = st.forked;
      }
    } catch (e) {
      // 状态读取失败不影响详情页展示
    }
  }

  private openLogin(pendingAction: string): void {
    this.pendingAction = pendingAction;
    this.loginError = '';
    this.loginVisible = true;
  }

  private async submitLogin(token: string): Promise<void> {
    if (this.loginBusy) {
      return;
    }
    this.loginBusy = true;
    this.loginError = '';
    try {
      const user: GitHubUser = await GitHubAuth.login(token);
      this.syncGithubAuth();
      this.loginVisible = false;
      this.myRefreshTick++;
      this.toast('已登录 GitHub：@' + user.login);
      const action: string = this.pendingAction;
      this.pendingAction = '';
      if (this.detailVisible) {
        await this.refreshViewerState(this.detailRepo);
        if (action === 'star') {
          await this.toggleStar();
        } else if (action === 'fork') {
          await this.toggleFork();
        } else if (action === 'watch') {
          await this.toggleWatch();
        }
      }
    } catch (e) {
      const err = e as Error;
      this.loginError = err.message === undefined ? '登录失败，请重新获取验证码后再试' : err.message;
    }
    this.loginBusy = false;
  }

  private logoutGithub(): void {
    GitHubAuth.logout();
    this.syncGithubAuth();
    this.detailStarred = false;
    this.detailWatching = false;
    this.detailForked = false;
    this.myRefreshTick++;
    this.toast('已退出 GitHub 登录');
  }

  private actionErrorText(e: Object): string {
    const err = e as Error;
    const msg: string = err.message === undefined ? '操作失败，请稍后重试' : err.message;
    if (msg.indexOf('登录已失效') >= 0) {
      GitHubAuth.logout();
      this.syncGithubAuth();
      this.detailStarred = false;
      this.detailWatching = false;
      this.detailForked = false;
      this.pendingAction = '';
      this.loginError = '登录已失效，请重新登录 GitHub';
      this.loginVisible = true;
    }
    return msg;
  }

  private async toggleStar(): Promise<void> {
    if (this.ghToken === '') {
      this.openLogin('star');
      this.toast('请先登录 GitHub');
      return;
    }
    if (this.detailActionBusy !== '') {
      return;
    }
    const parts: string[] = this.detailRepo.fullName.split('/');
    if (parts.length < 2) {
      return;
    }
    const target: string = this.detailRepo.fullName;
    const next: boolean = !this.detailStarred;
    this.detailActionBusy = 'star';
    try {
      await GitHub.setStarred(parts[0], parts[1], next, this.ghToken);
      if (this.detailRepo.fullName === target) {
        this.detailStarred = next;
      }
      this.myRefreshTick++;
      this.toast(next ? '已 Star：' + target : '已取消 Star：' + target);
    } catch (e) {
      this.toast(this.actionErrorText(e));
    }
    this.detailActionBusy = '';
  }

  private async toggleWatch(): Promise<void> {
    if (this.ghToken === '') {
      this.openLogin('watch');
      this.toast('请先登录 GitHub');
      return;
    }
    if (this.detailActionBusy !== '') {
      return;
    }
    const parts: string[] = this.detailRepo.fullName.split('/');
    if (parts.length < 2) {
      return;
    }
    const target: string = this.detailRepo.fullName;
    const next: boolean = !this.detailWatching;
    this.detailActionBusy = 'watch';
    try {
      await GitHub.setWatching(parts[0], parts[1], next, this.ghToken);
      if (this.detailRepo.fullName === target) {
        this.detailWatching = next;
      }
      this.toast(next ? '已 Watch 订阅：' + target + '（仓库动态会通知你）' : '已取消 Watch 订阅：' + target);
    } catch (e) {
      this.toast(this.actionErrorText(e));
    }
    this.detailActionBusy = '';
  }

  private async toggleFork(): Promise<void> {
    if (this.ghToken === '') {
      this.openLogin('fork');
      this.toast('请先登录 GitHub');
      return;
    }
    if (this.detailActionBusy !== '') {
      return;
    }
    if (this.detailForked) {
      this.toast('你已经 Fork 过这个仓库了');
      return;
    }
    const parts: string[] = this.detailRepo.fullName.split('/');
    if (parts.length < 2) {
      return;
    }
    const target: string = this.detailRepo.fullName;
    this.detailActionBusy = 'fork';
    try {
      const res: ForkResult = await GitHub.forkRepo(parts[0], parts[1], this.ghToken);
      if (this.detailRepo.fullName === target) {
        this.detailForked = true;
      }
      this.myRefreshTick++;
      if (res.fullName !== '') {
        this.toast('Fork 成功：' + res.fullName);
      } else {
        this.toast('已向 GitHub 提交 Fork 请求');
      }
    } catch (e) {
      this.toast(this.actionErrorText(e));
    }
    this.detailActionBusy = '';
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

  private decodeUrlPart(s: string): string {
    try {
      return decodeURIComponent(s);
    } catch (e) {
      return s;
    }
  }

  /** 判断一个链接是否为可直接下载的文件链接（Release 资源、raw 文件、常见安装包/压缩包等） */
  private isDownloadLink(rawUrl: string): boolean {
    const url: string = rawUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return false;
    }
    const clean: string = url.split('#')[0].split('?')[0];
    const m: RegExpMatchArray | null = clean.match(/^https?:\/\/([^\/]+)(\/.*)?$/i);
    if (m === null) {
      return false;
    }
    const host: string = m[1].toLowerCase();
    const path: string = m[2] === undefined ? '/' : m[2];
    if (host === 'github.com' || host === 'www.github.com') {
      if (/^\/[^\/]+\/[^\/]+\/releases\/(download|latest\/download)\//i.test(path)) {
        return true;
      }
      if (/^\/[^\/]+\/[^\/]+\/releases\/assets\//i.test(path)) {
        return true;
      }
      if (/^\/[^\/]+\/[^\/]+\/raw\//i.test(path)) {
        return true;
      }
    }
    if (host === 'githubusercontent.com' || host.endsWith('.githubusercontent.com') ||
      host === 'codeload.github.com') {
      return true;
    }
    const last: string = path.substring(path.lastIndexOf('/') + 1).toLowerCase();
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
      return exts.indexOf(ext) >= 0;
    }
    return false;
  }

  private fileNameFromUrl(url: string): string {
    const clean: string = url.split('#')[0].split('?')[0];
    const idx: number = clean.lastIndexOf('/');
    let name: string = idx >= 0 ? clean.substring(idx + 1) : clean;
    name = this.decodeUrlPart(name);
    if (name === '') {
      name = 'download.bin';
    }
    return name;
  }

  /**
   * README / 应用内网页中点击链接：
   * - 下载链接：直接弹出下载选线面板，用所选代理线路下载；当前仓库的 Release 资源会复用已有的大小与 SHA-256 信息，支持断点续传和校验；
   * - 普通链接：在软件内网页打开，不再跳到系统浏览器；在软件内网页里继续点下载链接同样会走代理下载。
   */
  private handleReadmeLink(rawUrl: string): void {
    const url: string = rawUrl.trim();
    if (url === '') {
      return;
    }
    if (url.startsWith('mailto:') || url.startsWith('tel:')) {
      this.openUrl(url);
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return;
    }
    if (!this.isDownloadLink(url)) {
      this.inAppUrl = url;
      this.inAppVisible = true;
      return;
    }
    let repoFull: string = this.detailRepo.fullName;
    let tag: string = '链接下载';
    let name: string = this.fileNameFromUrl(url);
    let size: number = 0;
    let digest: string = '';
    let downloadUrl: string = url;
    const clean: string = url.split('#')[0].split('?')[0];
    const m: RegExpMatchArray | null = clean.match(/^https?:\/\/github\.com\/([^\/]+)\/([^\/]+)\/releases\/download\/([^\/]+)\/(.+)$/i);
    if (m !== null) {
      const owner: string = this.decodeUrlPart(m[1]);
      const repo: string = this.decodeUrlPart(m[2]);
      const tagDec: string = this.decodeUrlPart(m[3]);
      const fileName: string = this.decodeUrlPart(m[4].substring(m[4].lastIndexOf('/') + 1));
      repoFull = owner + '/' + repo;
      tag = tagDec;
      name = fileName;
      // 当前详情页已经加载过该仓库的 Release 列表时，复用资源大小与 SHA-256 摘要
      if (this.detailRepo.ownerLogin === owner && this.detailRepo.name === repo) {
        for (let i = 0; i < this.detailReleases.length; i++) {
          const r: Release = this.detailReleases[i];
          if (r.tag !== tagDec) {
            continue;
          }
          for (let j = 0; j < r.assets.length; j++) {
            const a: Asset = r.assets[j];
            if (a.name === fileName) {
              size = a.size;
              digest = a.digest;
              downloadUrl = a.downloadUrl;
              break;
            }
          }
          break;
        }
      }
    }
    const asset: Asset = {
      name: name,
      size: size,
      digest: digest,
      downloadCount: 0,
      downloadUrl: downloadUrl
    };
    this.pendingRepo = repoFull;
    this.pendingTag = tag;
    this.pendingAsset = asset;
    this.pickerTaskId = '';
    this.pickerTitle = name;
    this.pickerTargetUrl = downloadUrl;
    this.pickerActionLabel = '下载';
    this.pickerVisible = true;
  }

  /** 点击「下载」：先打开选线面板（显示启动时测得的各线路延时/速度），选好线路再真正开始下载 */
  private handleDownload(asset: Asset, tag: string): void {
    this.pendingRepo = this.detailRepo.fullName;
    this.pendingTag = tag;
    this.pendingAsset = asset;
    this.pickerTaskId = '';
    this.pickerTitle = asset.name;
    this.pickerTargetUrl = asset.downloadUrl;
    this.pickerActionLabel = '下载';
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
    this.pickerTargetUrl = target.url;
    this.pickerActionLabel = '换用';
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
      // 直接跳到下载页看实时速度；侧滑/返回键会回到刚才的仓库详情页
      this.backToDetailOnBack = true;
      this.inAppVisible = false;
      this.detailVisible = false;
      this.tab = 1;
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
          if (this.detailVisible || this.pickerVisible || this.loginVisible || this.privacyVisible || this.docVisible) {
            return;
          }
          this.backToDetailOnBack = false;
          this.tab = index;
          if (index === 3) {
            this.myRefreshTick++;
          }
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
          githubToken: this.ghToken,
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
          githubLogin: this.githubLogin,
          githubName: this.githubName,
          mirrorFeedCount: this.mirrorFeedCount,
          mirrorFeedUpdated: this.mirrorFeedUpdated,
          mirrorFeedRefreshing: this.mirrorFeedRefreshing,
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
          },
          onGithubLogin: () => {
            this.openLogin('');
          },
          onGithubLogout: () => {
            this.logoutGithub();
          },
          onRefreshMirrors: () => {
            this.refreshMirrorsOnline();
          },
          onOpenPrivacy: () => {
            this.openDoc('privacy', '隐私政策');
          },
          onOpenLicenses: () => {
            this.openDoc('licenses', '开源许可');
          },
          onWithdrawConsent: () => {
            this.withdrawConsent();
          },
          onClearData: () => {
            this.clearLocalData();
          }
        })
          .width('100%')
          .height('100%')
          .visibility(this.tab === 2 ? Visibility.Visible : Visibility.None)
          .enabled(this.tab === 2)

        MyView({
          githubToken: this.ghToken,
          githubLogin: this.githubLogin,
          githubName: this.githubName,
          githubAvatar: this.githubAvatar,
          refreshTick: this.myRefreshTick,
          onOpen: (repo: Repo) => {
            this.openDetail(repo);
          },
          onLogin: () => {
            this.openLogin('');
          },
          onLogout: () => {
            this.logoutGithub();
          },
          onToast: (msg: string) => {
            this.toast(msg);
          }
        })
          .width('100%')
          .height('100%')
          .visibility(this.tab === 3 ? Visibility.Visible : Visibility.None)
          .enabled(this.tab === 3)
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
    // 详情页/选线面板/隐私提示/文档页打开时，禁用底层主界面，防止点击穿透到主界面标签栏
    .enabled(!this.detailVisible && !this.pickerVisible && !this.loginVisible && !this.privacyVisible && !this.docVisible)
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
          githubLogin: this.githubLogin,
          starred: this.detailStarred,
          watching: this.detailWatching,
          forked: this.detailForked,
          actionBusy: this.detailActionBusy,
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
          },
          onReadmeLink: (url: string) => {
            this.handleReadmeLink(url);
          },
          onStar: () => {
            this.toggleStar();
          },
          onFork: () => {
            this.toggleFork();
          },
          onWatch: () => {
            this.toggleWatch();
          }
        })
          .width('100%')
          .height('100%')
          .enabled(!this.pickerVisible && !this.loginVisible && !this.inAppVisible)
      }

      if (this.inAppVisible) {
        InAppBrowserView({
          url: this.inAppUrl,
          onClose: () => {
            this.inAppVisible = false;
          },
          onOpenExternal: (url: string) => {
            this.openUrl(url);
          },
          onDownloadLink: (url: string) => {
            this.handleReadmeLink(url);
          }
        })
          .width('100%')
          .height('100%')
          .enabled(!this.pickerVisible && !this.loginVisible)
      }

      if (this.pickerVisible) {
        DownloadPicker({
          title: this.pickerTitle,
          settings: this.settings,
          health: this.health,
          testing: this.testing,
          actionLabel: this.pickerActionLabel,
          assetUrl: this.pickerTargetUrl,
          onConfirm: (selection: string) => {
            this.onPickerConfirm(selection);
          },
          onClose: () => {
            this.pickerVisible = false;
          },
          onTest: () => {
            this.runSpeedTest(true);
          },
          onHealthResult: (h: MirrorHealth) => {
            this.applyPickerHealth(h);
          }
        })
          .width('100%')
          .height('100%')
      }

      if (this.loginVisible) {
        GitHubLoginPanel({
          authBusy: this.loginBusy,
          errorMsg: this.loginError,
          onToken: (token: string) => {
            this.submitLogin(token);
          },
          onClose: () => {
            if (!this.loginBusy) {
              this.loginVisible = false;
              this.pendingAction = '';
            }
          },
          onOpenUrl: (url: string) => {
            this.openUrl(url);
          }
        })
          .width('100%')
          .height('100%')
      }

      if (this.privacyVisible) {
        PrivacyDialog({
          onAgree: () => {
            this.onPrivacyAgree();
          },
          onDisagree: () => {
            this.onPrivacyDisagree();
          },
          onOpenPolicy: () => {
            this.openDoc('privacy', '隐私政策');
          }
        })
          .width('100%')
          .height('100%')
      }

      if (this.docVisible) {
        DocView({
          kind: this.docKind,
          title: this.docTitle,
          onClose: () => {
            this.docVisible = false;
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