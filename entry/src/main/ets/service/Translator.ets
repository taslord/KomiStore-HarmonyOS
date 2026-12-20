import { Http, HttpTextResult } from './Http';

interface MyMemoryData {
  translatedText?: string;
  match?: number;
}

interface MyMemoryResp {
  responseData?: MyMemoryData;
  responseStatus?: number;
  quotaFinished?: boolean;
  responseDetails?: string;
}

/** 每一段发送给翻译接口的最大字符数（MyMemory 限制约 500 字节） */
const MAX_CHUNK: number = 420;
/** 并发翻译的段数 */
const TRANSLATE_WORKERS: number = 3;

/**
 * README 自动翻译：调用免费的 MyMemory 翻译接口，把英文等外语说明翻译成简体中文。
 * 结果按「仓库名 + 原文长度」缓存在内存里，同一仓库再次打开无需重复翻译。
 */
export class Translator {
  private static cache: Map<string, string> = new Map();

  static cacheKey(repoFullName: string, text: string): string {
    return repoFullName + '|' + text.length.toString();
  }

  static getCached(key: string): string {
    const v: string | undefined = Translator.cache.get(key);
    return v === undefined ? '' : v;
  }

  static putCached(key: string, value: string): void {
    Translator.cache.set(key, value);
  }

  /** 判断一段文字是否已经以中文为主（中文说明无需再翻译） */
  static isMostlyChinese(text: string): boolean {
    let cjk: number = 0;
    let latin: number = 0;
    for (let i = 0; i < text.length; i++) {
      const c: number = text.charCodeAt(i);
      if (c >= 0x4E00 && c <= 0x9FFF) {
        cjk++;
      } else if ((c >= 65 && c <= 90) || (c >= 97 && c <= 122)) {
        latin++;
      }
    }
    return cjk > 0 && cjk * 2 >= latin;
  }

  /** 把长文按换行与长度切成适合接口的小段，保留段落结构 */
  private static splitChunks(text: string): string[] {
    const chunks: string[] = [];
    const lines: string[] = text.split('\n');
    let cur: string = '';
    for (let i = 0; i < lines.length; i++) {
      let line: string = lines[i];
      if (line.length > MAX_CHUNK) {
        if (cur !== '') {
          chunks.push(cur);
          cur = '';
        }
        while (line.length > MAX_CHUNK) {
          let cut: number = MAX_CHUNK;
          const windowStart: number = MAX_CHUNK - 120;
          const dot: number = line.lastIndexOf('. ', MAX_CHUNK);
          const space: number = line.lastIndexOf(' ', MAX_CHUNK);
          if (dot >= windowStart) {
            cut = dot + 1;
          } else if (space >= windowStart) {
            cut = space;
          }
          chunks.push(line.substring(0, cut).trim());
          line = line.substring(cut).trim();
        }
        cur = line;
        continue;
      }
      if (cur === '') {
        cur = line;
      } else if (cur.length + 1 + line.length > MAX_CHUNK) {
        chunks.push(cur);
        cur = line;
      } else {
        cur = cur + '\n' + line;
      }
    }
    if (cur.trim() !== '') {
      chunks.push(cur);
    }
    return chunks;
  }

  private static decodeEntities(s: string): string {
    return s
      .replace(/&#10;/g, '\n')
      .replace(/&quot;/g, '"')
      .replace(/&#39;/g, '\'')
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&nbsp;/g, ' ')
      .replace(/&amp;/g, '&');
  }

  /** 翻译一小段文本，失败时抛出带中文说明的 Error */
  private static async translateChunk(text: string): Promise<string> {
    const url: string = 'https://api.mymemory.translated.net/get?q=' + encodeURIComponent(text) +
      '&langpair=' + encodeURIComponent('en|zh-CN');
    let res: HttpTextResult;
    try {
      res = await Http.getText(url, 15000);
    } catch (e) {
      throw new Error('翻译服务连接失败，请检查网络后重试');
    }
    if (res.status === 429) {
      throw new Error('翻译请求太频繁，请稍后再试');
    }
    if (res.status < 200 || res.status >= 300) {
      throw new Error('翻译服务返回错误（HTTP ' + res.status.toString() + '）');
    }
    let data: MyMemoryResp;
    try {
      data = JSON.parse(res.body) as MyMemoryResp;
    } catch (e) {
      throw new Error('翻译结果解析失败，请稍后重试');
    }
    if (data.quotaFinished === true) {
      throw new Error('今日免费翻译额度已用完，请明天再试');
    }
    let t: string = '';
    if (data.responseData !== undefined && data.responseData !== null &&
      data.responseData.translatedText !== undefined && data.responseData.translatedText !== null) {
      t = data.responseData.translatedText;
    }
    if (t === '' || t.indexOf('MYMEMORY WARNING') >= 0 || t.indexOf('QUERY LENGTH LIMIT') >= 0 ||
      t.indexOf('INVALID ') === 0 || t.indexOf('PLEASE SELECT') === 0) {
      let detail: string = '';
      if (data.responseDetails !== undefined && data.responseDetails !== null && data.responseDetails !== '') {
        detail = data.responseDetails;
      }
      if (detail.indexOf('MYMEMORY WARNING') >= 0) {
        throw new Error('今日免费翻译额度已用完，请明天再试');
      }
      throw new Error('翻译服务暂时不可用，请稍后再试');
    }
    return Translator.decodeEntities(t);
  }

  /**
   * 把整篇文本翻译为简体中文。
   * onProgress(done, total) 在每完成一段时回调，用于界面显示进度。
   */
  static async translateToChinese(text: string, onProgress: (done: number, total: number) => void): Promise<string> {
    const chunks: string[] = Translator.splitChunks(text);
    const total: number = chunks.length;
    if (total === 0) {
      return '';
    }
    const out: string[] = [];
    for (let i = 0; i < total; i++) {
      out.push('');
    }
    let next: number = 0;
    let done: number = 0;
    let failedMsg: string = '';
    const worker = async (): Promise<void> => {
      while (failedMsg === '' && next < total) {
        const idx: number = next;
        next++;
        try {
          out[idx] = await Translator.translateChunk(chunks[idx]);
          done++;
          onProgress(done, total);
        } catch (e) {
          const err = e as Error;
          if (failedMsg === '') {
            failedMsg = err.message === undefined ? '翻译失败' : err.message;
          }
          return;
        }
      }
    };
    const workers: Promise<void>[] = [];
    const n: number = total < TRANSLATE_WORKERS ? total : TRANSLATE_WORKERS;
    for (let i = 0; i < n; i++) {
      workers.push(worker());
    }
    await Promise.all(workers);
    if (failedMsg !== '') {
      throw new Error(failedMsg);
    }
    return out.join('\n');
  }
}