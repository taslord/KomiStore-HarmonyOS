import { http } from '@kit.NetworkKit';
import { fileIo as fs, hash, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  DownloadItem,
  MirrorDef,
  MirrorHealth,
  Settings,
  safeFileName
} from '../model/Models';
import { SettingsStore } from './SettingsStore';
import { HealthStore, MirrorTester } from './Mirrors';

/** 最多同时下载的分片数（多线程分段下载） */
const MAX_SEGMENTS: number = 3;
/** 超过该大小才启用分段，小文件单线程即可 */
const MULTI_SEGMENT_MIN: number = 1024 * 1024;
/** 看门狗：超过该时间没有任何数据/响应，判定线路卡死（毫秒） */
const STALL_TIMEOUT: number = 20000;
/** 每次 Range 请求的大小：小块请求更容易穿过加速代理（部分代理对大 Range 会一直不吐数据直到超时） */
const CHUNK_SIZE: number = 1024 * 1024;
/** 合并分片时的缓冲区大小 */
const COPY_BUFFER_SIZE: number = 256 * 1024;
const PARTS_DIR_NAME: string = '.parts';

interface ChunkOutcome {
  code: number;
  bytes: number;
}

interface AttemptToken {
  aborted: boolean;
  /** 'cancel' | 'switch' | 'stall' | '' */
  reason: string;
  reqs: http.HttpRequest[];
  failers: ((msg: string) => void)[];
}

interface SegmentPlan {
  index: number;
  /** 整文件中的起始字节（含） */
  start: number;
  /** 整文件中的结束字节（含）；-1 表示文件大小未知 */
  end: number;
  /** 本段长度；-1 表示未知 */
  length: number;
}

function sumNumbers(arr: number[]): number {
  let s: number = 0;
  for (let i = 0; i < arr.length; i++) {
    s += arr[i];
  }
  return s;
}

/**
 * 下载管理器：
 * - 多线程分段下载（Range 请求，最多 3 个连接并行）；
 * - 断点续传：分片保存在沙箱 .parts 目录，切换线路 / 失败重试 / 重新打开应用后都从已下载字节继续；
 * - 线路选择：'auto' 按启动测速排名自动选线并允许失败换线；指定线路 id 时严格只走该线路；
 * - SHA-256 校验；分片合并完成后自动清理临时分片，不留残留文件。
 */
export class DownloadManager {
  private static ctx: common.UIAbilityContext | null = null;
  private static items: DownloadItem[] = [];
  private static tokens: Map<string, AttemptToken> = new Map();
  private static canceled: Set<string> = new Set();
  private static persistTimer: number = -1;
  /** 下载记录持久化文件名（放在 downloads 目录内，删除文件时会跳过它） */
  private static readonly TASKS_FILE: string = '.tasks.json';
  /** 界面监听回调：列表变化时触发 */
  static onUpdate: (items: DownloadItem[]) => void = () => {
  };
  /** 线路健康状态变化回调（手动测速时触发） */
  static onHealthUpdate: (h: MirrorHealth) => void = () => {
  };

  static init(ctx: common.UIAbilityContext): void {
    DownloadManager.ctx = ctx;
    DownloadManager.loadTasks();
  }

  private static tasksPath(): string {
    return DownloadManager.ensureDir() + '/' + DownloadManager.TASKS_FILE;
  }

  /** 启动时恢复下载记录并接管沙箱里遗留的文件，保证每条记录都能在界面里删除 */
  private static loadTasks(): void {
    DownloadManager.items = [];
    const dir: string = DownloadManager.ensureDir();
    const file: string = DownloadManager.tasksPath();
    try {
      if (fs.accessSync(file)) {
        const text: string = fs.readTextSync(file);
        if (text !== '') {
          const arr: DownloadItem[] = JSON.parse(text) as DownloadItem[];
          if (arr !== null && arr !== undefined) {
            for (let i = 0; i < arr.length; i++) {
              const raw: DownloadItem = arr[i];
              const it: DownloadItem = DownloadManager.sanitize(raw);
              if (it.id === '') {
                continue;
              }
              if (it.status === 'running' || it.status === 'waiting' || it.status === 'verifying') {
                it.status = 'failed';
                it.speed = 0;
                it.error = '上次退出时下载中断，已保留已下载部分，可点「继续 / 重试」续传';
              } else if (it.status === 'done' && (it.filePath === '' || !fs.accessSync(it.filePath))) {
                it.status = 'failed';
                it.speed = 0;
                it.filePath = '';
                it.error = '沙箱中找不到该文件，可能已被清理，可重新下载';
              }
              DownloadManager.items.push(it);
            }
          }
        }
      }
    } catch (e) {
      // 记录文件损坏时忽略，继续扫描沙箱遗留文件
    }
    // 扫描 downloads 目录：没有对应记录的遗留文件也列出来，方便用户导出或删除
    try {
      const names: string[] = fs.listFileSync(dir);
      for (let i = 0; i < names.length; i++) {
        const name: string = names[i];
        if (name === DownloadManager.TASKS_FILE || name === PARTS_DIR_NAME) {
          continue;
        }
        const full: string = dir + '/' + name;
        let isFile: boolean = false;
        try {
          isFile = fs.statSync(full).isFile();
        } catch (e2) {
          isFile = false;
        }
        if (!isFile) {
          continue;
        }
        let exists: boolean = false;
        for (let j = 0; j < DownloadManager.items.length; j++) {
          if (DownloadManager.items[j].filePath === full) {
            exists = true;
            break;
          }
        }
        if (exists) {
          continue;
        }
        let size: number = 0;
        let mtime: number = Date.now();
        try {
          const st: fs.Stat = fs.statSync(full);
          size = st.size;
          mtime = st.mtime * 1000;
        } catch (e3) {
          size = 0;
        }
        DownloadManager.items.push({
          id: 'orphan-' + Date.now().toString() + '-' + i.toString(),
          repoFullName: '沙箱遗留文件',
          tag: '',
          assetName: name,
          url: '',
          size: size,
          total: size,
          digest: '',
          filePath: full,
          received: size,
          speed: 0,
          status: 'done',
          mirrorId: '',
          mirrorName: '',
          attempts: 0,
          selection: '',
          resumedBytes: 0,
          verified: false,
          error: '',
          createdAt: mtime
        });
      }
    } catch (e) {
      // 目录为空或读取失败
    }
    // 清理没有对应任务的断点分片目录（例如旧版本或任务记录已丢失留下的分片）
    try {
      const partsRoot: string = dir + '/' + PARTS_DIR_NAME;
      if (fs.accessSync(partsRoot)) {
        const subDirs: string[] = fs.listFileSync(partsRoot);
        for (let i = 0; i < subDirs.length; i++) {
          const sub: string = subDirs[i];
          let known: boolean = false;
          for (let j = 0; j < DownloadManager.items.length; j++) {
            if (DownloadManager.items[j].id === sub) {
              known = true;
              break;
            }
          }
          if (!known) {
            DownloadManager.deleteDirRecursive(partsRoot + '/' + sub);
          }
        }
      }
    } catch (e) {
      // 忽略分片目录清理失败
    }
  }

  private static sanitize(raw: DownloadItem): DownloadItem {
    return {
      id: raw.id !== undefined && raw.id !== null ? raw.id : '',
      repoFullName: raw.repoFullName !== undefined && raw.repoFullName !== null ? raw.repoFullName : '',
      tag: raw.tag !== undefined && raw.tag !== null ? raw.tag : '',
      assetName: raw.assetName !== undefined && raw.assetName !== null ? raw.assetName : '',
      url: raw.url !== undefined && raw.url !== null ? raw.url : '',
      size: raw.size !== undefined && raw.size !== null ? raw.size : 0,
      total: raw.total !== undefined && raw.total !== null ? raw.total : 0,
      digest: raw.digest !== undefined && raw.digest !== null ? raw.digest : '',
      filePath: raw.filePath !== undefined && raw.filePath !== null ? raw.filePath : '',
      received: raw.received !== undefined && raw.received !== null ? raw.received : 0,
      speed: 0,
      status: raw.status !== undefined && raw.status !== null ? raw.status : 'failed',
      mirrorId: raw.mirrorId !== undefined && raw.mirrorId !== null ? raw.mirrorId : '',
      mirrorName: raw.mirrorName !== undefined && raw.mirrorName !== null ? raw.mirrorName : '',
      attempts: raw.attempts !== undefined && raw.attempts !== null ? raw.attempts : 0,
      selection: raw.selection !== undefined && raw.selection !== null ? raw.selection : 'auto',
      resumedBytes: raw.resumedBytes !== undefined && raw.resumedBytes !== null ? raw.resumedBytes : 0,
      verified: raw.verified === true,
      error: raw.error !== undefined && raw.error !== null ? raw.error : '',
      createdAt: raw.createdAt !== undefined && raw.createdAt !== null ? raw.createdAt : Date.now()
    };
  }

  private static deleteDirRecursive(path: string): void {
    try {
      if (!fs.accessSync(path)) {
        return;
      }
      const st: fs.Stat = fs.statSync(path);
      if (st.isDirectory()) {
        const names: string[] = fs.listFileSync(path);
        for (let i = 0; i < names.length; i++) {
          DownloadManager.deleteDirRecursive(path + '/' + names[i]);
        }
        fs.rmdirSync(path);
      } else {
        fs.unlinkSync(path);
      }
    } catch (e) {
      // 忽略单个文件删除失败
    }
  }

  /** 延迟合并写入，避免下载进度刷新时频繁写盘 */
  private static schedulePersist(): void {
    if (DownloadManager.persistTimer !== -1) {
      return;
    }
    DownloadManager.persistTimer = setTimeout(() => {
      DownloadManager.persistTimer = -1;
      DownloadManager.writeTasks();
    }, 400);
  }

  /** 立即把当前记录列表写入下载目录的 .tasks.json */
  private static writeTasks(): void {
    try {
      const file: string = DownloadManager.tasksPath();
      const f: fs.File = fs.openSync(file, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(f.fd, JSON.stringify(DownloadManager.items));
      } finally {
        fs.closeSync(f);
      }
    } catch (e) {
      // 写入失败不影响下载本身
    }
  }

  static getDir(): string {
    const c: common.UIAbilityContext | null = DownloadManager.ctx;
    if (c === null) {
      return '';
    }
    return c.filesDir + '/downloads';
  }

  private static ensureDir(): string {
    const dir: string = DownloadManager.getDir();
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
    } catch (e) {
      // 目录已存在
    }
    return dir;
  }

  private static partDirOf(item: DownloadItem): string {
    return DownloadManager.ensureDir() + '/' + PARTS_DIR_NAME + '/' + item.id;
  }

  private static partPath(partDir: string, index: number): string {
    return partDir + '/seg_' + index.toString() + '.part';
  }

  private static cloneItem(it: DownloadItem): DownloadItem {
    return {
      id: it.id,
      repoFullName: it.repoFullName,
      tag: it.tag,
      assetName: it.assetName,
      url: it.url,
      size: it.size,
      total: it.total,
      digest: it.digest,
      filePath: it.filePath,
      received: it.received,
      speed: it.speed,
      status: it.status,
      mirrorId: it.mirrorId,
      mirrorName: it.mirrorName,
      attempts: it.attempts,
      selection: it.selection,
      resumedBytes: it.resumedBytes,
      verified: it.verified,
      error: it.error,
      createdAt: it.createdAt
    };
  }

  static snapshot(): DownloadItem[] {
    const out: DownloadItem[] = [];
    for (let i = 0; i < DownloadManager.items.length; i++) {
      out.push(DownloadManager.cloneItem(DownloadManager.items[i]));
    }
    return out;
  }

  private static notify(): void {
    DownloadManager.schedulePersist();
    DownloadManager.onUpdate(DownloadManager.snapshot());
  }

  private static find(id: string): DownloadItem | null {
    for (let i = 0; i < DownloadManager.items.length; i++) {
      if (DownloadManager.items[i].id === id) {
        return DownloadManager.items[i];
      }
    }
    return null;
  }

  /**
   * 新任务入队并立即开始。
   * selection：'auto' 表示按启动测速结果自动选线；也可以传具体线路 id（严格使用该线路）。
   */
  static start(repoFullName: string, tag: string, assetName: string, url: string, size: number,
    digest: string, selection: string): void {
    const id: string = Date.now().toString() + '-' + Math.floor(Math.random() * 100000).toString();
    const item: DownloadItem = {
      id: id,
      repoFullName: repoFullName,
      tag: tag,
      assetName: assetName,
      url: url,
      size: size,
      total: size,
      digest: digest,
      filePath: '',
      received: 0,
      speed: 0,
      status: 'waiting',
      mirrorId: '',
      mirrorName: '',
      attempts: 0,
      selection: selection,
      resumedBytes: 0,
      verified: false,
      error: '',
      createdAt: Date.now()
    };
    DownloadManager.items.unshift(item);
    DownloadManager.notify();
    DownloadManager.run(item);
  }

  /** 当前任务在磁盘上已下载的字节数（所有分片之和） */
  private static partsBytes(item: DownloadItem): number {
    const partDir: string = DownloadManager.partDirOf(item);
    let total: number = 0;
    try {
      if (fs.accessSync(partDir)) {
        const names: string[] = fs.listFileSync(partDir);
        for (let i = 0; i < names.length; i++) {
          if (names[i].endsWith('.part')) {
            total += fs.statSync(partDir + '/' + names[i]).size;
          }
        }
      }
    } catch (e) {
      total = 0;
    }
    return total;
  }

  /** 删除某任务的全部分片与分片目录 */
  private static cleanupParts(item: DownloadItem): void {
    const partDir: string = DownloadManager.partDirOf(item);
    try {
      if (fs.accessSync(partDir)) {
        const names: string[] = fs.listFileSync(partDir);
        for (let i = 0; i < names.length; i++) {
          try {
            fs.unlinkSync(partDir + '/' + names[i]);
          } catch (e) {
            // 忽略单个分片删除失败
          }
        }
        fs.rmdirSync(partDir);
      }
    } catch (e) {
      // 清理失败不影响后续流程
    }
  }

  private static abortToken(token: AttemptToken, reason: string): void {
    if (!token.aborted) {
      token.aborted = true;
      token.reason = reason;
    }
    for (let i = 0; i < token.failers.length; i++) {
      try {
        token.failers[i]('已中止');
      } catch (e) {
        // 忽略
      }
    }
    for (let i = 0; i < token.reqs.length; i++) {
      try {
        token.reqs[i].destroy();
      } catch (e) {
        // 忽略
      }
    }
    token.reqs = [];
    token.failers = [];
  }

  private static planSegments(total: number, allowMulti: boolean): SegmentPlan[] {
    const segs: SegmentPlan[] = [];
    if (total <= 0) {
      segs.push({ index: 0, start: 0, end: -1, length: -1 });
      return segs;
    }
    let count: number = 1;
    if (allowMulti && total >= MULTI_SEGMENT_MIN) {
      count = MAX_SEGMENTS;
      const minCount: number = Math.ceil(total / (512 * 1024));
      if (count > minCount) {
        count = minCount;
      }
    }
    const segLen: number = Math.ceil(total / count);
    for (let i = 0; i < count; i++) {
      const start: number = i * segLen;
      if (start >= total) {
        break;
      }
      let end: number = start + segLen - 1;
      if (end > total - 1) {
        end = total - 1;
      }
      segs.push({ index: i, start: start, end: end, length: end - start + 1 });
    }
    return segs;
  }

  private static async run(item: DownloadItem): Promise<void> {
    DownloadManager.canceled.delete(item.id);
    let lastError: string = '';
    let tried: number = 0;
    let switched: boolean = false;
    while (true) {
      switched = false;
      if (DownloadManager.canceled.has(item.id)) {
        return;
      }
      const settings: Settings = SettingsStore.get();
      const health: MirrorHealth[] = HealthStore.snapshot();
      const order: MirrorDef[] = MirrorTester.orderForSelection(settings, health, item.selection);
      for (let i = 0; i < order.length; i++) {
        if (DownloadManager.canceled.has(item.id)) {
          return;
        }
        const m: MirrorDef = order[i];
        tried++;
        item.attempts = tried;
        item.mirrorId = m.id;
        item.mirrorName = m.name;
        item.status = 'running';
        item.error = '';
        item.speed = 0;
        const existing: number = DownloadManager.partsBytes(item);
        item.resumedBytes = existing;
        item.received = existing;
        DownloadManager.notify();

        const token: AttemptToken = { aborted: false, reason: '', reqs: [], failers: [] };
        DownloadManager.tokens.set(item.id, token);
        try {
          const savedPath: string = await DownloadManager.downloadWithMirror(item, m, token);
          DownloadManager.tokens.delete(item.id);
          if (DownloadManager.canceled.has(item.id)) {
            return;
          }
          if (token.aborted) {
            throw new Error('已中止');
          }
          // downloadWithMirror 已把分片合并到最终文件
          item.filePath = savedPath;
          item.speed = 0;
          if (item.digest !== '') {
            item.status = 'verifying';
            DownloadManager.notify();
            const ok: boolean = await DownloadManager.verify(savedPath, item.digest);
            item.verified = ok;
            if (!ok) {
              try {
                fs.unlinkSync(savedPath);
              } catch (e) {
                // 忽略
              }
              throw new Error('SHA-256 校验失败，已删除损坏的文件，将重新下载');
            }
          } else {
            item.verified = false;
          }
          if (DownloadManager.canceled.has(item.id)) {
            return;
          }
          item.status = 'done';
          item.speed = 0;
          DownloadManager.notify();
          return;
        } catch (e) {
          DownloadManager.tokens.delete(item.id);
          if (DownloadManager.canceled.has(item.id)) {
            DownloadManager.cleanupParts(item);
            return;
          }
          if (token.aborted && token.reason === 'switch') {
            // 用户主动换了线路：保留已下载的分片，按新的选择重新开始
            switched = true;
            break;
          }
          const err = e as Error;
          if (token.aborted && token.reason === 'stall') {
            lastError = '线路 ' + m.name + ' 超过 ' + Math.floor(STALL_TIMEOUT / 1000).toString() + ' 秒无数据，已中止';
          } else {
            lastError = err.message === undefined ? '未知错误' : err.message;
          }
          item.speed = 0;
          // 只有自动选线模式才会继续尝试下一条线路；指定线路严格只用一条，失败即停止
          if (order.length > 1) {
            item.status = 'waiting';
            DownloadManager.notify();
          }
        }
      }
      if (switched) {
        continue;
      }
      break;
    }
    if (DownloadManager.canceled.has(item.id)) {
      return;
    }
    item.status = 'failed';
    item.speed = 0;
    const triedText: string = tried > 0 ? tried.toString() : '0';
    item.error = item.selection === 'auto' && SettingsStore.get().autoMode
      ? '已尝试 ' + triedText + ' 条线路均失败。最后错误：' + lastError + '（已下载的部分会保留，重试时继续续传）'
      : '下载失败：' + lastError + '（已下载的部分会保留，重试或换线路时继续续传）';
    DownloadManager.notify();
  }

  private static async verify(path: string, digest: string): Promise<boolean> {
    let expected: string = digest.toLowerCase().trim();
    if (expected.startsWith('sha256:')) {
      expected = expected.substring(7);
    }
    if (expected === '') {
      return true;
    }
    try {
      const actual: string = await hash.hash(path, 'sha256');
      return actual.toLowerCase() === expected;
    } catch (e) {
      return false;
    }
  }

  /** 用指定线路把文件下载到最终路径（分片 + 断点续传 + 合并），返回最终文件路径 */
  private static async downloadWithMirror(item: DownloadItem, m: MirrorDef, token: AttemptToken): Promise<string> {
    const target: string = MirrorTester.rewrite(item.url, m);
    const dir: string = DownloadManager.ensureDir();
    const finalPath: string = dir + '/' + safeFileName(item.assetName);
    const partDir: string = dir + '/' + PARTS_DIR_NAME + '/' + item.id;
    try {
      if (!fs.accessSync(partDir)) {
        fs.mkdirSync(partDir, true);
      }
    } catch (e) {
      // 目录已存在
    }
    const total: number = item.size > 0 ? item.size : 0;
    // 只有「直连 GitHub + 支持 Range（206）」才启用 3 段并发；
    // 第三方加速代理一律单连接整文件下载：很多代理限制并发/大 Range 会一直不吐数据直到超时（错误码 2300028）
    const mh: MirrorHealth | undefined = HealthStore.get(m.id);
    const allowMulti: boolean = m.id === 'direct' && (mh === undefined ? true : mh.rangeOk);
    const segs: SegmentPlan[] = DownloadManager.planSegments(total, allowMulti);
    const written: number[] = [];
    const pending: Promise<void>[] = [];
    let lastActivity: number = Date.now();
    let lastSpeedTime: number = Date.now();
    let lastNotify: number = 0;

    for (let i = 0; i < segs.length; i++) {
      const seg: SegmentPlan = segs[i];
      const p: string = DownloadManager.partPath(partDir, seg.index);
      let have: number = 0;
      try {
        if (fs.accessSync(p)) {
          have = fs.statSync(p).size;
        }
      } catch (e) {
        have = 0;
      }
      if (seg.length >= 0) {
        if (have > seg.length) {
          try {
            fs.unlinkSync(p);
          } catch (e) {
            // 忽略
          }
          have = 0;
        }
      } else {
        // 大小未知的文件无法断点续传，重新下载
        try {
          if (fs.accessSync(p)) {
            fs.unlinkSync(p);
          }
        } catch (e) {
          // 忽略
        }
        have = 0;
      }
      written.push(have);
    }

    let lastSpeedBytes: number = sumNumbers(written);
    item.received = lastSpeedBytes;

    const update = (segIndex: number, size: number): void => {
      written[segIndex] = size;
      const now: number = Date.now();
      const sum: number = sumNumbers(written);
      item.received = sum;
      if (now - lastSpeedTime >= 500) {
        const delta: number = sum - lastSpeedBytes;
        item.speed = delta > 0 ? Math.floor(delta * 1000 / (now - lastSpeedTime)) : 0;
        lastSpeedBytes = sum;
        lastSpeedTime = now;
      }
      if (now - lastNotify >= 200) {
        lastNotify = now;
        DownloadManager.notify();
      }
    };
    const onActivity = (): void => {
      lastActivity = Date.now();
    };

    for (let i = 0; i < segs.length; i++) {
      const seg: SegmentPlan = segs[i];
      if (seg.length >= 0 && written[i] >= seg.length) {
        continue;
      }
      const p: string = DownloadManager.partPath(partDir, seg.index);
      pending.push(DownloadManager.fetchSegment(item, m, seg, target, p, token, written[i], update, onActivity));
    }

    const watchdog = setInterval(() => {
      if (Date.now() - lastActivity > STALL_TIMEOUT) {
        DownloadManager.abortToken(token, 'stall');
      }
    }, 2000);

    try {
      await Promise.all(pending);
    } catch (e) {
      clearInterval(watchdog);
      DownloadManager.abortToken(token, token.reason === 'switch' || token.reason === 'stall' ? token.reason : (token.reason === 'cancel' ? 'cancel' : 'error'));
      if (token.reason === 'switch') {
        throw new Error('已切换线路');
      }
      if (token.reason === 'stall') {
        throw new Error('线路 ' + m.name + ' 长时间无数据，已中止');
      }
      const err = e as Error;
      throw new Error(err.message === undefined ? '下载中断' : err.message);
    }
    clearInterval(watchdog);
    if (token.aborted) {
      if (token.reason === 'switch') {
        throw new Error('已切换线路');
      }
      if (token.reason === 'stall') {
        throw new Error('线路 ' + m.name + ' 长时间无数据，已中止');
      }
      throw new Error('已取消');
    }

    // 合并分片到最终文件
    await DownloadManager.mergeParts(segs, partDir, finalPath);
    item.received = total > 0 ? total : fs.statSync(finalPath).size;
    item.total = item.received;
    item.speed = 0;
    DownloadManager.notify();
    return finalPath;
  }

  private static delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  /**
   * 发起一次流式 HTTP 请求，收到数据块立刻回调 onChunk（不等待 Promise 解析，HarmonyOS 的 requestInStream 要到响应结束才 resolve）。
   * 只识别 200/206 与 text/html 错误页；用于小块 Range 下载或整文件流式下载。
   */
  private static requestChunkStream(url: string, header: Record<string, string>, token: AttemptToken,
    onChunk: (chunk: ArrayBuffer) => void, onActivity: () => void): Promise<ChunkOutcome> {
    return new Promise<ChunkOutcome>((resolve: (r: ChunkOutcome) => void, reject: (reason: Error) => void) => {
      const reqObj: http.HttpRequest = http.createHttp();
      token.reqs.push(reqObj);
      let done: boolean = false;
      let ended: boolean = false;
      let status: number = 0;
      let bytes: number = 0;
      let contentType: string = '';

      const cleanup = (): void => {
        try {
          reqObj.destroy();
        } catch (e) {
          // 忽略
        }
      };
      const failReq = (msg: string): void => {
        if (done) {
          return;
        }
        done = true;
        cleanup();
        reject(new Error(msg));
      };
      const succeedReq = (): void => {
        if (done) {
          return;
        }
        done = true;
        cleanup();
        resolve({ code: status === 0 ? 206 : status, bytes: bytes });
      };

      reqObj.on('headersReceive', (headerObj: Object) => {
        if (done) {
          return;
        }
        const h: Record<string, Object> = headerObj as Record<string, Object>;
        let ct: Object | undefined = h['content-type'];
        if (ct === undefined) {
          ct = h['Content-Type'];
        }
        if (typeof ct === 'string') {
          contentType = ct.toLowerCase();
          if (contentType.indexOf('text/html') >= 0) {
            failReq('HTTP 错误页（线路返回了网页而不是文件）');
          }
        }
      });

      reqObj.on('dataReceive', (chunk: ArrayBuffer) => {
        if (done) {
          return;
        }
        onActivity();
        bytes += chunk.byteLength;
        try {
          onChunk(chunk);
        } catch (e) {
          const err = e as Error;
          failReq(err.message === undefined ? '写入分片文件失败，请检查存储空间' : err.message);
        }
      });

      reqObj.on('dataEnd', () => {
        if (done) {
          return;
        }
        onActivity();
        ended = true;
        succeedReq();
      });

      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: header,
        connectTimeout: 10000,
        readTimeout: 20000,
        usingCache: false
      };
      reqObj.requestInStream(url, options).then((code: number) => {
        if (done) {
          return;
        }
        status = code;
        if (code !== 200 && code !== 206) {
          failReq('HTTP ' + code.toString());
          return;
        }
        if (ended) {
          succeedReq();
        }
      }).catch((err: BusinessError) => {
        if (done) {
          return;
        }
        const codeText: string = err.code ? err.code.toString() : '未知';
        failReq('错误码 ' + codeText);
      });
    });
  }

  /**
   * 下载一个分片（断点续传 + 小块 Range）。
   * - 支持 Range 的线路：每次只请求 1MB 的 Range 小块，收到数据立刻追加写入；中途断线会从已写入的字节处自动续传重试；
   * - 不支持 Range（返回 200）或文件大小未知的线路：单连接整文件流式下载；
   */
  private static async fetchSegment(item: DownloadItem, m: MirrorDef, seg: SegmentPlan, url: string,
    partPath: string, token: AttemptToken, have: number,
    onBytes: (segIndex: number, size: number) => void, onActivity: () => void): Promise<void> {
    let fileObj: fs.File | null = null;
    let writtenLocal: number = have;
    try {
      fileObj = fs.openSync(partPath, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.APPEND);
    } catch (e) {
      throw new Error('无法创建分片文件，请检查存储空间');
    }

    const mh: MirrorHealth | undefined = HealthStore.get(m.id);
    const fullStream: boolean = seg.length < 0 || (mh !== undefined && !mh.rangeOk);

    try {
      if (fullStream) {
        // 整文件流式下载：先清空分片，从头写入
        try {
          if (fileObj !== null) {
            fs.closeSync(fileObj.fd);
          }
        } catch (e) {
          // 忽略
        }
        fileObj = null;
        try {
          fs.truncateSync(partPath, 0);
        } catch (e) {
          // 忽略
        }
        fileObj = fs.openSync(partPath, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.APPEND);
        writtenLocal = 0;
        onBytes(seg.index, 0);
        const header: Record<string, string> = {
          'User-Agent': 'KomiStore-Harmony/1.0',
          'Accept': '*/*',
          'Accept-Encoding': 'identity'
        };
        await DownloadManager.requestChunkStream(url, header, token, (chunk: ArrayBuffer) => {
          if (fileObj === null) {
            throw new Error('分片文件未打开');
          }
          const remain: number = seg.length - writtenLocal;
          if (seg.length >= 0 && remain <= 0) {
            throw new Error('__DONE__');
          }
          let data: ArrayBuffer = chunk;
          if (seg.length >= 0 && data.byteLength > remain) {
            data = data.slice(0, remain);
          }
          if (data.byteLength > 0) {
            fs.writeSync(fileObj.fd, data);
            writtenLocal += data.byteLength;
            onBytes(seg.index, writtenLocal);
          }
          if (seg.length >= 0 && writtenLocal >= seg.length) {
            throw new Error('__DONE__');
          }
        }, onActivity);
        if (seg.length >= 0 && writtenLocal < seg.length) {
          throw new Error('数据不完整（' + writtenLocal.toString() + '/' + seg.length.toString() + '）');
        }
        if (writtenLocal <= 0) {
          throw new Error('未收到数据');
        }
        return;
      }

      // 小块 Range 下载：每次 1MB，收到多少写多少，失败自动从已写入处续传
      let fails: number = 0;
      while (writtenLocal < seg.length) {
        if (token.aborted) {
          throw new Error('已中止');
        }
        const reqStart: number = seg.start + writtenLocal;
        let reqEnd: number = reqStart + CHUNK_SIZE - 1;
        if (reqEnd > seg.end) {
          reqEnd = seg.end;
        }
        const expected: number = reqEnd - reqStart + 1;
        const startWritten: number = writtenLocal;
        let got: number = 0;
        const header: Record<string, string> = {
          'User-Agent': 'KomiStore-Harmony/1.0',
          'Accept': '*/*',
          'Accept-Encoding': 'identity',
          'Range': 'bytes=' + reqStart.toString() + '-' + reqEnd.toString()
        };
        try {
          const outcome: ChunkOutcome = await DownloadManager.requestChunkStream(url, header, token,
            (chunk: ArrayBuffer) => {
              if (fileObj === null) {
                throw new Error('分片文件未打开');
              }
              const remain: number = seg.length - writtenLocal;
              if (remain <= 0) {
                throw new Error('__DONE__');
              }
              let data: ArrayBuffer = chunk;
              if (data.byteLength > remain) {
                data = data.slice(0, remain);
              }
              if (data.byteLength > 0) {
                fs.writeSync(fileObj.fd, data);
                got += data.byteLength;
                writtenLocal += data.byteLength;
                onBytes(seg.index, writtenLocal);
              }
              if (writtenLocal >= seg.length) {
                throw new Error('__DONE__');
              }
            }, onActivity);
          if (outcome.code !== 200 && outcome.code !== 206) {
            throw new Error('HTTP ' + outcome.code.toString());
          }
          if (got < expected) {
            if (writtenLocal > startWritten && fails < 8) {
              fails++;
              await DownloadManager.delay(400);
              continue;
            }
            throw new Error('数据不完整（' + got.toString() + '/' + expected.toString() + '）');
          }
          fails = 0;
        } catch (e) {
          const err = e as Error;
          const msg: string = err.message === undefined ? '下载中断' : err.message;
          if (msg === '__DONE__') {
            return;
          }
          if (token.aborted) {
            throw new Error('已中止');
          }
          const progressed: boolean = writtenLocal > startWritten;
          if (msg.startsWith('错误码') && progressed && fails < 8) {
            // 这一块已经下了一部分：保留已写入数据，稍后从断点继续同一块
            fails++;
            await DownloadManager.delay(400);
            continue;
          }
          if (msg.startsWith('错误码')) {
            throw new Error('线路 ' + m.name + ' 下载中断（' + msg + '）');
          }
          throw new Error('线路 ' + m.name + ' ' + msg);
        }
      }
    } catch (e) {
      const err = e as Error;
      const msg: string = err.message === undefined ? '下载中断' : err.message;
      if (msg === '__DONE__') {
        return;
      }
      if (token.aborted) {
        throw new Error('已中止');
      }
      throw new Error(msg.startsWith('线路 ') ? msg : '线路 ' + m.name + ' ' + msg);
    } finally {
      if (fileObj !== null) {
        try {
          fs.closeSync(fileObj.fd);
        } catch (e) {
          // 忽略
        }
      }
    }
  }
  /** 把所有分片按顺序合并成最终文件，成功后删除全部分片与临时目录 */
  private static async mergeParts(segs: SegmentPlan[], partDir: string, finalPath: string): Promise<void> {
    const outFile: fs.File = fs.openSync(finalPath, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    try {
      for (let i = 0; i < segs.length; i++) {
        const p: string = DownloadManager.partPath(partDir, segs[i].index);
        if (!fs.accessSync(p)) {
          throw new Error('分片文件缺失，无法合并');
        }
        const inFile: fs.File = fs.openSync(p, fs.OpenMode.READ_ONLY);
        try {
          while (true) {
            const buf: ArrayBuffer = new ArrayBuffer(COPY_BUFFER_SIZE);
            const n: number = fs.readSync(inFile.fd, buf);
            if (n <= 0) {
              break;
            }
            const out: ArrayBuffer = n === COPY_BUFFER_SIZE ? buf : buf.slice(0, n);
            fs.writeSync(outFile.fd, out);
          }
        } finally {
          try {
            fs.closeSync(inFile.fd);
          } catch (e) {
            // 忽略
          }
        }
      }
    } finally {
      try {
        fs.closeSync(outFile.fd);
      } catch (e) {
        // 忽略
      }
    }
    // 合并完成：删除临时分片，避免残留占用空间
    const dummy: DownloadItem = {
      id: partDir.substring(partDir.lastIndexOf('/') + 1),
      repoFullName: '', tag: '', assetName: '', url: '', size: 0, total: 0, digest: '', filePath: '',
      received: 0, speed: 0, status: 'done', mirrorId: '', mirrorName: '', attempts: 0,
      selection: '', resumedBytes: 0, verified: false, error: '', createdAt: 0
    };
    DownloadManager.cleanupParts(dummy);
  }

  /** 取消一个任务：中止请求并清理已下载分片 */
  static cancel(id: string): void {
    DownloadManager.canceled.add(id);
    const token: AttemptToken | undefined = DownloadManager.tokens.get(id);
    if (token !== undefined) {
      DownloadManager.abortToken(token, 'cancel');
    }
    const it: DownloadItem | null = DownloadManager.find(id);
    if (it !== null) {
      DownloadManager.cleanupParts(it);
      if (it.status !== 'done') {
        it.status = 'canceled';
        it.speed = 0;
        it.error = '';
        DownloadManager.notify();
      }
    }
  }

  /** 删除任务在沙箱中的成品文件（如果存在） */
  private static deleteFinalFile(it: DownloadItem): void {
    if (it.filePath === '') {
      return;
    }
    try {
      if (fs.accessSync(it.filePath)) {
        fs.unlinkSync(it.filePath);
      }
    } catch (e) {
      // 忽略删除失败
    }
    it.filePath = '';
  }

  /** 删除一条下载记录：进行中的任务先取消；同时删除沙箱里的分片和已下载完成的文件 */
  static remove(id: string): void {
    const it: DownloadItem | null = DownloadManager.find(id);
    if (it === null) {
      return;
    }
    if (it.status === 'running' || it.status === 'waiting' || it.status === 'verifying') {
      DownloadManager.cancel(id);
    } else {
      DownloadManager.cleanupParts(it);
    }
    DownloadManager.deleteFinalFile(it);
    const rest: DownloadItem[] = [];
    for (let i = 0; i < DownloadManager.items.length; i++) {
      if (DownloadManager.items[i].id !== id) {
        rest.push(DownloadManager.items[i]);
      }
    }
    DownloadManager.items = rest;
    DownloadManager.notify();
  }

  /** 重试失败的下载：保留已下载分片，从断点继续 */
  static retry(id: string): void {
    const it: DownloadItem | null = DownloadManager.find(id);
    if (it === null) {
      return;
    }
    if (it.status === 'running' || it.status === 'waiting' || it.status === 'verifying') {
      return;
    }
    it.status = 'waiting';
    it.speed = 0;
    it.error = '';
    it.attempts = 0;
    it.verified = false;
    DownloadManager.notify();
    DownloadManager.run(it);
  }

  /**
   * 下载过程中更换线路 / 换回自动选线：
   * 中止当前线路的请求但保留已下载分片，立即用新选择的线路从断点继续。
   */
  static switchMirror(id: string, selection: string): void {
    const it: DownloadItem | null = DownloadManager.find(id);
    if (it === null || it.status === 'done') {
      return;
    }
    it.selection = selection;
    const token: AttemptToken | undefined = DownloadManager.tokens.get(id);
    if (token !== undefined && !token.aborted) {
      it.error = '';
      it.speed = 0;
      DownloadManager.notify();
      DownloadManager.abortToken(token, 'switch');
      return;
    }
    // 任务不在进行中（失败/取消）：保留分片，直接按新线路继续
    if (it.status === 'failed' || it.status === 'canceled') {
      DownloadManager.canceled.delete(id);
      it.status = 'waiting';
      it.error = '';
      it.speed = 0;
      it.attempts = 0;
      it.verified = false;
      DownloadManager.notify();
      DownloadManager.run(it);
    }
  }

  /** 清除全部下载：取消全部任务并删除沙箱中的成品文件、分片与下载记录 */
  static removeAll(): void {
    const current: DownloadItem[] = DownloadManager.items.slice();
    for (let i = 0; i < current.length; i++) {
      const it: DownloadItem = current[i];
      DownloadManager.canceled.add(it.id);
      const token: AttemptToken | undefined = DownloadManager.tokens.get(it.id);
      if (token !== undefined) {
        DownloadManager.abortToken(token, 'clear_all');
      }
      DownloadManager.cleanupParts(it);
      DownloadManager.deleteFinalFile(it);
    }
    DownloadManager.items = [];
    DownloadManager.notify();
  }

  /** 清理已结束（完成 / 失败 / 取消）的记录，并同时删除它们在沙箱里的成品文件和分片 */
  static clearFinished(): void {
    const rest: DownloadItem[] = [];
    for (let i = 0; i < DownloadManager.items.length; i++) {
      const it: DownloadItem = DownloadManager.items[i];
      const active: boolean = it.status === 'running' || it.status === 'waiting' || it.status === 'verifying';
      if (active) {
        rest.push(it);
      } else {
        DownloadManager.cleanupParts(it);
        DownloadManager.deleteFinalFile(it);
      }
    }
    DownloadManager.items = rest;
    DownloadManager.notify();
  }

  /**
   * 把下载完成的文件导出到用户选择的位置（系统文件保存面板）。
   * 返回 true 表示已导出，false 表示用户取消。
   */
  static async exportFile(id: string, ctx: common.UIAbilityContext): Promise<boolean> {
    const it: DownloadItem | null = DownloadManager.find(id);
    if (it === null || it.filePath === '') {
      throw new Error('文件不存在或尚未下载完成');
    }
    if (!fs.accessSync(it.filePath)) {
      throw new Error('沙箱中找不到该文件，请重新下载');
    }
    const opts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    opts.newFileNames = [safeFileName(it.assetName)];
    const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
    const uris: string[] = await docPicker.save(opts);
    if (uris === undefined || uris === null || uris.length === 0) {
      return false;
    }
    const destFile: fs.File = fs.openSync(uris[0], fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    try {
      fs.copyFileSync(it.filePath, destFile.fd);
    } finally {
      fs.closeSync(destFile);
    }
    return true;
  }
}