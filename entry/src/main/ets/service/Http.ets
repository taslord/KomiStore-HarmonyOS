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

  /** GET 文本，失败时抛出带中文说明的 Error */
  static async getText(url: string, timeoutMs: number): Promise<HttpTextResult> {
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
      let body: string = '';
      if (typeof resp.result === 'string') {
        body = resp.result;
      } else if (resp.result !== undefined && resp.result !== null) {
        body = JSON.stringify(resp.result);
      }
      return { status: resp.responseCode, body: body };
    } catch (e) {
      const err = e as BusinessError;
      throw new Error('网络请求失败（' + (err.code ? err.code.toString() : '未知') + '），请检查网络连接');
    } finally {
      req.destroy();
    }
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
}