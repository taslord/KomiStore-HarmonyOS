import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';

interface WordTok {
  text: string;
  start: number;
  end: number;
}

/**
 * README 自动中文翻译（完全本地离线）：
 * - 内置 1.7 万条精简英汉词库（来自开源 ECDICT，MIT 协议）与常用 README 短语表；
 * - 不发起任何网络请求，不会出现“请求频繁 / 今日额度用完”；
 * - 自动跳过代码块、行内代码、链接与命令示例，保留原文结构；
 * - 结果按「仓库名 + 原文长度」缓存在内存里，同一仓库再次打开无需重复翻译。
 */
export class Translator {
  private static dict: Map<string, string> = new Map();
  private static loaded: boolean = false;
  private static cache: Map<string, string> = new Map();
  private static readonly DICT_FILE: string = 'dict_en_zh.txt';

  /** 在页面启动时调用一次，把离线词典读进内存 */
  static init(ctx: common.Context): void {
    if (Translator.loaded) {
      return;
    }
    try {
      const bytes: Uint8Array = ctx.resourceManager.getRawFileContentSync(Translator.DICT_FILE);
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      const text: string = decoder.decodeToString(bytes);
      const lines: string[] = text.split('\n');
      const map: Map<string, string> = new Map();
      for (let i = 0; i < lines.length; i++) {
        let line: string = lines[i];
        if (line.length === 0 || line.charAt(0) === '#') {
          continue;
        }
        if (line.endsWith('\r')) {
          line = line.substring(0, line.length - 1);
        }
        const tab: number = line.indexOf('\t');
        if (tab > 0) {
          map.set(line.substring(0, tab), line.substring(tab + 1));
        }
      }
      if (map.size > 0) {
        Translator.dict = map;
        Translator.loaded = true;
      }
    } catch (e) {
      Translator.loaded = false;
    }
  }

  static isReady(): boolean {
    return Translator.loaded && Translator.dict.size > 0;
  }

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

  private static lookupWord(w: string): string | null {
    const low: string = w.toLowerCase().replace(/’/g, '\'');
    const direct: string | undefined = Translator.dict.get(low);
    if (direct !== undefined) {
      return direct;
    }
    // 常见词形变化回退：复数、过去式、进行时、副词等
    const tries: string[] = [];
    if (low.endsWith('\'s')) {
      tries.push(low.substring(0, low.length - 2));
    }
    if (low.endsWith('ies')) {
      tries.push(low.substring(0, low.length - 3) + 'y');
    }
    if (low.endsWith('es')) {
      tries.push(low.substring(0, low.length - 2));
    }
    if (low.endsWith('s')) {
      tries.push(low.substring(0, low.length - 1));
    }
    if (low.endsWith('ied')) {
      tries.push(low.substring(0, low.length - 3) + 'y');
    }
    if (low.endsWith('ed')) {
      tries.push(low.substring(0, low.length - 2));
      tries.push(low.substring(0, low.length - 1));
    }
    if (low.endsWith('ing')) {
      tries.push(low.substring(0, low.length - 3));
      tries.push(low.substring(0, low.length - 3) + 'e');
    }
    if (low.endsWith('ly')) {
      tries.push(low.substring(0, low.length - 2));
    }
    if (low.endsWith('er')) {
      tries.push(low.substring(0, low.length - 2));
      tries.push(low.substring(0, low.length - 1));
    }
    for (let i = 0; i < tries.length; i++) {
      const v: string | undefined = Translator.dict.get(tries[i]);
      if (v !== undefined) {
        return v;
      }
    }
    return null;
  }

  private static convertGap(gap: string): string {
    let out: string = '';
    for (let i = 0; i < gap.length; i++) {
      const c: string = gap.charAt(i);
      if (c === '.') {
        const prev: string = i > 0 ? gap.charAt(i - 1) : '';
        const next: string = i + 1 < gap.length ? gap.charAt(i + 1) : '';
        const prevDigit: boolean = prev >= '0' && prev <= '9';
        const nextDigit: boolean = next >= '0' && next <= '9';
        if (!prevDigit && !nextDigit) {
          out += '。';
        } else {
          out += c;
        }
        continue;
      }
      if (c === ',') {
        out += '，';
      } else if (c === ';') {
        out += '；';
      } else if (c === ':') {
        out += '：';
      } else if (c === '?') {
        out += '？';
      } else if (c === '!') {
        out += '！';
      } else if (c === '(') {
        out += '（';
      } else if (c === ')') {
        out += '）';
      } else {
        out += c;
      }
    }
    return out;
  }

  private static endsWithAlnum(s: string): boolean {
    if (s.length === 0) {
      return false;
    }
    const c: number = s.charCodeAt(s.length - 1);
    return (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
  }

  private static normalizeNorm(raw: string): string {
    return raw.toLowerCase().replace(/’/g, '\'').replace(/\s+/g, ' ').trim();
  }

  private static translatePlain(line: string): string {
    const words: WordTok[] = [];
    const re: RegExp = /[A-Za-z][A-Za-z0-9'’_-]*/g;
    let m: RegExpExecArray | null = re.exec(line);
    while (m !== null) {
      const w: WordTok = {
        text: m[0],
        start: m.index,
        end: m.index + m[0].length
      };
      words.push(w);
      m = re.exec(line);
    }
    if (words.length === 0) {
      return Translator.convertGap(line);
    }
    let out: string = '';
    let wi: number = 0;
    let last: number = 0;
    while (wi < words.length) {
      // 先尝试最多 5 个词的短语匹配（如 getting started / pull request / open source）
      let matchedLen: number = 0;
      let matchedZh: string = '';
      const maxLen: number = Math.min(5, words.length - wi);
      for (let len = maxLen; len >= 2; len--) {
        const segStart: number = words[wi].start;
        const segEnd: number = words[wi + len - 1].end;
        const rawSeg: string = line.substring(segStart, segEnd);
        if (/[^A-Za-z0-9'’\- ]/.test(rawSeg)) {
          continue;
        }
        const norm: string = Translator.normalizeNorm(rawSeg);
        if (norm.indexOf(' ') < 0) {
          continue;
        }
        const ph: string | undefined = Translator.dict.get(norm);
        if (ph !== undefined) {
          matchedLen = len;
          matchedZh = ph;
          out += Translator.convertGap(line.substring(last, segStart));
          if (matchedZh !== '') {
            if (Translator.endsWithAlnum(out) && !out.endsWith(' ')) {
              out += ' ';
            }
            out += matchedZh;
          }
          last = segEnd;
          wi += len;
          break;
        }
      }
      if (matchedLen > 0) {
        continue;
      }

      const w: WordTok = words[wi];
      out += Translator.convertGap(line.substring(last, w.start));
      const raw: string = w.text;
      const low: string = raw.toLowerCase();
      let zh: string | null = Translator.lookupWord(raw);
      const hasInternalCaps: boolean = raw.length > 1 && /[A-Z]/.test(raw.substring(1));
      const isAcronym: boolean = raw.length >= 2 && raw === raw.toUpperCase() && /^[A-Z]+$/.test(raw);
      if (isAcronym && raw !== 'A' && raw !== 'I') {
        zh = null;
      }
      if (hasInternalCaps && raw !== low) {
        zh = null;
      }
      if (zh === null) {
        // 未收录的英文：大概率是项目名 / 技术名词，保留原文
        if (Translator.endsWithAlnum(out)) {
          out += ' ';
        }
        out += raw;
      } else if (zh !== '') {
        let clean: string = zh;
        // 清掉词库里可能残留的词性标记，如 "a. 多样的"
        clean = clean.replace(/\b(?:n|v|vt|vi|adj|adv|prep|conj|pron|num|art|int|interj|abbr|aux|modal|pl)\.\s*/gi, '').trim();
        const senses: string[] = clean.split('；');
        if (senses.length > 2) {
          clean = senses[0] + '；' + senses[1];
        }
        if (clean !== '') {
          if (Translator.endsWithAlnum(out) && !out.endsWith(' ')) {
            out += ' ';
          }
          out += clean;
        }
      }
      last = w.end;
      wi++;
    }
    out += Translator.convertGap(line.substring(last));
    out = out.replace(/[ \t]{2,}/g, ' ')
      .replace(/\s+([，。；：！？、）])/g, '$1')
      .replace(/([（，。；：！？、])\s+/g, '$1');
    for (let n = 0; n < 4; n++) {
      out = out.replace(/([\u4e00-\u9fff])\s+([\u4e00-\u9fff])/g, '$1$2');
    }
    return out.trim();
  }

  /**
   * 翻译一行中的普通文本，保持行内代码 / Markdown 图片与链接地址 / HTML 标签 / 实体 / URL / 邮箱原样。
   * 只翻译链接显示文字，链接目标、图片地址、HTML 属性都不动，避免把 README 排版和链接翻坏。
   */
  private static translateInline(text: string): string {
    const re: RegExp = /(`[^`]+`|!\[[^\]]*\]\([^)\n]*\)|\]\([^)\n]*\)|\]\[[^\]]*\]|<[^>\n]+>|&(?:[A-Za-z]+|#\d+|#x[0-9A-Fa-f]+);|\[[ xX]\](?=\s)|https?:\/\/[^\s)）]+|[\w.+-]+@[\w.-]+\.[A-Za-z]{2,})/g;
    let out: string = '';
    let last: number = 0;
    let m: RegExpExecArray | null = re.exec(text);
    while (m !== null) {
      out += Translator.translatePlain(text.substring(last, m.index));
      const token: string = m[0];
      if (token.charAt(0) === '`' && token.length > 1) {
        // 行内代码保留原样（长度短，通常不需要翻译）
        out += token;
      } else {
        out += token;
      }
      last = m.index + token.length;
      m = re.exec(text);
    }
    out += Translator.translatePlain(text.substring(last));
    return out;
  }

  /** 代码样式的行不翻译，避免把命令、变量名翻乱 */
  private static looksLikeCode(line: string): boolean {
    const t: string = line.trim();
    if (t === '') {
      return false;
    }
    if (/^(?:\$ |>\s)?(?:npm|yarn|pnpm|npx|node|git|pip|pip3|python|python3|cargo|go |docker|kubectl|helm|brew|apt|apt-get|yum|dnf|curl|wget|cd |ls |mkdir|cp |mv |rm |chmod|chown|export |set |sudo|bash|sh |powershell|cmd|make|cmake|gradle|hvigor|ohpm|adb|hdc|flutter|dart|dotnet|mvn|rustup|conda|uv )\b/.test(t)) {
      return true;
    }
    if (/^(?:import|from|const|let|var|function|class|interface|struct|enum|def|return|if |for |while |public |private |protected |#include|#define|package |using )/.test(t)) {
      return true;
    }
    if (/^[{}()\[\];,.<>+=*/\\|-]+$/.test(t)) {
      return true;
    }
    const symbols: number = (t.match(/[{};=<>$|&\\]/g) || []).length;
    if (symbols >= 3 && t.length < 120) {
      return true;
    }
    return false;
  }

  private static translateLine(line: string): string {
    if (line.trim() === '') {
      return line;
    }
    const trimmed: string = line.trim();
    // 分隔线 / 表格分隔行
    if (/^[-*_]{3,}$/.test(trimmed)) {
      return line;
    }
    if (/^\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?$/.test(trimmed)) {
      return line;
    }
    // Markdown 引用式链接定义：[id]: https://... 整行保留，翻译会破坏链接
    if (/^\s*\[[^\]]+\]:\s+\S+/.test(line)) {
      return line;
    }
    // 代码块 / 命令 / 只含符号的行：保留原文
    if (/^(```|~~~)/.test(trimmed) || Translator.looksLikeCode(line)) {
      return line;
    }
    // 表格行：逐格翻译
    if (trimmed.startsWith('|') && trimmed.endsWith('|') && trimmed.split('|').length > 2) {
      const cells: string[] = line.split('|');
      for (let i = 0; i < cells.length; i++) {
        if (cells[i].trim() !== '') {
          cells[i] = ' ' + Translator.translateInline(cells[i].trim()) + ' ';
        }
      }
      return cells.join('|');
    }
    // 列表前缀（- / * / 1.）保留
    const bullet: RegExpMatchArray | null = line.match(/^(\s*(?:[-*+]\s+|\d+[.)]\s+))/);
    if (bullet !== null) {
      const prefix: string = bullet[1];
      return prefix + Translator.translateInline(line.substring(prefix.length));
    }
    return Translator.translateInline(line);
  }

  private static translateTextSync(text: string): string {
    const lines: string[] = text.split('\n');
    const out: string[] = [];
    let inCode: boolean = false;
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i];
      const t: string = line.trim();
      if (/^(```|~~~)/.test(t)) {
        inCode = !inCode;
        out.push(line);
        continue;
      }
      if (inCode) {
        out.push(line);
        continue;
      }
      out.push(Translator.translateLine(line));
    }
    return out.join('\n').replace(/\n{3,}/g, '\n\n').trim();
  }

  /**
   * 把整篇文本在本地翻译为简体中文。
   * onProgress(done, total) 用于界面显示进度（按行分批让出主线程，避免界面卡顿）。
   */
  static async translateToChinese(text: string, onProgress: (done: number, total: number) => void): Promise<string> {
    if (!Translator.isReady()) {
      throw new Error('本地翻译词库尚未加载，请退出应用后重新打开再试');
    }
    const lines: string[] = text.split('\n');
    const total: number = Math.max(1, Math.ceil(lines.length / 8));
    const out: string[] = [];
    let inCode: boolean = false;
    let batch: number = 0;
    let countInBatch: number = 0;
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i];
      const t: string = line.trim();
      if (/^(```|~~~)/.test(t)) {
        inCode = !inCode;
        out.push(line);
      } else if (inCode) {
        out.push(line);
      } else {
        out.push(Translator.translateLine(line));
      }
      countInBatch++;
      if (countInBatch >= 8 || i === lines.length - 1) {
        countInBatch = 0;
        batch = Math.min(total, batch + 1);
        onProgress(batch, total);
        // 每 8 行让出一次主线程，保证进度条能刷新、页面不卡
        await new Promise<void>((resolve: () => void) => {
          setTimeout(() => {
            resolve();
          }, 0);
        });
      }
    }
    return out.join('\n').replace(/\n{3,}/g, '\n\n').trim();
  }
}