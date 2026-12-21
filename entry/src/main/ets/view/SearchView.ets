import { inputMethod } from '@kit.IMEKit';
import { Api } from '../service/Api';
import {
  COLOR_ACCENT,
  COLOR_BAD,
  COLOR_CARD,
  COLOR_CARD_LIGHT,
  COLOR_SURFACE,
  COLOR_TEXT,
  COLOR_TEXT_DIM,
  Repo,
  SearchPage,
  formatCount
} from '../model/Models';
import { RepoCard } from './RepoCard';

interface SortOption {
  key: string;
  label: string;
}

const SORT_OPTIONS: SortOption[] = [
  { key: 'relevance', label: '最佳匹配' },
  { key: 'stars', label: '最多星标' },
  { key: 'updated', label: '最近更新' },
  { key: 'releases', label: '最新发布' }
];

/** 搜索页：按关键词搜索 GitHub 仓库（经 Komi 开源后端） */
@Component
export struct SearchView {
  /** 登录 GitHub 后传入 Token，可提高官方搜索接口的请求限额 */
  @Prop githubToken: string = '';
  onOpen: (repo: Repo) => void = () => {
  };
  @State query: string = '';
  @State sort: string = 'relevance';
  @State results: Repo[] = [];
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State searched: boolean = false;
  @State endReached: boolean = false;
  @State totalShown: number = 0;
  @State totalCount: number = 0;
  @State source: string = '';
  private pageOffset: number = 0;

  /** 点击搜索后收起手机软键盘，避免键盘挡住搜索结果 */
  private hideKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (e) {
      // 忽略失焦异常
    }
    try {
      inputMethod.getController().stopInputSession().catch(() => {
        // 忽略收起键盘异常
      });
    } catch (e) {
      // 忽略输入法控制器异常
    }
  }

  private async doSearch(reset: boolean): Promise<void> {
    const q: string = this.query.trim();
    if (q === '') {
      this.errorMsg = '请输入搜索关键词';
      return;
    }
    if (this.loading) {
      return;
    }
    this.loading = true;
    if (reset) {
      this.pageOffset = 0;
      this.errorMsg = '';
      this.endReached = false;
      this.totalCount = 0;
      this.source = '';
    }
    try {
      const page: SearchPage = await Api.search(q, this.sort, 20, this.pageOffset, this.githubToken);
      const list: Repo[] = page.items;
      let mergedCount: number = list.length;
      if (reset) {
        this.results = list;
        this.source = page.source;
        this.totalCount = page.source === 'github' ? page.total : 0;
      } else {
        const merged: Repo[] = this.results.slice();
        for (let i = 0; i < list.length; i++) {
          merged.push(list[i]);
        }
        this.results = merged;
        mergedCount = merged.length;
        if (this.source === 'github' && page.total > this.totalCount) {
          this.totalCount = page.total;
        }
      }
      this.pageOffset = this.pageOffset + list.length;
      this.totalShown = this.pageOffset;
      const hitPageLimit: boolean = this.totalCount > 0 && mergedCount >= this.totalCount;
      const hitApiCap: boolean = mergedCount >= 1000;
      this.endReached = list.length < 20 || hitPageLimit || hitApiCap;
      this.searched = true;
      this.errorMsg = '';
    } catch (e) {
      const err = e as Error;
      this.errorMsg = err.message === undefined ? '搜索失败' : err.message;
    }
    this.loading = false;
  }

  private resultSummary(): string {
    if (this.totalCount > this.results.length) {
      return 'GitHub 共找到 ' + formatCount(this.totalCount) + ' 个仓库，已加载 ' + this.results.length.toString() + ' 个';
    }
    if (this.source === 'github' && this.totalCount > 0) {
      return 'GitHub 共找到 ' + formatCount(this.totalCount) + ' 个仓库，已全部加载';
    }
    return '共加载 ' + this.results.length.toString() + ' 个仓库';
  }

  build() {
    Column() {
      Text('搜索')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(COLOR_TEXT)
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 8 })

      Row() {
        Stack({ alignContent: Alignment.End }) {
          TextInput({ placeholder: '输入关键词搜索 GitHub 仓库', text: this.query })
            .id('searchInput')
            .placeholderColor(COLOR_TEXT_DIM)
            .fontColor(COLOR_TEXT)
            .fontSize(15)
            .backgroundColor(COLOR_CARD)
            .height(44)
            .width('100%')
            .borderRadius(14)
            .padding({ left: 14, right: this.query !== '' ? 40 : 14 })
            .enterKeyType(EnterKeyType.Search)
            .onChange((value: string) => {
              this.query = value;
            })
            .onSubmit((enterKey: EnterKeyType) => {
              this.hideKeyboard();
              this.doSearch(true);
            })
          if (this.query !== '') {
            Text('✕')
              .fontSize(15)
              .fontColor(COLOR_TEXT_DIM)
              .padding({ left: 10, right: 12, top: 8, bottom: 8 })
              .margin({ right: 2 })
              .onClick(() => {
                // 清空搜索框并立刻聚焦输入框，直接弹出手机键盘
                this.query = '';
                this.errorMsg = '';
                setTimeout(() => {
                  try {
                    focusControl.requestFocus('searchInput');
                  } catch (e) {
                    // 忽略聚焦异常
                  }
                }, 60);
              })
          }
        }
        .height(44)
        .layoutWeight(1)
        Button('搜索')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor('#0B1F2A')
          .backgroundColor(COLOR_ACCENT)
          .height(44)
          .borderRadius(14)
          .margin({ left: 8 })
          .onClick(() => {
            this.hideKeyboard();
            this.doSearch(true);
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      // 排序方式
      Scroll() {
        Row() {
          Text('排序')
            .fontSize(12)
            .fontColor(COLOR_TEXT_DIM)
            .margin({ right: 6 })
          ForEach(SORT_OPTIONS, (opt: SortOption) => {
            Text(opt.label)
              .fontSize(13)
              .fontColor(this.sort === opt.key ? '#0B1F2A' : COLOR_TEXT)
              .backgroundColor(this.sort === opt.key ? COLOR_ACCENT : COLOR_CARD)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(14)
              .margin({ right: 8 })
              .onClick(() => {
                if (this.sort !== opt.key) {
                  this.sort = opt.key;
                  if (this.query.trim() !== '') {
                    this.doSearch(true);
                  }
                }
              })
          }, (opt: SortOption) => opt.key)
        }
        .padding({ left: 16, right: 16, top: 10, bottom: 2 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      if (this.errorMsg !== '') {
        Text(this.errorMsg)
          .fontSize(13)
          .fontColor(COLOR_BAD)
          .width('100%')
          .padding({ left: 16, right: 16, top: 10 })
      }

      if (this.loading && this.results.length === 0) {
        Column() {
          LoadingProgress()
            .width(40)
            .height(40)
            .color(COLOR_ACCENT)
          Text('正在搜索…')
            .fontSize(13)
            .fontColor(COLOR_TEXT_DIM)
            .margin({ top: 8 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.searched && !this.loading && this.results.length === 0 && this.errorMsg === '') {
        Column() {
          Text('没有找到相关仓库')
            .fontSize(15)
            .fontColor(COLOR_TEXT_DIM)
          Text('换个关键词试试')
            .fontSize(12)
            .fontColor(COLOR_TEXT_DIM)
            .margin({ top: 6 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.results.length > 0) {
        Text(this.resultSummary())
          .fontSize(12)
          .fontColor(COLOR_TEXT_DIM)
          .width('100%')
          .padding({ left: 18, right: 16, top: 8, bottom: 2 })

        List({ space: 12 }) {
          ForEach(this.results, (item: Repo, index: number) => {
            ListItem() {
              RepoCard({
                repo: item,
                onOpen: (r: Repo) => {
                  this.onOpen(r);
                }
              })
            }
          }, (item: Repo, index: number) => item.fullName + '_' + index.toString())

          ListItem() {
            Column() {
              if (this.loading) {
                LoadingProgress()
                  .width(20)
                  .height(20)
                  .color(COLOR_ACCENT)
              } else if (!this.endReached) {
                Button('加载更多')
                  .fontSize(13)
                  .fontColor(COLOR_ACCENT)
                  .backgroundColor(COLOR_CARD_LIGHT)
                  .height(36)
                  .borderRadius(18)
                  .onClick(() => {
                    this.doSearch(false);
                  })
              } else {
                Text('— 没有更多结果了 —')
                  .fontSize(12)
                  .fontColor(COLOR_TEXT_DIM)
              }
            }
            .width('100%')
            .height(50)
            .justifyContent(FlexAlign.Center)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 12, right: 12, top: 8, bottom: 4 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onReachEnd(() => {
          if (!this.endReached && !this.loading && this.results.length > 0) {
            this.doSearch(false);
          }
        })
      } else {
        Blank().layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COLOR_SURFACE)
  }
}