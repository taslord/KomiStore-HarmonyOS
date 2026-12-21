import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const STORE_NAME: string = 'komi_privacy';
const KEY_CONSENT: string = 'privacy_consent_v1';

/**
 * 隐私政策同意状态（仅保存在本机 Preferences）。
 * 未同意前应用不初始化网络、登录、下载与翻译服务，也不上传任何数据。
 */
export class PrivacyStore {
  private static pref: preferences.Preferences | null = null;
  private static consented: boolean = false;

  static init(ctx: common.Context): void {
    try {
      PrivacyStore.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      const v: string = PrivacyStore.pref.getSync(KEY_CONSENT, '') as string;
      PrivacyStore.consented = v === '1';
    } catch (e) {
      PrivacyStore.consented = false;
    }
  }

  static hasConsented(): boolean {
    return PrivacyStore.consented;
  }

  static accept(): void {
    PrivacyStore.consented = true;
    try {
      if (PrivacyStore.pref !== null) {
        PrivacyStore.pref.putSync(KEY_CONSENT, '1');
        PrivacyStore.pref.flush();
      }
    } catch (e) {
      // 忽略写入异常
    }
  }

  static withdraw(): void {
    PrivacyStore.consented = false;
    try {
      if (PrivacyStore.pref !== null) {
        PrivacyStore.pref.putSync(KEY_CONSENT, '0');
        PrivacyStore.pref.flush();
      }
    } catch (e) {
      // 忽略写入异常
    }
  }
}