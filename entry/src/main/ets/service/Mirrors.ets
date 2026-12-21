import { Http, StreamProbeResult } from './Http';
import { MirrorDef, MirrorHealth, Settings } from '../model/Models';

/** 直连 GitHub（不经过任何代理） */
export const DIRECT_MIRROR: MirrorDef = {
  id: 'direct',
  name: '直连 GitHub',
  template: '',
  note: '官方源，不经过代理；国内网络可能较慢或无法连接'
};

/**
 * 内置下载加速线路。
 * - {url}    = 完整原始下载地址，例如 https://github.com/owner/repo/releases/download/v1/app.apk
 * - {ghpath} = 去掉 https://github.com/ 之后的路径，供整站镜像（kkgithub / bgithub）使用
 * 列表融合了 Komi Store 官方内置镜像与用户提供的「GitHub 镜像加速」脚本中的线路。
 */
export const BUILTIN_MIRRORS: MirrorDef[] = [
  DIRECT_MIRROR,
  { id: 'github-proxy.lixxing.top', name: 'github-proxy.lixxing.top', template: 'https://github-proxy.lixxing.top/{url}', note: '社区加速代理 · 已实测可下载 Release 资源' },
  { id: 'gitproxy.127731.xyz', name: 'gitproxy.127731.xyz', template: 'https://gitproxy.127731.xyz/{url}', note: '社区加速代理 · 已实测可下载 Release 资源' },
  { id: 'gh.dpik.top', name: 'gh.dpik.top', template: 'https://gh.dpik.top/{url}', note: '社区加速代理 · 已实测可下载 Release 资源' },
  { id: 'gh.monlor.com', name: 'gh.monlor.com', template: 'https://gh.monlor.com/{url}', note: '社区加速代理 · 已实测可下载 Release 资源' }
];

/* ---------- 在线线路订阅（从 GitHub 仓库 mirrors.json 拉取，可随时更新） ---------- */

let REMOTE_MIRRORS: MirrorDef[] = [];
let REMOTE_DISABLED: string[] = [];

/** 设置在线线路列表；同 id 的在线线路会覆盖内置线路，disabled 中的内置/在线线路会被隐藏（直连除外） */
export function setRemoteMirrorDefs(list: MirrorDef[], disabled: string[]): void {
  const copy: MirrorDef[] = [];
  for (let i = 0; i < list.length; i++) {
    copy.push({
      id: list[i].id,
      name: list[i].name,
      template: list[i].template,
      note: list[i].note
    });
  }
  REMOTE_MIRRORS = copy;
  REMOTE_DISABLED = disabled.slice();
}

function isMirrorDisabled(id: string): boolean {
  if (id === 'direct') {
    return false;
  }
  for (let i = 0; i < REMOTE_DISABLED.length; i++) {
    if (REMOTE_DISABLED[i] === id) {
      return true;
    }
  }
  return false;
}

function isValidMirrorTemplate(t: string): boolean {
  return t.indexOf('{url}') >= 0 || t.indexOf('{ghpath}') >= 0;
}

/**
 * 启动/全量测速样本：使用固定 tag 的小文件，带 Range 只读开头一段真实数据。
 * 不能依赖 Release 附件（附件可能被删除或移动，导致所有线路被误判为不可用），
 * 这里使用仓库 v1.4.1 标签下的 README.md（约 15KB，raw 地址，所有代理模板都支持）。
 */
const PROBE_RELEASE_URL: string =
  'https://raw.githubusercontent.com/taslord/KomiStore-HarmonyOS/v1.4.1/README.md';
const PROBE_TIMEOUT: number = 7000;
/** 下载前对真实文件现场测速的超时：部分代理首次回源较慢，给 15 秒避免误判不可用 */
const FILE_PROBE_TIMEOUT: number = 15000;
const PROBE_BYTES: number = 32768;

export class MirrorTester {
  /** 把用户自定义的代理行解析为镜像定义 */
  static parseCustom(text: string): MirrorDef[] {
    const out: MirrorDef[] = [];
    if (text === undefined || text === null || text.trim() === '') {
      return out;
    }
    const lines: string[] = text.split('\n');
    let idx: number = 0;
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line === '' || line.startsWith('#')) {
        continue;
      }
      if (line.indexOf('{url}') < 0 && line.indexOf('{ghpath}') < 0) {
        continue;
      }
      idx++;
      let host: string = line;
      const schemeIdx: number = line.indexOf('://');
      if (schemeIdx >= 0) {
        const rest: string = line.substring(schemeIdx + 3);
        const slashIdx: number = rest.indexOf('/');
        host = slashIdx >= 0 ? rest.substring(0, slashIdx) : rest;
      }
      out.push({
        id: 'custom-' + idx.toString(),
        name: host + '（自定义）',
        template: line,
        note: '用户自定义代理'
      });
    }
    return out;
  }

  /** 返回全部可用线路：内置 + 在线订阅 + 自定义（同 id 在线线路覆盖内置线路） */
  static allMirrors(settings: Settings): MirrorDef[] {
    const out: MirrorDef[] = [];
    const indexById: Map<string, number> = new Map();
    for (let i = 0; i < BUILTIN_MIRRORS.length; i++) {
      const m: MirrorDef = BUILTIN_MIRRORS[i];
      if (isMirrorDisabled(m.id)) {
        continue;
      }
      indexById.set(m.id, out.length);
      out.push(m);
    }
    for (let i = 0; i < REMOTE_MIRRORS.length; i++) {
      const r: MirrorDef = REMOTE_MIRRORS[i];
      if (r.id === 'direct' || isMirrorDisabled(r.id) || !isValidMirrorTemplate(r.template)) {
        continue;
      }
      const existing: number | undefined = indexById.get(r.id);
      if (existing !== undefined) {
        out[existing] = r;
      } else {
        indexById.set(r.id, out.length);
        out.push(r);
      }
    }
    const custom: MirrorDef[] = MirrorTester.parseCustom(settings.customProxies);
    for (let i = 0; i < custom.length; i++) {
      if (isMirrorDisabled(custom[i].id) || indexById.has(custom[i].id)) {
        continue;
      }
      out.push(custom[i]);
    }
    return out;
  }

  static findMirror(id: string, settings: Settings): MirrorDef {
    const all: MirrorDef[] = MirrorTester.allMirrors(settings);
    for (let i = 0; i < all.length; i++) {
      if (all[i].id === id) {
        return all[i];
      }
    }
    return DIRECT_MIRROR;
  }

  /** 按镜像模板改写下载地址 */
  static rewrite(originalUrl: string, m: MirrorDef): string {
    if (m.template === '') {
      return originalUrl;
    }
    let ghPath: string = originalUrl;
    const prefix: string = 'https://github.com/';
    if (ghPath.startsWith(prefix)) {
      ghPath = ghPath.substring(prefix.length);
    }
    return m.template.replace('{url}', originalUrl).replace('{ghpath}', ghPath);
  }

  /** 启动测速 / 全部测速：用仓库真实 Release 小文件探测每条线路（带 Range 只读开头 32KB） */
  static async testMirror(m: MirrorDef): Promise<MirrorHealth> {
    return MirrorTester.testMirrorForUrl(m, PROBE_RELEASE_URL);
  }

  /**
   * 针对「本次真正要下载的文件地址」现场测速：
   * 通过该线路带 Range 读取该下载地址开头的 32KB，能拿到真实数据才算可用。
   * 这样点线路按钮时的测速结果与随后实际下载的文件一致，不会再出现「测速有速度、下载却失败」。
   */
  static async testMirrorForUrl(m: MirrorDef, url: string): Promise<MirrorHealth> {
    if (url === undefined || url === null || url === '') {
      return MirrorTester.testMirror(m);
    }
    const target: string = m.template === '' ? url : MirrorTester.rewrite(url, m);
    const timeoutMs: number = url === PROBE_RELEASE_URL ? PROBE_TIMEOUT : FILE_PROBE_TIMEOUT;
    const res: StreamProbeResult = await Http.probeStream(target, timeoutMs, PROBE_BYTES);
    const statusOk: boolean = res.status === 200 || res.status === 206;
    const ct: string = res.contentType.toLowerCase();
    const head: string = res.head.toLowerCase();
    const badPage: boolean = ct.indexOf('text/html') >= 0 || head.startsWith('<!doc') ||
      head.startsWith('<html') || head.startsWith('<?xml');
    // 有些 Release 资源本身只有几百字节（例如 yml/校验文件），只要确实读到了非空内容且不是错误网页就算可用
    const ok: boolean = statusOk && !badPage && res.bytes > 0;
    return {
      id: m.id,
      ok: ok,
      latency: ok ? res.ttfb : -1,
      speed: ok ? MirrorTester.speedOf(res) : 0,
      rangeOk: res.status === 206,
      checkedAt: Date.now()
    };
  }

  /** 用首字节延时与读取到的真实字节数估算下行速度（字节/秒） */
  private static speedOf(res: StreamProbeResult): number {
    if (res.bytes <= 0) {
      return 0;
    }
    const dur: number = res.totalCost > res.ttfb ? res.totalCost - res.ttfb : 1;
    return Math.floor(res.bytes * 1000 / Math.max(dur, 1));
  }

  /** 并发测试全部线路（每批 4 个），每测完一个就回调一次，便于界面实时刷新 */
  static async testAll(settings: Settings, onOne: (h: MirrorHealth) => void): Promise<MirrorHealth[]> {
    const defs: MirrorDef[] = MirrorTester.allMirrors(settings);
    const results: MirrorHealth[] = [];
    const batchSize: number = 4;
    for (let i = 0; i < defs.length; i += batchSize) {
      const batch: Promise<MirrorHealth>[] = [];
      for (let j = i; j < i + batchSize && j < defs.length; j++) {
        batch.push(MirrorTester.testMirror(defs[j]));
      }
      const done: MirrorHealth[] = await Promise.all(batch);
      for (let k = 0; k < done.length; k++) {
        HealthStore.put(done[k]);
        onOne(done[k]);
        results.push(done[k]);
      }
    }
    return results;
  }

  /**
   * 根据线路选择生成尝试顺序。
   * - 关闭镜像加速：只用直连。
   * - selection 为具体线路 id：严格只用这一条线路，失败不会自动换线。
   * - selection 为 'auto'（或空）：仅当设置里开启了「自动选线模式」时，按启动测速结果
   *   「可用优先、延迟从低到高」排序并允许失败自动换线；关闭自动模式则严格使用设置里指定的线路。
   */
  static orderForSelection(settings: Settings, healthList: MirrorHealth[], selection: string): MirrorDef[] {
    if (!settings.mirrorEnabled) {
      return [DIRECT_MIRROR];
    }
    let mode: string = selection;
    if (mode === '' || mode === 'auto') {
      if (!settings.autoMode) {
        mode = settings.selectedMirrorId;
      } else {
        mode = 'auto';
      }
    }
    if (mode !== 'auto') {
      return [MirrorTester.findMirror(mode, settings)];
    }
    const defs: MirrorDef[] = MirrorTester.allMirrors(settings);
    const healthMap: Map<string, MirrorHealth> = new Map();
    for (let i = 0; i < healthList.length; i++) {
      healthMap.set(healthList[i].id, healthList[i]);
    }
    const scored: MirrorDef[] = [];
    for (let i = 0; i < defs.length; i++) {
      scored.push(defs[i]);
    }
    scored.sort((a: MirrorDef, b: MirrorDef): number => {
      const ha: MirrorHealth | undefined = healthMap.get(a.id);
      const hb: MirrorHealth | undefined = healthMap.get(b.id);
      return MirrorTester.score(ha) - MirrorTester.score(hb);
    });
    return scored;
  }

  /** 某条线路是否在可选列表中 */
  static hasMirror(id: string, settings: Settings): boolean {
    const all: MirrorDef[] = MirrorTester.allMirrors(settings);
    for (let i = 0; i < all.length; i++) {
      if (all[i].id === id) {
        return true;
      }
    }
    return false;
  }

  /** 排序分数：可用线路按延迟升序；未测/失败的排后面（直连未知时排在失败线路之前） */
  private static score(h: MirrorHealth | undefined): number {
    if (h === undefined) {
      return 500000;
    }
    if (!h.ok) {
      return 900000;
    }
    return h.latency;
  }
}

/** 线路健康状态存储（内存） */
export class HealthStore {
  private static map: Map<string, MirrorHealth> = new Map();

  static put(h: MirrorHealth): void {
    HealthStore.map.set(h.id, h);
  }

  static get(id: string): MirrorHealth | undefined {
    return HealthStore.map.get(id);
  }

  static snapshot(): MirrorHealth[] {
    const out: MirrorHealth[] = [];
    HealthStore.map.forEach((v: MirrorHealth) => {
      out.push(v);
    });
    return out;
  }

  static clear(): void {
    HealthStore.map.clear();
  }
}