import { http } from '@kit.NetworkKit';
import { Http, HttpTextResult } from './Http';
import {
  DeviceCodeInfo,
  DevicePollResult,
  ForkResult,
  GitHubUser,
  RawReadme,
  RawRelease,
  Release,
  Repo,
  SearchPage,
  ViewerState,
  asNumber,
  asString,
  toRelease
} from '../model/Models';

const API_BASE: string = 'https://api.github.com';
const OAUTH_DEVICE_CODE_URL: string = 'https://github.com/login/device/code';
const OAUTH_ACCESS_TOKEN_URL: string = 'https://github.com/login/oauth/access_token';
const API_VERSION: string = '2022-11-28';
const UA: string = 'KomiStore-Harmony/1.0';
/** Komi Store 自己的 GitHub OAuth App（已启用 Device Flow，无 client secret） */
export const GITHUB_OAUTH_CLIENT_ID: string = 'Ov23liCs216IH9IfZbNM';
export const GITHUB_OAUTH_SCOPES: string = 'repo read:user';

interface GhOwner {
  login?: string | null;
  avatar_url?: string | null;
}

interface GhLicense {
  spdx_id?: string | null;
  name?: string | null;
}

interface GhRepo {
  id?: number;
  name?: string | null;
  full_name?: string | null;
  owner?: GhOwner | null;
  description?: string | null;
  html_url?: string | null;
  default_branch?: string | null;
  stargazers_count?: number;
  forks_count?: number;
  open_issues_count?: number;
  language?: string | null;
  license?: GhLicense | null;
  topics?: string[];
  pushed_at?: string | null;
  updated_at?: string | null;
  fork?: boolean;
  parent?: GhRepo | null;
}

interface GhSearchResponse {
  total_count?: number;
  incomplete_results?: boolean;
  items?: GhRepo[];
}

interface GhUserResponse {
  login?: string;
  name?: string | null;
  avatar_url?: string | null;
}

interface GhSubscription {
  subscribed?: boolean;
  ignored?: boolean;
}

interface GhMessage {
  message?: string;
}

interface GhDeviceCodeResp {
  device_code?: string;
  user_code?: string;
  verification_uri?: string;
  expires_in?: number;
  interval?: number;
  error?: string;
  error_description?: string;
}

interface GhAccessTokenResp {
  access_token?: string;
  token_type?: string;
  scope?: string;
  error?: string;
  error_description?: string;
  interval?: number;
}

function ghNonNull(v: string | null | undefined): string {
  if (v === null || v === undefined) {
    return '';
  }
  return v;
}

/**
 * GitHub 官方 REST API 封装（仅使用系统 Network Kit）
 * - 仓库搜索：/search/repositories
 * - 账号：/user
 * - Star：/user/starred/{owner}/{repo}
 * - Watch 订阅：/repos/{owner}/{repo}/subscription
 * - Fork：/repos/{owner}/{repo}/forks
 */
export class GitHub {
  private static headers(token: string): Record<string, string> {
    const h: Record<string, string> = {
      'Accept': 'application/vnd.github+json',
      'User-Agent': UA,
      'X-GitHub-Api-Version': API_VERSION
    };
    if (token !== '') {
      h['Authorization'] = 'Bearer ' + token;
    }
    return h;
  }

  private static parseServerMessage(body: string): string {
    if (body === '') {
      return '';
    }
    try {
      const m: GhMessage = JSON.parse(body) as GhMessage;
      return asString(m.message);
    } catch (e) {
      return '';
    }
  }

  private static friendlyError(status: number, body: string): string {
    const serverMsg: string = GitHub.parseServerMessage(body);
    if (status === 401) {
      return '登录已失效，请重新登录 GitHub';
    }
    if (status === 403) {
      if (serverMsg !== '' && serverMsg.toLowerCase().indexOf('rate limit') >= 0) {
        return 'GitHub 请求过于频繁，请稍后再试，或登录 GitHub 提高限额';
      }
      return '没有权限执行该操作，请确认登录 Token 具备 repo 权限';
    }
    if (status === 404) {
      return '仓库不存在或无权访问';
    }
    if (status === 422) {
      return serverMsg !== '' ? '操作失败：' + serverMsg : '操作失败，请求参数有误';
    }
    if (status === 429) {
      return 'GitHub 请求过于频繁，请稍后再试';
    }
    if (serverMsg !== '') {
      return 'GitHub 返回错误（HTTP ' + status.toString() + '）：' + serverMsg;
    }
    return 'GitHub 返回错误（HTTP ' + status.toString() + '）';
  }

  private static async request(method: http.RequestMethod, path: string, token: string,
    body: string, timeoutMs: number): Promise<HttpTextResult> {
    const fullUrl: string = path.startsWith('http') ? path : API_BASE + path;
    return Http.request(method, fullUrl, GitHub.headers(token), body, timeoutMs);
  }

  /** 把 GitHub 搜索接口返回的仓库转成应用内部 Repo */
  static fromGhRepo(raw: GhRepo): Repo {
    const ownerLogin: string = raw.owner !== undefined && raw.owner !== null && raw.owner.login !== undefined
      && raw.owner.login !== null ? raw.owner.login : '';
    let licenseName: string = '';
    if (raw.license !== undefined && raw.license !== null) {
      licenseName = ghNonNull(raw.license.spdx_id);
      if (licenseName === '') {
        licenseName = ghNonNull(raw.license.name);
      }
    }
    const topics: string[] = raw.topics === undefined || raw.topics === null ? [] : raw.topics;
    let updatedAt: string = ghNonNull(raw.pushed_at);
    if (updatedAt === '') {
      updatedAt = ghNonNull(raw.updated_at);
    }
    return {
      id: asNumber(raw.id),
      name: ghNonNull(raw.name),
      fullName: ghNonNull(raw.full_name),
      ownerLogin: ownerLogin,
      description: ghNonNull(raw.description),
      htmlUrl: ghNonNull(raw.html_url),
      defaultBranch: ghNonNull(raw.default_branch),
      stars: asNumber(raw.stargazers_count),
      forks: asNumber(raw.forks_count),
      issues: asNumber(raw.open_issues_count),
      language: ghNonNull(raw.language),
      licenseName: licenseName,
      topics: topics,
      latestReleaseTag: '',
      latestReleaseDate: '',
      updatedAt: updatedAt,
      downloadCount: 0,
      hasAndroid: false,
      hasWindows: false,
      hasMacos: false,
      hasLinux: false
    };
  }

  /**
   * 用 GitHub 官方搜索接口搜索仓库，结果比第三方索引全得多。
   * sort: relevance（不传排序）/ stars / updated
   */
  static async searchRepos(query: string, sort: string, limit: number, page: number,
    token: string): Promise<SearchPage> {
    let url: string = API_BASE + '/search/repositories?q=' + encodeURIComponent(query) +
      '&per_page=' + limit.toString() + '&page=' + page.toString();
    if (sort === 'stars') {
      url += '&sort=stars&order=desc';
    } else if (sort === 'updated') {
      url += '&sort=updated&order=desc';
    }
    const res: HttpTextResult = await Http.request(http.RequestMethod.GET, url, GitHub.headers(token), '', 25000);
    if (res.status === 403 || res.status === 429) {
      throw new Error('RATE_LIMIT');
    }
    if (res.status === 422) {
      const msg: string = GitHub.parseServerMessage(res.body);
      throw new Error(msg !== '' ? '搜索语法有误：' + msg : '搜索语法有误');
    }
    if (res.status < 200 || res.status >= 300) {
      throw new Error(GitHub.friendlyError(res.status, res.body));
    }
    const data: GhSearchResponse = JSON.parse(res.body) as GhSearchResponse;
    const items: Repo[] = [];
    if (data.items !== undefined && data.items !== null) {
      for (let i = 0; i < data.items.length; i++) {
        items.push(GitHub.fromGhRepo(data.items[i] as GhRepo));
      }
    }
    return { items: items, total: asNumber(data.total_count), source: 'github' };
  }

  /**
   * 通过 GitHub 官方接口获取仓库的 Release 列表（后端 502/超时时的兜底）。
   * 返回字段与 Komi 后端一致，直接复用 toRelease 转换。
   */
  static async getReleases(owner: string, name: string, token: string): Promise<Release[]> {
    const path: string = '/repos/' + encodeURIComponent(owner) + '/' + encodeURIComponent(name) +
      '/releases?per_page=50';
    const res: HttpTextResult = await GitHub.request(http.RequestMethod.GET, path, token, '', 25000);
    if (res.status === 409) {
      // 空仓库（还没有任何提交）没有 Release
      return [];
    }
    if (res.status < 200 || res.status >= 300) {
      throw new Error(GitHub.friendlyError(res.status, res.body));
    }
    let raw: RawRelease[] = [];
    try {
      raw = JSON.parse(res.body) as RawRelease[];
    } catch (e) {
      throw new Error('GitHub 返回的版本列表解析失败');
    }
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

  /**
   * 通过 GitHub 官方接口获取仓库 README 的 base64 内容（后端异常时兜底）。
   * 仓库没有 README 时返回空字符串。
   */
  static async getReadmeBase64(owner: string, name: string, token: string): Promise<string> {
    const path: string = '/repos/' + encodeURIComponent(owner) + '/' + encodeURIComponent(name) + '/readme';
    const res: HttpTextResult = await GitHub.request(http.RequestMethod.GET, path, token, '', 20000);
    if (res.status === 404) {
      return '';
    }
    if (res.status < 200 || res.status >= 300) {
      throw new Error(GitHub.friendlyError(res.status, res.body));
    }
    try {
      const data: RawReadme = JSON.parse(res.body) as RawReadme;
      return data.content === undefined || data.content === null ? '' : data.content;
    } catch (e) {
      throw new Error('GitHub 返回的 README 解析失败');
    }
  }

  /**
   * 获取当前登录用户 Star 过的仓库（支持分页，每页 30 条）
   */
  static async getMyStarred(token: string, page: number): Promise<Repo[]> {
    const url: string = API_BASE + '/user/starred?per_page=30&page=' + page.toString() +
      '&sort=created&direction=desc';
    const res: HttpTextResult = await Http.request(http.RequestMethod.GET, url, GitHub.headers(token), '', 25000);
    if (res.status < 200 || res.status >= 300) {
      throw new Error(GitHub.friendlyError(res.status, res.body));
    }
    let raw: GhRepo[] = [];
    try {
      raw = JSON.parse(res.body) as GhRepo[];
    } catch (e) {
      throw new Error('Star 仓库列表解析失败');
    }
    const items: Repo[] = [];
    if (raw !== undefined && raw !== null) {
      for (let i = 0; i < raw.length; i++) {
        items.push(GitHub.fromGhRepo(raw[i]));
      }
    }
    return items;
  }

  /**
   * 获取当前登录用户 Fork 过的仓库。
   * /user/repos 返回本人名下的仓库（含私有），这里筛选 fork=true 且父仓库存在的条目。
   */
  static async getMyForks(token: string): Promise<Repo[]> {
    const items: Repo[] = [];
    const seen: Set<string> = new Set();
    for (let page = 1; page <= 5; page++) {
      const url: string = API_BASE + '/user/repos?affiliation=owner&visibility=all&sort=updated&per_page=100&page=' +
        page.toString();
      const res: HttpTextResult = await Http.request(http.RequestMethod.GET, url, GitHub.headers(token), '', 25000);
      if (res.status < 200 || res.status >= 300) {
        if (page === 1) {
          throw new Error(GitHub.friendlyError(res.status, res.body));
        }
        break;
      }
      let raw: GhRepo[] = [];
      try {
        raw = JSON.parse(res.body) as GhRepo[];
      } catch (e) {
        if (page === 1) {
          throw new Error('Fork 仓库列表解析失败');
        }
        break;
      }
      if (raw === undefined || raw === null) {
        break;
      }
      for (let i = 0; i < raw.length; i++) {
        const r: GhRepo = raw[i];
        if (r.fork !== true) {
          continue;
        }
        const full: string = ghNonNull(r.full_name);
        if (full !== '' && !seen.has(full)) {
          seen.add(full);
          items.push(GitHub.fromGhRepo(r));
        }
      }
      if (raw.length < 100 || items.length >= 60) {
        break;
      }
    }
    return items;
  }

  /** 发起 GitHub 网页登录（Device Flow）：返回一次性验证码与授权网址 */
  static async requestDeviceCode(): Promise<DeviceCodeInfo> {
    const headers: Record<string, string> = {
      'Accept': 'application/json',
      'Content-Type': 'application/x-www-form-urlencoded'
    };
    const body: string = 'client_id=' + encodeURIComponent(GITHUB_OAUTH_CLIENT_ID) +
      '&scope=' + encodeURIComponent(GITHUB_OAUTH_SCOPES);
    let res: HttpTextResult;
    try {
      res = await Http.request(http.RequestMethod.POST, OAUTH_DEVICE_CODE_URL, headers, body, 25000);
    } catch (e) {
      throw new Error('连接 GitHub 失败，请检查网络后重试');
    }
    if (res.status < 200 || res.status >= 300) {
      throw new Error('获取登录验证码失败（HTTP ' + res.status.toString() + '）');
    }
    let data: GhDeviceCodeResp;
    try {
      data = JSON.parse(res.body) as GhDeviceCodeResp;
    } catch (e) {
      throw new Error('登录验证码解析失败，请稍后重试');
    }
    if (data.error !== undefined && data.error !== null && data.error !== '') {
      throw new Error(GitHub.deviceErrorText(data.error, ghNonNull(data.error_description)));
    }
    const deviceCode: string = ghNonNull(data.device_code);
    const userCode: string = ghNonNull(data.user_code);
    if (deviceCode === '' || userCode === '') {
      throw new Error('GitHub 没有返回有效的登录验证码');
    }
    const verificationUri: string = ghNonNull(data.verification_uri) !== '' ? ghNonNull(data.verification_uri) :
      'https://github.com/login/device';
    const expiresIn: number = asNumber(data.expires_in) > 0 ? asNumber(data.expires_in) : 900;
    const interval: number = asNumber(data.interval) > 0 ? asNumber(data.interval) : 5;
    return {
      deviceCode: deviceCode,
      userCode: userCode,
      verificationUri: verificationUri,
      expiresIn: expiresIn,
      interval: interval
    };
  }

  private static deviceErrorText(code: string, desc: string): string {
    if (code === 'authorization_pending') {
      return '等待在 GitHub 网页上完成授权';
    }
    if (code === 'slow_down') {
      return '请求太频繁，已自动放慢检查速度';
    }
    if (code === 'expired_token') {
      return '验证码已过期，请重新获取';
    }
    if (code === 'access_denied') {
      return '你取消了 GitHub 授权';
    }
    if (code === 'device_flow_disabled') {
      return '该 GitHub 应用未启用设备码登录';
    }
    if (code === 'incorrect_client_credentials') {
      return 'GitHub 应用配置有误，请更新应用后重试';
    }
    if (desc !== '') {
      return 'GitHub 登录失败：' + desc;
    }
    return 'GitHub 登录失败（' + code + '）';
  }

  /** 轮询设备码授权状态；返回 ok 时 token 为 GitHub Access Token */
  static async pollDeviceToken(deviceCode: string): Promise<DevicePollResult> {
    const headers: Record<string, string> = {
      'Accept': 'application/json',
      'Content-Type': 'application/x-www-form-urlencoded'
    };
    const body: string = 'client_id=' + encodeURIComponent(GITHUB_OAUTH_CLIENT_ID) +
      '&device_code=' + encodeURIComponent(deviceCode) +
      '&grant_type=' + encodeURIComponent('urn:ietf:params:oauth:grant-type:device_code');
    let res: HttpTextResult;
    try {
      res = await Http.request(http.RequestMethod.POST, OAUTH_ACCESS_TOKEN_URL, headers, body, 20000);
    } catch (e) {
      throw new Error('连接 GitHub 失败，请检查网络后重试');
    }
    if (res.status === 429) {
      return { status: 'slow_down', token: '', interval: 10, message: '' };
    }
    let data: GhAccessTokenResp;
    try {
      data = JSON.parse(res.body) as GhAccessTokenResp;
    } catch (e) {
      throw new Error('GitHub 登录响应解析失败，请稍后重试');
    }
    const token: string = ghNonNull(data.access_token);
    if (token !== '') {
      return { status: 'ok', token: token, interval: 5, message: '' };
    }
    const err: string = ghNonNull(data.error);
    if (err === 'authorization_pending') {
      return { status: 'pending', token: '', interval: 5, message: '' };
    }
    if (err === 'slow_down') {
      const nextInterval: number = asNumber(data.interval) > 0 ? asNumber(data.interval) : 10;
      return { status: 'slow_down', token: '', interval: nextInterval, message: '' };
    }
    if (err === 'expired_token') {
      return { status: 'expired', token: '', interval: 5, message: '验证码已过期，请重新获取' };
    }
    if (err === 'access_denied') {
      return { status: 'denied', token: '', interval: 5, message: '你取消了 GitHub 授权' };
    }
    return {
      status: 'error',
      token: '',
      interval: 5,
      message: GitHub.deviceErrorText(err, ghNonNull(data.error_description))
    };
  }

  /** 校验 Token 并获取当前登录用户 */
  static async getUser(token: string): Promise<GitHubUser> {
    const res: HttpTextResult = await GitHub.request(http.RequestMethod.GET, '/user', token, '', 20000);
    if (res.status === 401) {
      throw new Error('Token 无效或已过期，请重新生成后再试');
    }
    if (res.status < 200 || res.status >= 300) {
      throw new Error(GitHub.friendlyError(res.status, res.body));
    }
    const u: GhUserResponse = JSON.parse(res.body) as GhUserResponse;
    return {
      login: asString(u.login),
      name: ghNonNull(u.name),
      avatarUrl: ghNonNull(u.avatar_url)
    };
  }

  /** 是否已 Star 该仓库 */
  static async isStarred(owner: string, name: string, token: string): Promise<boolean> {
    const path: string = '/user/starred/' + encodeURIComponent(owner) + '/' + encodeURIComponent(name);
    const res: HttpTextResult = await GitHub.request(http.RequestMethod.GET, path, token, '', 15000);
    if (res.status === 204) {
      return true;
    }
    if (res.status === 404) {
      return false;
    }
    throw new Error(GitHub.friendlyError(res.status, res.body));
  }

  /** Star / 取消 Star */
  static async setStarred(owner: string, name: string, starred: boolean, token: string): Promise<void> {
    const path: string = '/user/starred/' + encodeURIComponent(owner) + '/' + encodeURIComponent(name);
    const method: http.RequestMethod = starred ? http.RequestMethod.PUT : http.RequestMethod.DELETE;
    const res: HttpTextResult = await GitHub.request(method, path, token, '', 20000);
    if (res.status === 204 || res.status === 200 || res.status === 304) {
      return;
    }
    throw new Error(GitHub.friendlyError(res.status, res.body));
  }

  /** 是否已 Watch 订阅该仓库 */
  static async isWatching(owner: string, name: string, token: string): Promise<boolean> {
    const path: string = '/repos/' + encodeURIComponent(owner) + '/' + encodeURIComponent(name) + '/subscription';
    const res: HttpTextResult = await GitHub.request(http.RequestMethod.GET, path, token, '', 15000);
    if (res.status === 200 && res.body !== '') {
      try {
        const sub: GhSubscription = JSON.parse(res.body) as GhSubscription;
        return sub.subscribed === true;
      } catch (e) {
        return false;
      }
    }
    return false;
  }

  /** Watch 订阅 / 取消订阅（subscribed=true 即 GitHub 上的 Watching） */
  static async setWatching(owner: string, name: string, watching: boolean, token: string): Promise<void> {
    const path: string = '/repos/' + encodeURIComponent(owner) + '/' + encodeURIComponent(name) + '/subscription';
    let res: HttpTextResult;
    if (watching) {
      res = await GitHub.request(http.RequestMethod.PUT, path, token,
        '{"subscribed":true,"ignored":false}', 20000);
    } else {
      res = await GitHub.request(http.RequestMethod.DELETE, path, token, '', 20000);
    }
    if (res.status === 200 || res.status === 204) {
      return;
    }
    throw new Error(GitHub.friendlyError(res.status, res.body));
  }

  /** 检查当前用户是否已经 Fork 过该仓库 */
  static async isForkedBy(owner: string, name: string, viewerLogin: string, token: string): Promise<boolean> {
    if (viewerLogin === '') {
      return false;
    }
    const path: string = '/repos/' + encodeURIComponent(viewerLogin) + '/' + encodeURIComponent(name);
    const res: HttpTextResult = await GitHub.request(http.RequestMethod.GET, path, token, '', 15000);
    if (res.status !== 200 || res.body === '') {
      return false;
    }
    try {
      const raw: GhRepo = JSON.parse(res.body) as GhRepo;
      if (raw.fork !== true || raw.parent === undefined || raw.parent === null) {
        return false;
      }
      const parentFull: string = ghNonNull(raw.parent.full_name);
      const target: string = owner + '/' + name;
      return parentFull.toLowerCase() === target.toLowerCase();
    } catch (e) {
      return false;
    }
  }

  /** Fork 仓库到当前登录账号 */
  static async forkRepo(owner: string, name: string, token: string): Promise<ForkResult> {
    const path: string = '/repos/' + encodeURIComponent(owner) + '/' + encodeURIComponent(name) + '/forks';
    const res: HttpTextResult = await GitHub.request(http.RequestMethod.POST, path, token, '{}', 30000);
    if (res.status === 202 || res.status === 200 || res.status === 201) {
      try {
        const raw: GhRepo = JSON.parse(res.body) as GhRepo;
        return { fullName: ghNonNull(raw.full_name), htmlUrl: ghNonNull(raw.html_url) };
      } catch (e) {
        return { fullName: '', htmlUrl: '' };
      }
    }
    throw new Error(GitHub.friendlyError(res.status, res.body));
  }

  /** 一次获取当前用户对该仓库的 Star / Watch / Fork 状态 */
  static async getViewerState(owner: string, name: string, viewerLogin: string, token: string): Promise<ViewerState> {
    let starred: boolean = false;
    let watching: boolean = false;
    let forked: boolean = false;
    try {
      starred = await GitHub.isStarred(owner, name, token);
    } catch (e) {
      starred = false;
    }
    try {
      watching = await GitHub.isWatching(owner, name, token);
    } catch (e) {
      watching = false;
    }
    try {
      forked = await GitHub.isForkedBy(owner, name, viewerLogin, token);
    } catch (e) {
      forked = false;
    }
    return { starred: starred, watching: watching, forked: forked };
  }
}