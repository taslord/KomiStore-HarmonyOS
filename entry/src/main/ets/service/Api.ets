import { Http, HttpTextResult } from './Http';
import { util } from '@kit.ArkTS';
import {
  BACKEND_BASE,
  RawFeedResponse,
  RawReadme,
  RawRelease,
  RawRepo,
  RawSearchResponse,
  Release,
  Repo,
  toRelease,
  toRepo
} from '../model/Models';

/**
 * Komi Store 开源后端（只读接口，无需登录）：
 * https://api.github-store.org/v1
 */
export class Api {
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

  /** 搜索仓库。sort 可选：relevance / stars / recent / releases / updated */
  static async search(query: string, sort: string, limit: number, offset: number): Promise<Repo[]> {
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
    return out;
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