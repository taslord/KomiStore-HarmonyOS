import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';

export interface HttpTextResult {
  status: number;
  body: string;
}

export interface ProbeResult {
  status: number;
  /** 耗时（毫秒） */
  cost: number;
  /** 本次探测实际收到的字节数（用于估算速度） */
  bytes: number;
}

/** 流式探测结果：只读取开头一小段真实数据，用于验证线路是否真能下载到文件内容 */
export interface StreamProbeResult {
  status: number;
  /** 实际收到的字节数 */
  bytes: number;
  /** 首字节耗时（毫秒），即延时 */
  ttfb: number;
  /** 总耗时（毫秒） */
  totalCost: number;
  /** 响应 Content-Type（小写） */
  contentType: string;
  /** 响应体开头若干字节的可读文本，用于识别 HTML 错误页 */
  head: string;
  /** 网络错误码，0 表示无错误 */
  errCode: number;
}

/** 国内公共 DNS：仅用于 API 域名解析，不写死任何 IP，DNS 会按网络自动返回就近节点 */
const FAST_DNS: string[] = ['223.5.5.5', '119.29.29.29'];

/**
 * 极简 HTTP 封装（基于系统 Network Kit，无第三方依赖）
 */
export class Http {
  private static baseHeaders(): Record<string, string> {
    const h: Record<string, string> = {
      'Accept': 'application/json, text/plain, */*',
      'User-Agent': 'KomiStore-Harmony/1.0'
    };
    return h;
  }

  private static parseText(resp: http.HttpResponse): HttpTextResult {
    let text: string = '';
    if (typeof resp.result === 'string') {
      text = resp.result;
    } else if (resp.result !== undefined && resp.result !== null) {
      text = JSON.stringify(resp.result);
    }
    return { status: resp.responseCode, body: text };
  }

  /** 发送一次请求；fastDns=true 时优先使用公共 DNS 解析域名，失败时由上层用系统 DNS 重试 */
  private static async send(method: http.RequestMethod, url: string, merged: Record<string, string>,
    body: string, timeoutMs: number, fastDns: boolean): Promise<http.HttpResponse> {
    const req: http.HttpRequest = http.createHttp();
    try {
      // 公共 DNS 只用于加速解析：连接超时最多等 4 秒，避免某些网络拦截公共 DNS 时一直卡住；
      // 超时后由 request() 自动改用系统 DNS 重试。
      const connectTimeout: number = fastDns ? Math.min(timeoutMs, 4000) : timeoutMs;
      const options: http.HttpRequestOptions = {
        method: method,
        header: merged,
        connectTimeout: connectTimeout,
        readTimeout: timeoutMs,
        expectDataType: http.HttpDataType.STRING,
        usingCache: false,
        reuseConnections: true
      };
      if (fastDns) {
        options.dnsServers = FAST_DNS;
      }
      if (body !== '') {
        options.extraData = body;
      }
      return await req.request(url, options);
    } finally {
      req.destroy();
    }
  }

  /** 通用请求：支持自定义方法、请求头与 JSON 请求体，返回状态码与文本内容 */
  static async request(method: http.RequestMethod, url: string, headers: Record<string, string>,
    body: string, timeoutMs: number): Promise<HttpTextResult> {
    const merged: Record<string, string> = Http.baseHeaders();
    for (const key of Object.keys(headers)) {
      merged[key] = headers[key];
    }
    if (body !== '') {
      if (merged['Content-Type'] === undefined || merged['Content-Type'] === '') {
        merged['Content-Type'] = 'application/json';
      }
    }
    const start: number = Date.now();
    try {
      // 优先用公共 DNS 解析（避免本地 DNS 把 GitHub 解析到不可达节点）
      const resp: http.HttpResponse = await Http.send(method, url, merged, body, timeoutMs, true);
      return Http.parseText(resp);
    } catch (e) {
      // 极少数网络可能拦截公共 DNS：公共 DNS 阶段连接失败或很快失败（<6 秒）时，自动改用系统 DNS 重试一次
      if (Date.now() - start < Math.min(timeoutMs, 6000)) {
        try {
          const retryResp: http.HttpResponse = await Http.send(method, url, merged, body, timeoutMs, false);
          return Http.parseText(retryResp);
        } catch (e2) {
          const err2 = e2 as BusinessError;
          throw new Error('网络请求失败（' + (err2.code ? err2.code.toString() : '未知') + '），请检查网络连接');
        }
      }
      const err = e as BusinessError;
      throw new Error('网络请求失败（' + (err.code ? err.code.toString() : '未知') + '），请检查网络连接');
    }
  }

  /** GET 文本，失败时抛出带中文说明的 Error */
  static async getText(url: string, timeoutMs: number): Promise<HttpTextResult> {
    return Http.request(http.RequestMethod.GET, url, {}, '', timeoutMs);
  }

  /** 探测地址是否可用，返回 HTTP 状态码与耗时；status 为 0 表示连接失败或超时 */
  static async probe(url: string, timeoutMs: number): Promise<ProbeResult> {
    const start: number = Date.now();
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        header: Http.baseHeaders(),
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        expectDataType: http.HttpDataType.STRING,
        usingCache: false
      });
      let bytes: number = 0;
      if (typeof resp.result === 'string') {
        bytes = resp.result.length;
      } else if (resp.result instanceof ArrayBuffer) {
        bytes = resp.result.byteLength;
      }
      return { status: resp.responseCode, cost: Date.now() - start, bytes: bytes };
    } catch (e) {
      return { status: 0, cost: Date.now() - start, bytes: 0 };
    } finally {
      req.destroy();
    }
  }

  /**
   * 流式探测真实下载地址：带 Range 只读取开头 maxBytes 字节，拿到足够数据立即断开。
   * - 能识别 HTTP 状态码、Content-Type、首字节耗时（延时）与约 32KB 片段速度；
   * - 数据只在内存里流转，不写任何文件，不会在手机里留下残留文件。
   */
  static probeStream(url: string, timeoutMs: number, maxBytes: number): Promise<StreamProbeResult> {
    return new Promise<StreamProbeResult>((resolve: (r: StreamProbeResult) => void) => {
      const start: number = Date.now();
      const req: http.HttpRequest = http.createHttp();
      let finished: boolean = false;
      let responseReady: boolean = false;
      let ended: boolean = false;
      let status: number = 0;
      let bytes: number = 0;
      let firstByteAt: number = 0;
      let contentType: string = '';
      let head: string = '';
      let errCode: number = 0;
      let timer: number = -1;

      const finish = (): void => {
        if (finished) {
          return;
        }
        finished = true;
        clearTimeout(timer);
        try {
          req.destroy();
        } catch (e) {
          // 忽略
        }
        const now: number = Date.now();
        const total: number = now - start;
        resolve({
          status: status,
          bytes: bytes,
          ttfb: firstByteAt > 0 ? firstByteAt - start : total,
          totalCost: total,
          contentType: contentType,
          head: head,
          errCode: errCode
        });
      };

      timer = setTimeout(() => {
        finish();
      }, timeoutMs);

      const maybeDone = (): void => {
        if (finished || !responseReady) {
          return;
        }
        if (bytes >= maxBytes || ended) {
          finish();
        }
      };

      req.on('headersReceive', (header: Object) => {
        const h: Record<string, Object> = header as Record<string, Object>;
        let ct: Object | undefined = h['content-type'];
        if (ct === undefined) {
          ct = h['Content-Type'];
        }
        if (typeof ct === 'string') {
          contentType = ct.toLowerCase();
        }
      });

      req.on('dataReceive', (chunk: ArrayBuffer) => {
        if (finished) {
          return;
        }
        const now: number = Date.now();
        if (firstByteAt === 0) {
          firstByteAt = now;
        }
        bytes += chunk.byteLength;
        if (head === '' && chunk.byteLength > 0) {
          let s: string = '';
          const n: number = Math.min(chunk.byteLength, 48);
          const arr: Uint8Array = new Uint8Array(chunk, 0, n);
          for (let i = 0; i < n; i++) {
            const c: number = arr[i];
            s += (c >= 32 && c < 127) ? String.fromCharCode(c) : ' ';
          }
          head = s.trim().toLowerCase();
        }
        maybeDone();
      });

      req.on('dataEnd', () => {
        ended = true;
        maybeDone();
      });

      const header: Record<string, string> = {
        'User-Agent': 'KomiStore-Harmony/1.0',
        'Accept': '*/*',
        'Accept-Encoding': 'identity',
        'Range': 'bytes=0-' + (maxBytes - 1).toString()
      };
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: header,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        usingCache: false
      };
      req.requestInStream(url, options).then((code: number) => {
        status = code;
        responseReady = true;
        if (code !== 200 && code !== 206) {
          finish();
          return;
        }
        maybeDone();
      }).catch((err: BusinessError) => {
        errCode = err.code !== undefined ? err.code : -1;
        finish();
      });
    });
  }
}