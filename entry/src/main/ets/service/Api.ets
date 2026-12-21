import { Http, HttpTextResult } from './Http';
import { util } from '@kit.ArkTS';
import { GitHub } from './GitHub';
import {
  BACKEND_BASE,
  RawFeedResponse,
  RawReadme,
  RawRelease,
  RawRepo,
  RawSearchResponse,
  Release,
  Repo,
  SearchPage,
  toRelease,
  toRepo
} from '../model/Models';

/**
 * Komi Store 开源后端（只读接口，无需登录）：
 * https://api.github-store.org/v1
 */
interface SearchOutcome {
  src: string;
  ok: boolean;
  page: SearchPage | null;
  err: string;
}

export class Api {
  /** GitHub 官方接口等待上限：超过后先用已经并发完成的后端结果，避免网络慢时卡 25 秒 */
  private static readonly OFFICIAL_WAIT_MS: number = 2200;

  private static wrapSearch(src: string, task: Promise<SearchPage>): Promise<SearchOutcome> {
    return task.then((page: SearchPage): SearchOutcome => {
      return { src: src, ok: true, page: page, err: '' };
    }, (e: Error): SearchOutcome => {
      const msg: string = e === undefined || e === null || e.message === undefined ? '搜索失败' : e.message;
      return { src: src, ok: false, page: null, err: msg };
    });
  }

  private static waitOutcome(ms: number): Promise<SearchOutcome> {
    return new Promise<SearchOutcome>((resolve: (o: SearchOutcome) => void) => {
      setTimeout(() => {
        resolve({ src: 'timeout', ok: false, page: null, err: '' });
      }, ms);
    });
  }

  private static async searchBackend(query: string, sort: string, limit: number, offset: number): Promise<SearchPage> {
    const path: string = '/search?q=' + encodeURIComponent(query) + '&sort=' + sort +
      '&limit=' + limit.toString() + '&offset=' + offset.toString();
    const body: string = await Api.getJson(path, 25000);
    const data: RawSearchResponse = JSON.parse(body) as RawSearchResponse;
    const out: Repo[] = [];
    if (data.items !== undefined && data.items !== null) {
      for (let i = 0; i < data.items.length; i++) {
        out.push(toRepo(data.items[i] as RawRepo));
      }
    }
    let total: number = 0;
    if (data.totalHits !== undefined && data.totalHits !== null && data.totalHits > out.length) {
      total = data.totalHits;
    }
    return { items: out, total: total, source: 'komi' };
  }

  private static async getJson(path: string, timeoutMs: number): Promise<string> {
    const res: HttpTextResult = await Http.getText(BACKEND_BASE + path, timeoutMs);
    if (res.status === 429) {
      throw new Error('请求太频繁，请稍等片刻再试');
    }
    if (res.status < 200 || res.status >= 300) {
      throw new Error('服务返回错误（HTTP ' + res.status.toString() + '）');
    }
    return res.body;
  }

  /**
   * 搜索仓库。优先使用 GitHub 官方搜索接口（结果全、带总数），
   * 遇到限流/网络异常，或「最新发布」排序时回退到 Komi 开源后端。
   * sort 可选：relevance / stars / recent / releases / updated
   */
  static async search(query: string, sort: string, limit: number, offset: number,
    token: string): Promise<SearchPage> {
    const page: number = Math.floor(offset / limit) + 1;
    if (sort === 'releases') {
      return Api.searchBackend(query, sort, limit, offset);
    }
    // 同时发起 GitHub 官方搜索与 Komi 后端兜底：
    // - 官方在 2.2 秒内成功：优先使用官方结果（结果全、带总数）
    // - 官方慢或失败：直接使用已并发的后端结果，不再干等 25 秒超时
    // 两个 Promise 都包装为永不 reject 的 SearchOutcome，避免未处理异常
    const official: Promise<SearchOutcome> = Api.wrapSearch('github',
      GitHub.searchRepos(query, sort, limit, page, token));
    const backend: Promise<SearchOutcome> = Api.wrapSearch('komi',
      Api.searchBackend(query, sort, limit, offset));

    const first: SearchOutcome = await Promise.race([official, Api.waitOutcome(Api.OFFICIAL_WAIT_MS)]);
    if (first.src !== 'timeout') {
      if (first.ok && first.page !== null) {
        return first.page;
      }
      // 官方快速失败（限流/网络错误/搜索语法错误）时使用后端兜底
      const b: SearchOutcome = await backend;
      if (b.ok && b.page !== null) {
        return b.page;
      }
      throw new Error(first.err !== '' ? first.err : (b.err !== '' ? b.err : '搜索失败'));
    }

    // 官方超过 2.2 秒仍未返回：谁先完成且成功就用谁；若先完成的是失败，再等另一个
    const second: SearchOutcome = await Promise.race([official, backend]);
    if (second.ok && second.page !== null) {
      return second.page;
    }
    const other: SearchOutcome = await (second.src === 'github' ? backend : official);
    if (other.ok && other.page !== null) {
      return other.page;
    }
    throw new Error(second.err !== '' ? second.err : (other.err !== '' ? other.err : '搜索失败'));
  }

  /** 编辑推荐信息流（page 从 1 开始） */
  static async feed(page: number, limit: number): Promise<Repo[]> {
    const path: string = '/feed?page=' + page.toString() + '&limit=' + limit.toString();
    const body: string = await Api.getJson(path, 30000);
    const data: RawFeedResponse = JSON.parse(body) as RawFeedResponse;
    const out: Repo[] = [];
    if (data.items !== undefined && data.items !== null) {
      for (let i = 0; i < data.items.length; i++) {
        out.push(toRepo(data.items[i] as RawRepo));
      }
    }
    return out;
  }

  /** 某个仓库的全部 Release（含资源列表与 SHA-256 摘要） */
  static async getReleases(owner: string, name: string): Promise<Release[]> {
    const path: string = '/releases/' + encodeURIComponent(owner) + '/' + encodeURIComponent(name) + '?page=1&per_page=50';
    const body: string = await Api.getJson(path, 25000);
    const raw: RawRelease[] = JSON.parse(body) as RawRelease[];
    const out: Release[] = [];
    if (raw !== undefined && raw !== null) {
      for (let i = 0; i < raw.length; i++) {
        const r: RawRelease = raw[i];
        if (r.draft === true) {
          continue;
        }
        out.push(toRelease(r));
      }
    }
    return out;
  }

  /** 仓库 README 文本（后端返回 base64） */
  static async getReadme(owner: string, name: string): Promise<string> {
    try {
      const path: string = '/readme/' + encodeURIComponent(owner) + '/' + encodeURIComponent(name);
      const body: string = await Api.getJson(path, 20000);
      const data: RawReadme = JSON.parse(body) as RawReadme;
      const content: string = data.content === undefined || data.content === null ? '' : data.content;
      if (content === '') {
        return '';
      }
      const clean: string = content.replace(/\s/g, '');
      const helper: util.Base64Helper = new util.Base64Helper();
      const bytes: Uint8Array = helper.decodeSync(clean);
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      return decoder.decodeWithStream(bytes, { stream: false });
    } catch (e) {
      return '';
    }
  }
}