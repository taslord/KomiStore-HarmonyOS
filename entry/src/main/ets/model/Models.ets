/**
 * 数据模型与通用格式化工具
 */

export const COLOR_BG: string = '#0B0F14';
export const COLOR_SURFACE: string = '#161C24';
export const COLOR_CARD: string = '#1E262F';
export const COLOR_CARD_LIGHT: string = '#28323D';
export const COLOR_ACCENT: string = '#A9D6F5';
export const COLOR_ACCENT_DARK: string = '#0F5E7A';
export const COLOR_TEXT: string = '#F2F5F8';
export const COLOR_TEXT_DIM: string = '#9AA7B4';
export const COLOR_OK: string = '#3FB950';
export const COLOR_BAD: string = '#F85149';
export const COLOR_WARN: string = '#D29922';

export const BACKEND_BASE: string = 'https://api.github-store.org/v1';

/* ---------- 后端返回的原始 JSON 结构 ---------- */

export interface RawOwner {
  login: string;
  avatarUrl?: string;
}

export interface RawRepo {
  id: number;
  name: string;
  fullName: string;
  owner: RawOwner;
  description?: string | null;
  defaultBranch?: string | null;
  htmlUrl: string;
  stargazersCount?: number;
  forksCount?: number;
  openIssuesCount?: number;
  licenseName?: string | null;
  language?: string | null;
  topics?: string[];
  releasesUrl?: string | null;
  updatedAt?: string | null;
  latestReleaseDate?: string | null;
  latestReleaseTag?: string | null;
  downloadCount?: number | null;
  hasInstallersAndroid?: boolean;
  hasInstallersWindows?: boolean;
  hasInstallersMacos?: boolean;
  hasInstallersLinux?: boolean;
}

export interface RawSearchResponse {
  items: RawRepo[];
  totalHits?: number;
}

export interface RawFeedResponse {
  items: RawRepo[];
  page?: number;
  hasMore?: boolean;
}

export interface RawAsset {
  name: string;
  size?: number;
  digest?: string | null;
  download_count?: number;
  browser_download_url: string;
  content_type?: string;
}

export interface RawRelease {
  tag_name: string;
  name?: string | null;
  body?: string | null;
  prerelease?: boolean;
  draft?: boolean;
  published_at?: string | null;
  html_url?: string;
  assets?: RawAsset[];
}

export interface RawReadme {
  content?: string;
  encoding?: string;
  download_url?: string | null;
}

/* ---------- 应用内部模型 ---------- */

export interface Repo {
  id: number;
  name: string;
  fullName: string;
  ownerLogin: string;
  description: string;
  htmlUrl: string;
  defaultBranch: string;
  stars: number;
  forks: number;
  issues: number;
  language: string;
  licenseName: string;
  topics: string[];
  latestReleaseTag: string;
  latestReleaseDate: string;
  updatedAt: string;
  downloadCount: number;
  hasAndroid: boolean;
  hasWindows: boolean;
  hasMacos: boolean;
  hasLinux: boolean;
}

export interface Asset {
  name: string;
  size: number;
  digest: string;
  downloadCount: number;
  downloadUrl: string;
}

export interface Release {
  tag: string;
  name: string;
  body: string;
  prerelease: boolean;
  publishedAt: string;
  htmlUrl: string;
  assets: Asset[];
}

export interface RepoDetail {
  repo: Repo;
  releases: Release[];
  readme: string;
}

export interface SearchPage {
  items: Repo[];
  total: number;
  source: string;
}

export interface GitHubUser {
  login: string;
  name: string;
  avatarUrl: string;
}

/** GitHub OAuth 设备码登录（网页登录）信息 */
export interface DeviceCodeInfo {
  deviceCode: string;
  userCode: string;
  verificationUri: string;
  expiresIn: number;
  interval: number;
}

/** 轮询设备码授权结果 */
export interface DevicePollResult {
  /** ok / pending / slow_down / expired / denied / error */
  status: string;
  token: string;
  interval: number;
  message: string;
}

export interface ViewerState {
  starred: boolean;
  watching: boolean;
  forked: boolean;
}

export interface ForkResult {
  fullName: string;
  htmlUrl: string;
}

export interface MirrorDef {
  id: string;
  name: string;
  /** 为空表示直连 GitHub；{url} 代表完整原始地址；{ghpath} 代表去掉 https://github.com/ 后的路径 */
  template: string;
  note: string;
}

export interface MirrorHealth {
  id: string;
  ok: boolean;
  /** 毫秒；-1 表示未测或失败 */
  latency: number;
  /** 测速样本估算的下行速度（字节/秒）；0 表示未知 */
  speed: number;
  /** 该线路是否支持 Range 分段请求（206）；不支持时下载自动改用单连接，避免多连接整文件流卡死 */
  rangeOk: boolean;
  checkedAt: number;
}

export interface Settings {
  mirrorEnabled: boolean;
  autoMode: boolean;
  selectedMirrorId: string;
  /** 用户自定义代理，每行一个，支持 {url} 或 {ghpath} 占位符 */
  customProxies: string;
}

export type DownloadStatus = 'waiting' | 'running' | 'verifying' | 'done' | 'failed' | 'canceled';

export interface DownloadItem {
  id: string;
  repoFullName: string;
  tag: string;
  assetName: string;
  url: string;
  /** 资源原始大小（来自 Release 元数据） */
  size: number;
  /** 当前线路返回的总大小 */
  total: number;
  digest: string;
  filePath: string;
  received: number;
  speed: number;
  status: DownloadStatus;
  mirrorId: string;
  mirrorName: string;
  /** 已经尝试过的线路数量 */
  attempts: number;
  /** 本次任务使用的线路选择：'auto' = 自动选线，其余为指定线路 id */
  selection: string;
  /** 本次（或切换线路后）从断点续传的字节数 */
  resumedBytes: number;
  verified: boolean;
  error: string;
  createdAt: number;
}

/* ---------- 工具函数 ---------- */

export function asString(v: string | null | undefined): string {
  if (v === null || v === undefined) {
    return '';
  }
  return v;
}

export function asNumber(v: number | null | undefined): number {
  if (v === null || v === undefined) {
    return 0;
  }
  return v;
}

export function toRepo(raw: RawRepo): Repo {
  const topics: string[] = raw.topics === undefined || raw.topics === null ? [] : raw.topics;
  return {
    id: raw.id,
    name: raw.name,
    fullName: raw.fullName,
    ownerLogin: raw.owner !== undefined && raw.owner !== null ? raw.owner.login : '',
    description: asString(raw.description),
    htmlUrl: raw.htmlUrl,
    defaultBranch: asString(raw.defaultBranch),
    stars: asNumber(raw.stargazersCount),
    forks: asNumber(raw.forksCount),
    issues: asNumber(raw.openIssuesCount),
    language: asString(raw.language),
    licenseName: asString(raw.licenseName),
    topics: topics,
    latestReleaseTag: asString(raw.latestReleaseTag),
    latestReleaseDate: asString(raw.latestReleaseDate),
    updatedAt: asString(raw.updatedAt),
    downloadCount: asNumber(raw.downloadCount),
    hasAndroid: raw.hasInstallersAndroid === true,
    hasWindows: raw.hasInstallersWindows === true,
    hasMacos: raw.hasInstallersMacos === true,
    hasLinux: raw.hasInstallersLinux === true
  };
}

export function emptyRepo(): Repo {
  return {
    id: 0,
    name: '',
    fullName: '',
    ownerLogin: '',
    description: '',
    htmlUrl: '',
    defaultBranch: '',
    stars: 0,
    forks: 0,
    issues: 0,
    language: '',
    licenseName: '',
    topics: [],
    latestReleaseTag: '',
    latestReleaseDate: '',
    updatedAt: '',
    downloadCount: 0,
    hasAndroid: false,
    hasWindows: false,
    hasMacos: false,
    hasLinux: false
  };
}

export function toRelease(raw: RawRelease): Release {
  const assets: Asset[] = [];
  const rawAssets: RawAsset[] = raw.assets === undefined || raw.assets === null ? [] : raw.assets;
  for (let i = 0; i < rawAssets.length; i++) {
    const a: RawAsset = rawAssets[i];
    assets.push({
      name: a.name,
      size: asNumber(a.size),
      digest: asString(a.digest),
      downloadCount: asNumber(a.download_count),
      downloadUrl: a.browser_download_url
    });
  }
  return {
    tag: asString(raw.tag_name),
    name: asString(raw.name),
    body: asString(raw.body),
    prerelease: raw.prerelease === true,
    publishedAt: asString(raw.published_at),
    htmlUrl: asString(raw.html_url),
    assets: assets
  };
}

export function defaultSettings(): Settings {
  return {
    mirrorEnabled: true,
    autoMode: true,
    selectedMirrorId: 'gh-proxy.com',
    customProxies: ''
  };
}

export function cloneSettings(s: Settings): Settings {
  return {
    mirrorEnabled: s.mirrorEnabled,
    autoMode: s.autoMode,
    selectedMirrorId: s.selectedMirrorId,
    customProxies: s.customProxies
  };
}

export function formatSize(bytes: number): string {
  if (bytes <= 0) {
    return '未知大小';
  }
  if (bytes < 1024) {
    return bytes.toString() + ' B';
  }
  const kb: number = bytes / 1024;
  if (kb < 1024) {
    return kb.toFixed(1) + ' KB';
  }
  const mb: number = kb / 1024;
  if (mb < 1024) {
    return mb.toFixed(1) + ' MB';
  }
  return (mb / 1024).toFixed(2) + ' GB';
}

export function formatCount(n: number): string {
  if (n >= 10000) {
    return (n / 10000).toFixed(1) + '万';
  }
  return n.toString();
}

export function timeAgo(iso: string): string {
  if (iso === '') {
    return '';
  }
  const t: number = Date.parse(iso);
  if (isNaN(t)) {
    return '';
  }
  const diff: number = Date.now() - t;
  if (diff < 0) {
    return '刚刚';
  }
  const minutes: number = Math.floor(diff / 60000);
  if (minutes < 60) {
    return minutes <= 1 ? '刚刚' : minutes.toString() + ' 分钟前';
  }
  const hours: number = Math.floor(minutes / 60);
  if (hours < 24) {
    return hours.toString() + ' 小时前';
  }
  const days: number = Math.floor(hours / 24);
  if (days < 30) {
    return days.toString() + ' 天前';
  }
  const months: number = Math.floor(days / 30);
  if (months < 12) {
    return months.toString() + ' 个月前';
  }
  return Math.floor(months / 12).toString() + ' 年前';
}

export function formatDate(iso: string): string {
  if (iso === '') {
    return '';
  }
  const t: number = Date.parse(iso);
  if (isNaN(t)) {
    return '';
  }
  const d: Date = new Date(t);
  const m: string = (d.getMonth() + 1) < 10 ? '0' + (d.getMonth() + 1).toString() : (d.getMonth() + 1).toString();
  const day: string = d.getDate() < 10 ? '0' + d.getDate().toString() : d.getDate().toString();
  return d.getFullYear().toString() + '-' + m + '-' + day;
}

export function formatDuration(ms: number): string {
  if (ms <= 0) {
    return '--';
  }
  const total: number = Math.floor(ms / 1000);
  const m: number = Math.floor(total / 60);
  const s: number = total % 60;
  if (m <= 0) {
    return s.toString() + ' 秒';
  }
  return m.toString() + ' 分 ' + s.toString() + ' 秒';
}

export function safeFileName(name: string): string {
  let out: string = '';
  for (let i = 0; i < name.length; i++) {
    const ch: string = name.charAt(i);
    if (ch === '/' || ch === '\\' || ch === ':' || ch === '*' || ch === '?' || ch === '"' || ch === '<' || ch === '>' || ch === '|') {
      out += '_';
    } else {
      out += ch;
    }
  }
  if (out.length === 0) {
    out = 'download.bin';
  }
  if (out.length > 120) {
    out = out.substring(out.length - 120);
  }
  return out;
}

/** 把 README 的 Markdown 粗略清理成适合纯文本阅读的内容 */
export function cleanMarkdown(md: string): string {
  if (md === '') {
    return '';
  }
  let s: string = md.replace(/\r/g, '');
  s = s.replace(/<!--[\s\S]*?-->/g, '');
  s = s.replace(/<[^>]+>/g, ' ');
  s = s.replace(/!\[[^\]]*\]\([^)]*\)/g, '');
  s = s.replace(/\[([^\]]*)\]\([^)]*\)/g, '$1');
  s = s.replace(/^[ \t]*#{1,6}[ \t]*/gm, '');
  s = s.replace(/^[ \t]*>[ \t]?/gm, '');
  s = s.replace(/\*\*/g, '');
  s = s.replace(/`/g, '');
  s = s.replace(/^[ \t]*\|?[ \t]*:?-{2,}:?[ \t]*(\|[ \t]*:?-{2,}:?[ \t]*)*\|?[ \t]*$/gm, '');
  s = s.replace(/^[ \t]+$/gm, '');
  s = s.replace(/[ \t]{2,}/g, ' ');
  s = s.replace(/\n{3,}/g, '\n\n');
  s = s.trim();
  if (s.length > 6000) {
    s = s.substring(0, 6000) + '\n\n……（内容较长，已截断，完整内容请点右上角「浏览器」查看）';
  }
  return s;
}

export function fileKind(name: string): string {
  const lower: string = name.toLowerCase();
  if (lower.endsWith('.hap') || lower.endsWith('.app')) {
    return '鸿蒙安装包';
  }
  if (lower.endsWith('.apk')) {
    return 'Android 安装包';
  }
  if (lower.endsWith('.exe') || lower.endsWith('.msi')) {
    return 'Windows 安装包';
  }
  if (lower.endsWith('.dmg') || lower.endsWith('.pkg')) {
    return 'macOS 安装包';
  }
  if (lower.endsWith('.deb') || lower.endsWith('.rpm') || lower.endsWith('.appimage') || lower.endsWith('.pacman') || lower.endsWith('.zst')) {
    return 'Linux 安装包';
  }
  if (lower.endsWith('.zip') || lower.endsWith('.7z') || lower.endsWith('.tar.gz') || lower.endsWith('.tgz') || lower.endsWith('.gz') || lower.endsWith('.xz')) {
    return '压缩包';
  }
  if (lower.endsWith('.txt') || lower.endsWith('.md')) {
    return '文本文档';
  }
  return '文件';
}