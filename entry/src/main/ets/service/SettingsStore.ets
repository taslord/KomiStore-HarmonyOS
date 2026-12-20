import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { Settings, defaultSettings, cloneSettings } from '../model/Models';

const STORE_NAME: string = 'komi_settings';
const KEY_SETTINGS: string = 'settings_v1';

/** 设置持久化（系统 Preferences） */
export class SettingsStore {
  private static pref: preferences.Preferences | null = null;
  private static cached: Settings = defaultSettings();

  static init(ctx: common.Context): void {
    try {
      SettingsStore.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      const raw: string = SettingsStore.pref.getSync(KEY_SETTINGS, '') as string;
      if (raw !== '') {
        const parsed: Settings = JSON.parse(raw) as Settings;
        const d: Settings = defaultSettings();
        SettingsStore.cached = {
          mirrorEnabled: parsed.mirrorEnabled === undefined ? d.mirrorEnabled : parsed.mirrorEnabled,
          autoMode: parsed.autoMode === undefined ? d.autoMode : parsed.autoMode,
          selectedMirrorId: parsed.selectedMirrorId === undefined ? d.selectedMirrorId : parsed.selectedMirrorId,
          customProxies: parsed.customProxies === undefined ? d.customProxies : parsed.customProxies
        };
      }
    } catch (e) {
      SettingsStore.cached = defaultSettings();
    }
  }

  static get(): Settings {
    return cloneSettings(SettingsStore.cached);
  }

  static save(s: Settings): void {
    SettingsStore.cached = cloneSettings(s);
    try {
      if (SettingsStore.pref !== null) {
        SettingsStore.pref.putSync(KEY_SETTINGS, JSON.stringify(s));
        SettingsStore.pref.flush();
      }
    } catch (e) {
      // 写入失败不影响本次会话使用
    }
  }

  static reset(): Settings {
    const d: Settings = defaultSettings();
    SettingsStore.save(d);
    return d;
  }
}