import { Http, ProbeResult } from './Http';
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
  { id: 'gh-proxy.com', name: 'gh-proxy.com', template: 'https://gh-proxy.com/{url}', note: '社区加速代理 · 通用' },
  { id: 'gh-proxy.org', name: 'gh-proxy.org', template: 'https://gh-proxy.org/{url}', note: '社区加速代理 · 通用' },
  { id: 'ghproxy.net', name: 'ghproxy.net', template: 'https://ghproxy.net/{url}', note: '社区加速代理 · 通用' },
  { id: 'ghfast.top', name: 'ghfast.top', template: 'https://ghfast.top/{url}', note: '社区加速代理 · 通用' },
  { id: 'github.moeyy.xyz', name: 'github.moeyy.xyz', template: 'https://github.moeyy.xyz/{url}', note: 'Moeyy 代理' },
  { id: 'moeyy.cn', name: 'moeyy.cn/gh-proxy', template: 'https://moeyy.cn/gh-proxy/{url}', note: 'Moeyy 代理（脚本同款）' },
  { id: 'ghps.cc', name: 'ghps.cc', template: 'https://ghps.cc/{url}', note: '社区加速代理' },
  { id: 'gh.api.99988866.xyz', name: 'gh.api.99988866.xyz', template: 'https://gh.api.99988866.xyz/{url}', note: '社区加速代理' },
  { id: 'ghproxy.homeboyc.cn', name: 'ghproxy.homeboyc.cn', template: 'https://ghproxy.homeboyc.cn/{url}', note: '社区加速代理（脚本同款）' },
  { id: 'kkgithub', name: 'kkgithub.com', template: 'https://kkgithub.com/{ghpath}', note: 'GitHub 整站镜像（脚本同款）' },
  { id: 'bgithub', name: 'bgithub.xyz', template: 'https://bgithub.xyz/{ghpath}', note: 'GitHub 整站镜像（脚本同款）' }
];

/** 用于测速的小文件（约 2 KB） */
const PROBE_SAMPLE: string = 'https://raw.githubusercontent.com/github/gitignore/main/Node.gitignore';
const PROBE_DIRECT: string = 'https://github.com/favicon.ico';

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

  /** 返回全部可用线路：内置 + 自定义 */
  static allMirrors(settings: Settings): MirrorDef[] {
    const out: MirrorDef[] = [];
    for (let i = 0; i < BUILTIN_MIRRORS.length; i++) {
      out.push(BUILTIN_MIRRORS[i]);
    }
    const custom: MirrorDef[] = MirrorTester.parseCustom(settings.customProxies);
    for (let i = 0; i < custom.length; i++) {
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

  /** 测试 GitHub 官方源连通性（1.5 秒超时，对应脚本里的快速检测） */
  static async probeDirect(): Promise<MirrorHealth> {
    const res: ProbeResult = await Http.probe(PROBE_DIRECT, 1500);
    const ok: boolean = res.status >= 200 && res.status < 400;
    return {
      id: 'direct',
      ok: ok,
      latency: ok ? res.cost : -1,
      speed: ok ? MirrorTester.speedOf(res) : 0,
      checkedAt: Date.now()
    };
  }

  /** 测试单个镜像：通过它下载测速小文件，2xx 视为可用 */
  static async testMirror(m: MirrorDef): Promise<MirrorHealth> {
    if (m.id === 'direct') {
      return MirrorTester.probeDirect();
    }
    const target: string = MirrorTester.rewrite(PROBE_SAMPLE, m);
    const res: ProbeResult = await Http.probe(target, 5000);
    const ok: boolean = res.status >= 200 && res.status < 300;
    return {
      id: m.id,
      ok: ok,
      latency: ok ? res.cost : -1,
      speed: ok ? MirrorTester.speedOf(res) : 0,
      checkedAt: Date.now()
    };
  }

  /** 用探测耗时与字节数估算下行速度（字节/秒） */
  private static speedOf(res: ProbeResult): number {
    if (res.cost <= 0 || res.bytes <= 0) {
      return 0;
    }
    return Math.floor(res.bytes * 1000 / res.cost);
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