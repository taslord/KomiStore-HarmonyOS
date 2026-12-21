import {
  COLOR_ACCENT,
  COLOR_BAD,
  COLOR_CARD,
  COLOR_CARD_LIGHT,
  COLOR_OK,
  COLOR_TEXT,
  COLOR_TEXT_DIM,
  Repo
} from '../model/Models';
import { GitHub } from '../service/GitHub';
import { RepoCard } from './RepoCard';

/**
 * 底栏「我的」页面：
 * - 未登录：提供 GitHub 网页登录入口（OAuth Device Flow）；
 * - 已登录：展示当前账号，以及自己 Star 过、Fork 过的仓库列表，可点进仓库详情。
 */
@Component
export struct MyView {
  @Prop @Watch('onAuthChanged') githubToken: string = '';
  @Prop @Watch('onAuthChanged') githubLogin: string = '';
  @Prop githubName: string = '';
  @Prop githubAvatar: string = '';
  @Prop @Watch('onTickChanged') refreshTick: number = 0;
  onOpen: (repo: Repo) => void = () => {
  };
  onLogin: () => void = () => {
  };
  onLogout: () => void = () => {
  };
  onToast: (msg: string) => void = () => {
  };

  /** 0 = Star 的仓库，1 = Fork 的仓库 */
  @State subTab: number = 0;
  @State starred: Repo[] = [];
  @State forks: Repo[] = [];
  @State loadingStar: boolean = false;
  @State loadingFork: boolean = false;
  @State errorStar: string = '';
  @State errorFork: string = '';
  @State starHasMore: boolean = false;
  @State avatarOk: boolean = true;

  private loadedStar: boolean = false;
  private loadedFork: boolean = false;
  private starPage: number = 1;

  aboutToAppear(): void {
    if (this.githubToken !== '') {
      this.reloadAll();
    }
  }

  onAuthChanged(): void {
    this.avatarOk = true;
    this.subTab = 0;
    this.starred = [];
    this.forks = [];
    this.errorStar = '';
    this.errorFork = '';
    this.starHasMore = false;
    this.loadedStar = false;
    this.loadedFork = false;
    this.starPage = 1;
    this.loadingStar = false;
    this.loadingFork = false;
    if (this.githubToken !== '') {
      this.reloadAll();
    }
  }

  onTickChanged(): void {
    if (this.githubToken !== '' && !this.loadingStar && !this.loadingFork) {
      this.reloadAll();
    }
  }

  private reloadAll(): void {
    this.loadStarred(true);
    this.loadForks(true);
  }

  private authErrorText(e: Object): string {
    const err = e as Error;
    return err.message === undefined ? '加载失败，请稍后重试' : err.message;
  }

  private handleAuthInvalid(msg: string): boolean {
    if (msg.indexOf('登录已失效') >= 0) {
      this.onToast('GitHub 登录已失效，请重新登录');
      this.onLogout();
      return true;
    }
    return false;
  }

  private async loadStarred(reset: boolean): Promise<void> {
    if (this.githubToken === '' || this.loadingStar) {
      return;
    }
    this.loadingStar = true;
    this.errorStar = '';
    const page: number = reset ? 1 : this.starPage;
    try {
      const items: Repo[] = await GitHub.getMyStarred(this.githubToken, page);
      if (this.githubToken === '') {
        this.loadingStar = false;
        return;
      }
      if (reset) {
        this.starred = items;
        this.starPage = 2;
      } else {
        this.starred = this.starred.concat(items);
        this.starPage = page + 1;
      }
      this.starHasMore = items.length >= 30;
      this.loadedStar = true;
    } catch (e) {
      const msg: string = this.authErrorText(e);
      if (this.handleAuthInvalid(msg)) {
        this.loadingStar = false;
        return;
      }
      if (reset || this.starred.length === 0) {
        this.errorStar = msg;
      } else {
        this.onToast(msg);
      }
    }
    this.loadingStar = false;
  }

  private async loadForks(reset: boolean): Promise<void> {
    if (this.githubToken === '' || this.loadingFork) {
      return;
    }
    this.loadingFork = true;
    this.errorFork = '';
    try {
      const items: Repo[] = await GitHub.getMyForks(this.githubToken);
      if (this.githubToken === '') {
        this.loadingFork = false;
        return;
      }
      this.forks = items;
      this.loadedFork = true;
    } catch (e) {
      const msg: string = this.authErrorText(e);
      if (this.handleAuthInvalid(msg)) {
        this.loadingFork = false;
        return;
      }
      this.errorFork = msg;
    }
    this.loadingFork = false;
  }

  private refreshCurrent(): void {
    if (this.githubToken === '') {
      return;
    }
    this.loadStarred(true);
    this.loadForks(true);
  }

  private switchSubTab(idx: number): void {
    this.subTab = idx;
    if (idx === 0 && !this.loadedStar && !this.loadingStar && this.githubToken !== '') {
      this.loadStarred(true);
    }
    if (idx === 1 && !this.loadedFork && !this.loadingFork && this.githubToken !== '') {
      this.loadForks(true);
    }
  }

  @Builder
  NotLoggedIn() {
    Column() {
      Column() {
        Stack() {
          Text('GH')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
        }
        .width(64)
        .height(64)
        .borderRadius(32)
        .backgroundColor('#24292F')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .margin({ top: 8 })

      Text('登录 GitHub')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(COLOR_TEXT)
        .width('100%')
        .textAlign(TextAlign.Center)
        .margin({ top: 14 })

      Text('使用 GitHub 网页授权登录，不需要手动创建或粘贴 Token。登录后可以查看你 Star 和 Fork 的仓库，并在仓库详情页使用 Star / Fork / Watch。')
        .fontSize(13)
        .fontColor(COLOR_TEXT_DIM)
        .width('100%')
        .lineHeight(20)
        .textAlign(TextAlign.Center)
        .margin({ top: 8 })

      Button('GitHub 网页登录')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor('#0B1F2A')
        .backgroundColor(COLOR_ACCENT)
        .height(44)
        .borderRadius(22)
        .width('100%')
        .margin({ top: 18 })
        .onClick(() => {
          this.onLogin();
        })

      Column() {
        Text('· 查看「Star 的仓库」与「Fork 的仓库」')
          .fontSize(12)
          .fontColor(COLOR_TEXT_DIM)
          .width('100%')
        Text('· 在仓库详情页点 Star、Fork、Watch')
          .fontSize(12)
          .fontColor(COLOR_TEXT_DIM)
          .width('100%')
          .margin({ top: 4 })
        Text('· 登录后搜索接口限额更高')
          .fontSize(12)
          .fontColor(COLOR_TEXT_DIM)
          .width('100%')
          .margin({ top: 4 })
      }
      .width('100%')
      .padding(14)
      .backgroundColor(COLOR_CARD_LIGHT)
      .borderRadius(14)
      .margin({ top: 16 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(20)
    .backgroundColor(COLOR_CARD)
    .borderRadius(20)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  UserHeader() {
    Column() {
      Row() {
        Stack() {
          Text(this.githubLogin.length > 0 ? this.githubLogin.substring(0, 1).toUpperCase() : '?')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
          if (this.avatarOk && this.githubAvatar !== '') {
            Image(this.githubAvatar)
              .width(48)
              .height(48)
              .borderRadius(24)
              .objectFit(ImageFit.Cover)
              .onError(() => {
                this.avatarOk = false;
              })
          }
        }
        .width(48)
        .height(48)
        .borderRadius(24)
        .backgroundColor('#2F6F8F')

        Column() {
          Text('@' + this.githubLogin)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(COLOR_TEXT)
            .width('100%')
          Text(this.githubName !== '' ? this.githubName : '已通过 GitHub 网页登录')
            .fontSize(12)
            .fontColor(COLOR_OK)
            .width('100%')
            .margin({ top: 3 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: 12 })

        Button('退出')
          .fontSize(12)
          .fontColor(COLOR_TEXT_DIM)
          .backgroundColor(COLOR_CARD_LIGHT)
          .height(32)
          .borderRadius(16)
          .padding({ left: 14, right: 14 })
          .onClick(() => {
            this.onLogout();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text('在仓库详情页点 Star / Fork 后，会实时出现在下方列表。')
          .fontSize(11)
          .fontColor(COLOR_TEXT_DIM)
          .layoutWeight(1)
          .lineHeight(16)
        Text('刷新')
          .fontSize(12)
          .fontColor(COLOR_ACCENT)
          .padding({ left: 10, top: 4, bottom: 4 })
          .onClick(() => {
            this.refreshCurrent();
          })
      }
      .width('100%')
      .margin({ top: 12 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(18)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  StarList() {
    if (this.loadingStar && this.starred.length === 0) {
      Column() {
        LoadingProgress()
          .width(28)
          .height(28)
          .color(COLOR_ACCENT)
        Text('正在加载 Star 的仓库…')
          .fontSize(12)
          .fontColor(COLOR_TEXT_DIM)
          .margin({ top: 8 })
      }
      .width('100%')
      .padding({ top: 26, bottom: 26 })
    } else if (this.errorStar !== '') {
      Column() {
        Text(this.errorStar)
          .fontSize(13)
          .fontColor(COLOR_BAD)
          .textAlign(TextAlign.Center)
        Button('重试')
          .fontSize(13)
          .fontColor('#0B1F2A')
          .backgroundColor(COLOR_ACCENT)
          .height(34)
          .borderRadius(17)
          .padding({ left: 20, right: 20 })
          .margin({ top: 10 })
          .onClick(() => {
            this.loadStarred(true);
          })
      }
      .width('100%')
      .padding(18)
      .backgroundColor(COLOR_CARD)
      .borderRadius(16)
    } else if (this.starred.length === 0) {
      Text('你还没有 Star 过仓库。去搜索页找到喜欢的仓库，在详情页点一下 ☆ Star 就会出现在这里。')
        .fontSize(13)
        .fontColor(COLOR_TEXT_DIM)
        .width('100%')
        .lineHeight(20)
        .padding(16)
        .backgroundColor(COLOR_CARD)
        .borderRadius(16)
    } else {
      ForEach(this.starred, (repo: Repo) => {
        Column() {
          RepoCard({
            repo: repo,
            onOpen: (r: Repo) => {
              this.onOpen(r);
            }
          })
        }
        .width('100%')
        .margin({ bottom: 12 })
      }, (repo: Repo) => 'star_' + repo.fullName + '_' + repo.updatedAt)

      if (this.starHasMore) {
        Button(this.loadingStar ? '正在加载…' : '加载更多 Star 仓库')
          .fontSize(13)
          .fontColor(COLOR_ACCENT)
          .backgroundColor(COLOR_CARD_LIGHT)
          .height(40)
          .borderRadius(20)
          .width('100%')
          .enabled(!this.loadingStar)
          .onClick(() => {
            this.loadStarred(false);
          })
      }
    }
  }

  @Builder
  ForkList() {
    if (this.loadingFork && this.forks.length === 0) {
      Column() {
        LoadingProgress()
          .width(28)
          .height(28)
          .color(COLOR_ACCENT)
        Text('正在加载 Fork 的仓库…')
          .fontSize(12)
          .fontColor(COLOR_TEXT_DIM)
          .margin({ top: 8 })
      }
      .width('100%')
      .padding({ top: 26, bottom: 26 })
    } else if (this.errorFork !== '') {
      Column() {
        Text(this.errorFork)
          .fontSize(13)
          .fontColor(COLOR_BAD)
          .textAlign(TextAlign.Center)
        Button('重试')
          .fontSize(13)
          .fontColor('#0B1F2A')
          .backgroundColor(COLOR_ACCENT)
          .height(34)
          .borderRadius(17)
          .padding({ left: 20, right: 20 })
          .margin({ top: 10 })
          .onClick(() => {
            this.loadForks(true);
          })
      }
      .width('100%')
      .padding(18)
      .backgroundColor(COLOR_CARD)
      .borderRadius(16)
    } else if (this.forks.length === 0) {
      Text('你还没有 Fork 过仓库。在仓库详情页点一下 ⑂ Fork，就能把仓库复刻到你的 GitHub 账号，并显示在这里。')
        .fontSize(13)
        .fontColor(COLOR_TEXT_DIM)
        .width('100%')
        .lineHeight(20)
        .padding(16)
        .backgroundColor(COLOR_CARD)
        .borderRadius(16)
    } else {
      ForEach(this.forks, (repo: Repo) => {
        Column() {
          RepoCard({
            repo: repo,
            onOpen: (r: Repo) => {
              this.onOpen(r);
            }
          })
        }
        .width('100%')
        .margin({ bottom: 12 })
      }, (repo: Repo) => 'fork_' + repo.fullName + '_' + repo.updatedAt)
    }
  }

  build() {
    Scroll() {
      Column() {
        Row() {
          Text('我的')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(COLOR_TEXT)
            .layoutWeight(1)
          if (this.githubLogin !== '') {
            Text(this.loadingStar || this.loadingFork ? '同步中…' : 'GitHub 已登录')
              .fontSize(12)
              .fontColor(this.loadingStar || this.loadingFork ? COLOR_TEXT_DIM : COLOR_OK)
          }
        }
        .width('100%')
        .padding({ top: 10, bottom: 10 })
        .alignItems(VerticalAlign.Center)

        if (this.githubToken === '') {
          this.NotLoggedIn()
        } else {
          this.UserHeader()

          Row() {
            Text('Star 的仓库' + (this.starred.length > 0 ? ' ' + this.starred.length.toString() : ''))
              .fontSize(14)
              .fontWeight(this.subTab === 0 ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.subTab === 0 ? '#0B1F2A' : COLOR_TEXT_DIM)
              .backgroundColor(this.subTab === 0 ? COLOR_ACCENT : COLOR_CARD)
              .textAlign(TextAlign.Center)
              .height(38)
              .borderRadius(19)
              .layoutWeight(1)
              .onClick(() => {
                this.switchSubTab(0);
              })
            Text('Fork 的仓库' + (this.forks.length > 0 ? ' ' + this.forks.length.toString() : ''))
              .fontSize(14)
              .fontWeight(this.subTab === 1 ? FontWeight.Bold : FontWeight.Regular)
              .fontColor(this.subTab === 1 ? '#0B1F2A' : COLOR_TEXT_DIM)
              .backgroundColor(this.subTab === 1 ? COLOR_ACCENT : COLOR_CARD)
              .textAlign(TextAlign.Center)
              .height(38)
              .borderRadius(19)
              .layoutWeight(1)
              .margin({ left: 8 })
              .onClick(() => {
                this.switchSubTab(1);
              })
          }
          .width('100%')
          .margin({ top: 14, bottom: 12 })

          if (this.subTab === 0) {
            this.StarList()
          } else {
            this.ForkList()
          }
        }

        Blank().height(24)
      }
      .width('100%')
      .padding({ left: 14, right: 14 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}