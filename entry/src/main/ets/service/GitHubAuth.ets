import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { DeviceCodeInfo, DevicePollResult, GitHubUser } from '../model/Models';
import { GitHub } from './GitHub';

const STORE_NAME: string = 'komi_auth';
const KEY_TOKEN: string = 'github_token_v1';
const KEY_USER: string = 'github_user_v1';

/**
 * GitHub 登录状态持久化（系统 Preferences，仅保存在本机应用沙箱）
 * 登录方式：GitHub 网页登录（OAuth Device Flow，用户在 github.com/login/device 输入验证码授权），
 * 不再需要手动创建或粘贴 Personal Access Token。
 */
export class GitHubAuth {
  private static pref: preferences.Preferences | null = null;
  private static token: string = '';
  private static user: GitHubUser | null = null;

  static init(ctx: common.Context): void {
    try {
      GitHubAuth.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      const t: string = GitHubAuth.pref.getSync(KEY_TOKEN, '') as string;
      const u: string = GitHubAuth.pref.getSync(KEY_USER, '') as string;
      if (t !== '' && u !== '') {
        const parsed: GitHubUser = JSON.parse(u) as GitHubUser;
        if (parsed.login !== undefined && parsed.login !== null && parsed.login !== '') {
          GitHubAuth.token = t;
          GitHubAuth.user = {
            login: parsed.login,
            name: parsed.name === undefined || parsed.name === null ? '' : parsed.name,
            avatarUrl: parsed.avatarUrl === undefined || parsed.avatarUrl === null ? '' : parsed.avatarUrl
          };
          return;
        }
      }
      GitHubAuth.token = '';
      GitHubAuth.user = null;
    } catch (e) {
      GitHubAuth.token = '';
      GitHubAuth.user = null;
    }
  }

  static getToken(): string {
    return GitHubAuth.token;
  }

  static getUser(): GitHubUser | null {
    if (GitHubAuth.user === null) {
      return null;
    }
    return {
      login: GitHubAuth.user.login,
      name: GitHubAuth.user.name,
      avatarUrl: GitHubAuth.user.avatarUrl
    };
  }

  static isLoggedIn(): boolean {
    return GitHubAuth.token !== '' && GitHubAuth.user !== null;
  }

  /** 第一步：向 GitHub 申请网页登录验证码 */
  static async startDeviceLogin(): Promise<DeviceCodeInfo> {
    return GitHub.requestDeviceCode();
  }

  /** 第二步：轮询 GitHub 是否已在网页上完成授权 */
  static async pollDeviceLogin(deviceCode: string): Promise<DevicePollResult> {
    return GitHub.pollDeviceToken(deviceCode);
  }

  /** 校验网页授权得到的 Token 并保存登录状态 */
  static async login(tokenInput: string): Promise<GitHubUser> {
    const token: string = tokenInput.trim();
    if (token === '') {
      throw new Error('GitHub 未返回登录令牌，请重新登录');
    }
    const user: GitHubUser = await GitHub.getUser(token);
    if (user.login === '') {
      throw new Error('无法读取 GitHub 账号信息，请重新登录');
    }
    GitHubAuth.token = token;
    GitHubAuth.user = user;
    try {
      if (GitHubAuth.pref !== null) {
        GitHubAuth.pref.putSync(KEY_TOKEN, token);
        GitHubAuth.pref.putSync(KEY_USER, JSON.stringify(user));
        GitHubAuth.pref.flush();
      }
    } catch (e) {
      // 写入失败不影响本次会话使用
    }
    return user;
  }

  /** 退出登录：清除内存与本机保存的 Token */
  static logout(): void {
    GitHubAuth.token = '';
    GitHubAuth.user = null;
    try {
      if (GitHubAuth.pref !== null) {
        GitHubAuth.pref.putSync(KEY_TOKEN, '');
        GitHubAuth.pref.putSync(KEY_USER, '');
        GitHubAuth.pref.flush();
      }
    } catch (e) {
      // 忽略清理异常
    }
  }
}