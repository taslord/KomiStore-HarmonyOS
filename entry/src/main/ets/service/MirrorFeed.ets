import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { MirrorDef } from '../model/Models';
import { Http, HttpTextResult } from './Http';
import { setRemoteMirrorDefs } from './Mirrors';

const STORE_NAME: string = 'komi_mirror_feed';
const KEY_JSON: string = 'feed_json_v1';
const KEY_FETCHED_AT: string = 'feed_fetched_at_v1';
/** 在线线路缓存有效期：12 小时 */
const STALE_MS: number = 12 * 60 * 60 * 1000;

const REPO_RAW: string = 'https://raw.githubusercontent.com/taslord/KomiStore-HarmonyOS/main/mirrors.json';

/**
 * 在线线路列表（mirrors.json）所在地址，按顺序尝试：
 * 1. 通过 gh-proxy.org 加速访问 GitHub raw（国内网络更易成功）
 * 2. GitHub raw 直连
 * 3. jsDelivr CDN
 */
const FEED_URLS: string[] = [
  'https://gh-proxy.org/' + REPO_RAW,
  REPO_RAW,
  'https://cdn.jsdelivr.net/gh/taslord/KomiStore-HarmonyOS@main/mirrors.json'
];

interface FeedItem {
  id?: string | null;
  name?: string | null;
  template?: string | null;
  note?: string | null;
}

interface FeedFile {
  updated?: string | null;
  disabled?: string[] | null;
  mirrors?: FeedItem[] | null;
}

function feedStr(v: string | null | undefined): string {
  if (v === undefined || v === null) {
    return '';
  }
  return v.trim();
}

function validTemplate(t: string): boolean {
  return t.indexOf('{url}') >= 0 || t.indexOf('{ghpath}') >= 0;
}

function dateLabel(ts: number): string {
  const d: Date = new Date(ts);
  const m: number = d.getMonth() + 1;
  const day: number = d.getDate();
  return d.getFullYear().toString() + '-' + (m < 10 ? '0' : '') + m.toString() + '-' + (day < 10 ? '0' : '') + day.toString();
}

/**
 * 在线线路订阅：从 GitHub 仓库里的 mirrors.json 拉取最新代理线路，
 * 这样线路失效时只要更新 mirrors.json 即可，无需重新安装软件。
 * 结果缓存在本机 Preferences，离线时继续使用上次同步的线路与内置线路。
 */
export class MirrorFeed {
  private static pref: preferences.Preferences | null = null;
  private static updated: string = '';
  private static count: number = 0;
  private static fetchedAt: number = 0;

  static init(ctx: common.Context): void {
    try {
      MirrorFeed.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      const raw: string = MirrorFeed.pref.getSync(KEY_JSON, '') as string;
      const ts: number = MirrorFeed.pref.getSync(KEY_FETCHED_AT, 0) as number;
      MirrorFeed.fetchedAt = ts === undefined || ts === null ? 0 : ts;
      if (raw !== '') {
        MirrorFeed.applyJson(raw);
      }
    } catch (e) {
      MirrorFeed.updated = '';
      MirrorFeed.count = 0;
      MirrorFeed.fetchedAt = 0;
    }
  }

  /** 清除在线线路缓存并恢复内置线路（用于「清除本机全部数据」） */
  static clear(): void {
    MirrorFeed.updated = '';
    MirrorFeed.count = 0;
    MirrorFeed.fetchedAt = 0;
    setRemoteMirrorDefs([], []);
    try {
      if (MirrorFeed.pref !== null) {
        MirrorFeed.pref.putSync(KEY_JSON, '');
        MirrorFeed.pref.putSync(KEY_FETCHED_AT, 0);
        MirrorFeed.pref.flush();
      }
    } catch (e) {
      // 忽略缓存清理异常
    }
  }

  static getCount(): number {
    return MirrorFeed.count;
  }

  static getUpdated(): string {
    return MirrorFeed.updated;
  }

  static getFetchedAt(): number {
    return MirrorFeed.fetchedAt;
  }

  /** 解析并应用 mirrors.json，成功返回 true */
  static applyJson(json: string): boolean {
    let data: FeedFile;
    try {
      data = JSON.parse(json) as FeedFile;
    } catch (e) {
      return false;
    }
    if (data === undefined || data === null || data.mirrors === undefined || data.mirrors === null) {
      return false;
    }
    const rawList: FeedItem[] = data.mirrors;
    const defs: MirrorDef[] = [];
    for (let i = 0; i < rawList.length; i++) {
      const it: FeedItem = rawList[i];
      const id: string = feedStr(it.id);
      const template: string = feedStr(it.template);
      if (id === '' || id === 'direct' || !validTemplate(template)) {
        continue;
      }
      const name: string = feedStr(it.name);
      const note: string = feedStr(it.note);
      defs.push({
        id: id,
        name: name !== '' ? name : id,
        template: template,
        note: note !== '' ? note : '在线订阅线路'
      });
    }
    const disabledRaw: string[] | null | undefined = data.disabled;
    const disabled: string[] = [];
    if (disabledRaw !== undefined && disabledRaw !== null) {
      for (let i = 0; i < disabledRaw.length; i++) {
        const s: string = feedStr(disabledRaw[i]);
        if (s !== '' && s !== 'direct') {
          disabled.push(s);
        }
      }
    }
    setRemoteMirrorDefs(defs, disabled);
    MirrorFeed.count = defs.length;
    const label: string = feedStr(data.updated);
    MirrorFeed.updated = label !== '' ? label : dateLabel(Date.now());
    return true;
  }

  private static persist(json: string): void {
    MirrorFeed.fetchedAt = Date.now();
    try {
      if (MirrorFeed.pref !== null) {
        MirrorFeed.pref.putSync(KEY_JSON, json);
        MirrorFeed.pref.putSync(KEY_FETCHED_AT, MirrorFeed.fetchedAt);
        MirrorFeed.pref.flush();
      }
    } catch (e) {
      // 写入失败不影响本次会话使用
    }
  }

  private static async fetchOne(url: string, timeoutMs: number): Promise<string> {
    const sep: string = url.indexOf('?') >= 0 ? '&' : '?';
    const full: string = url + sep + 't=' + Date.now().toString();
    const res: HttpTextResult = await Http.getText(full, timeoutMs);
    if (res.status < 200 || res.status >= 300 || res.body.trim() === '') {
      throw new Error('HTTP ' + res.status.toString());
    }
    return res.body;
  }

  /** 立即从网络拉取最新在线线路，全部地址失败时抛出异常 */
  static async refresh(): Promise<boolean> {
    for (let i = 0; i < FEED_URLS.length; i++) {
      try {
        const json: string = await MirrorFeed.fetchOne(FEED_URLS[i], 7000);
        if (MirrorFeed.applyJson(json)) {
          MirrorFeed.persist(json);
          return true;
        }
      } catch (e) {
        // 尝试下一个地址
      }
    }
    throw new Error('在线线路更新失败，请检查网络后重试');
  }

  /** 缓存不存在或超过 12 小时才自动更新；返回是否真的拉取到了新列表 */
  static async refreshIfNeeded(): Promise<boolean> {
    if (MirrorFeed.fetchedAt > 0 && (Date.now() - MirrorFeed.fetchedAt) < STALE_MS) {
      return false;
    }
    return await MirrorFeed.refresh();
  }
}