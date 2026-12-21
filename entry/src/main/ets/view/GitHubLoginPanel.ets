import { pasteboard } from '@kit.BasicServicesKit';
import {
  COLOR_ACCENT,
  COLOR_BAD,
  COLOR_CARD,
  COLOR_CARD_LIGHT,
  COLOR_OK,
  COLOR_SURFACE,
  COLOR_TEXT,
  COLOR_TEXT_DIM
} from '../model/Models';
import { GitHubAuth } from '../service/GitHubAuth';
import { DeviceCodeInfo, DevicePollResult } from '../model/Models';

/**
 * GitHub 网页登录面板（OAuth Device Flow）：
 * 1. 应用向 GitHub 申请一次性验证码（如 AB12-CD34）；
 * 2. 用户点击按钮打开 github.com/login/device，粘贴验证码并授权；
 * 3. 面板自动轮询授权结果，授权完成后自动登录，无需手动创建或粘贴 Token。
 */
@Component
export struct GitHubLoginPanel {
  @Prop authBusy: boolean = false;
  @Prop errorMsg: string = '';
  onToken: (token: string) => void = () => {
  };
  onClose: () => void = () => {
  };
  onOpenUrl: (url: string) => void = () => {
  };

  /** loading / ready / authorizing / expired / error */
  @State phase: string = 'loading';
  @State userCode: string = '';
  @State verifyUri: string = 'https://github.com/login/device';
  @State statusMsg: string = '正在向 GitHub 申请登录验证码…';
  @State localError: string = '';
  @State copied: boolean = false;

  private deviceCode: string = '';
  private intervalSec: number = 5;
  private expiresAt: number = 0;
  private timerId: number = -1;
  private alive: boolean = true;
  private polling: boolean = false;
  private lastToken: string = '';

  aboutToAppear(): void {
    this.alive = true;
    this.begin();
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.clearTimer();
  }

  private clearTimer(): void {
    if (this.timerId >= 0) {
      clearTimeout(this.timerId);
      this.timerId = -1;
    }
  }

  private schedulePoll(delayMs: number): void {
    this.clearTimer();
    if (!this.alive) {
      return;
    }
    this.timerId = setTimeout(() => {
      this.pollOnce();
    }, delayMs);
  }

  private copyCode(showTip: boolean): boolean {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.userCode);
      pasteboard.getSystemPasteboard().setDataSync(data);
      if (showTip) {
        this.copied = true;
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  private async begin(): Promise<void> {
    this.clearTimer();
    this.phase = 'loading';
    this.userCode = '';
    this.verifyUri = 'https://github.com/login/device';
    this.localError = '';
    this.lastToken = '';
    this.copied = false;
    this.statusMsg = '正在向 GitHub 申请登录验证码…';
    try {
      const info: DeviceCodeInfo = await GitHubAuth.startDeviceLogin();
      if (!this.alive) {
        return;
      }
      this.deviceCode = info.deviceCode;
      this.userCode = info.userCode;
      this.verifyUri = info.verificationUri;
      this.intervalSec = info.interval > 0 ? info.interval : 5;
      this.expiresAt = Date.now() + info.expiresIn * 1000;
      this.phase = 'ready';
      this.copied = this.copyCode(true);
      this.statusMsg = '等待你在 GitHub 网页上完成授权…';
      this.schedulePoll(this.intervalSec * 1000);
    } catch (e) {
      if (this.alive) {
        const err = e as Error;
        this.phase = 'error';
        this.localError = err.message === undefined ? '获取登录验证码失败，请检查网络后重试' : err.message;
      }
    }
  }

  private async pollOnce(): Promise<void> {
    if (!this.alive || this.polling || this.phase !== 'ready') {
      return;
    }
    if (Date.now() >= this.expiresAt) {
      this.phase = 'expired';
      this.localError = '验证码已过期，请重新获取';
      return;
    }
    if (this.authBusy) {
      this.schedulePoll(1500);
      return;
    }
    this.polling = true;
    try {
      const r: DevicePollResult = await GitHubAuth.pollDeviceLogin(this.deviceCode);
      if (!this.alive) {
        this.polling = false;
        return;
      }
      if (r.status === 'ok') {
        this.phase = 'authorizing';
        this.statusMsg = '网页授权成功，正在获取 GitHub 账号信息…';
        this.lastToken = r.token;
        this.polling = false;
        this.onToken(r.token);
        return;
      }
      if (r.status === 'pending') {
        this.statusMsg = '等待你在 GitHub 网页上完成授权…';
        this.schedulePoll(this.intervalSec * 1000);
      } else if (r.status === 'slow_down') {
        this.intervalSec = Math.max(this.intervalSec + 5, r.interval);
        this.statusMsg = '等待授权中（已自动放慢检查速度）…';
        this.schedulePoll(this.intervalSec * 1000);
      } else if (r.status === 'expired') {
        this.phase = 'expired';
        this.localError = r.message === '' ? '验证码已过期，请重新获取' : r.message;
      } else {
        this.phase = 'error';
        this.localError = r.message === '' ? 'GitHub 登录失败，请重新获取验证码' : r.message;
      }
    } catch (e) {
      if (this.alive) {
        this.statusMsg = '网络波动，正在自动重试…';
        this.schedulePoll(Math.max(this.intervalSec, 8) * 1000);
      }
    }
    this.polling = false;
  }

  private openVerifyPage(): void {
    if (this.userCode !== '') {
      const ok: boolean = this.copyCode(true);
      this.statusMsg = ok ? '验证码已复制并打开 GitHub 登录页，粘贴验证码后点 Authorize 授权即可' :
        '已打开 GitHub 登录页，请手动输入上方验证码并授权';
    }
    this.onOpenUrl(this.verifyUri);
  }

  private showRetryToken(): boolean {
    return this.phase === 'authorizing' && !this.authBusy && this.errorMsg !== '' && this.lastToken !== '';
  }

  private showReacquire(): boolean {
    return this.phase === 'expired' || this.phase === 'error' || this.showRetryToken();
  }

  private shownError(): string {
    if (this.localError !== '') {
      return this.localError;
    }
    if (this.phase === 'authorizing' && !this.authBusy && this.errorMsg !== '') {
      return this.errorMsg;
    }
    return '';
  }

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#99000000')
        .onClick(() => {
          if (!this.authBusy) {
            this.onClose();
          }
        })

      Column() {
        Row() {
          Text('GitHub 网页登录')
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(COLOR_TEXT)
            .layoutWeight(1)
          Text('✕')
            .fontSize(16)
            .fontColor(COLOR_TEXT_DIM)
            .padding({ left: 12, top: 4, bottom: 4 })
            .onClick(() => {
              if (!this.authBusy) {
                this.onClose();
              }
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('使用 GitHub 官方网页授权，不需要创建或粘贴 Token；授权后可在「我的」页面查看 Star、Fork 的仓库。')
          .fontSize(13)
          .fontColor(COLOR_TEXT_DIM)
          .width('100%')
          .lineHeight(19)
          .margin({ top: 8 })

        if (this.phase === 'loading') {
          Row() {
            LoadingProgress()
              .width(20)
              .height(20)
              .color(COLOR_ACCENT)
            Text('正在向 GitHub 申请登录验证码…')
              .fontSize(13)
              .fontColor(COLOR_TEXT_DIM)
              .margin({ left: 8 })
          }
          .width('100%')
          .padding({ top: 22, bottom: 22 })
          .justifyContent(FlexAlign.Center)
        } else if (this.userCode !== '' && this.phase !== 'expired' && this.phase !== 'error') {
          Column() {
            Text('1. 打开 GitHub 登录页，粘贴验证码')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(COLOR_TEXT)
              .width('100%')
            Text('2. 在网页上点击 Authorize / 授权，这里会自动完成登录')
              .fontSize(12)
              .fontColor(COLOR_TEXT_DIM)
              .width('100%')
              .margin({ top: 3 })

            Text(this.userCode)
              .fontSize(32)
              .fontWeight(FontWeight.Bold)
              .fontColor(COLOR_ACCENT)
              .letterSpacing(3)
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ top: 14, bottom: 14 })
              .margin({ top: 12 })
              .backgroundColor(COLOR_SURFACE)
              .borderRadius(14)
              .copyOption(CopyOptions.LocalDevice)

            Text(this.copied ? '验证码已自动复制，可直接在网页粘贴' : '打开网页后请手动输入上方验证码')
              .fontSize(11)
              .fontColor(this.copied ? COLOR_OK : COLOR_TEXT_DIM)
              .width('100%')
              .textAlign(TextAlign.Center)
              .margin({ top: 6 })

            Button(this.phase === 'authorizing' ? '正在登录…' : '复制验证码并打开 GitHub 登录页')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor('#0B1F2A')
              .backgroundColor(COLOR_ACCENT)
              .height(44)
              .borderRadius(22)
              .width('100%')
              .margin({ top: 14 })
              .enabled(this.phase !== 'authorizing')
              .onClick(() => {
                this.openVerifyPage();
              })

            Row() {
              if (this.phase !== 'authorizing') {
                LoadingProgress()
                  .width(14)
                  .height(14)
                  .color(COLOR_ACCENT)
              }
              Text(this.phase === 'authorizing' && this.authBusy ? '正在获取 GitHub 账号信息…' : this.statusMsg)
                .fontSize(12)
                .fontColor(COLOR_ACCENT)
                .margin({ left: 6 })
                .layoutWeight(1)
            }
            .width('100%')
            .margin({ top: 12 })
            .alignItems(VerticalAlign.Center)

            Row() {
              Button('重新复制验证码')
                .fontSize(12)
                .fontColor(COLOR_ACCENT)
                .backgroundColor(COLOR_CARD_LIGHT)
                .height(32)
                .borderRadius(16)
                .padding({ left: 12, right: 12 })
                .enabled(this.phase !== 'authorizing')
                .onClick(() => {
                  const ok: boolean = this.copyCode(true);
                  if (ok) {
                    try {
                      this.getUIContext().getPromptAction().showToast({ message: '验证码已复制', duration: 1800 });
                    } catch (e) {
                      // 忽略
                    }
                  }
                })
              Button('重新获取验证码')
                .fontSize(12)
                .fontColor(COLOR_TEXT_DIM)
                .backgroundColor(COLOR_CARD_LIGHT)
                .height(32)
                .borderRadius(16)
                .padding({ left: 12, right: 12 })
                .margin({ left: 8 })
                .enabled(this.phase !== 'authorizing')
                .onClick(() => {
                  this.begin();
                })
            }
            .width('100%')
            .margin({ top: 10 })
          }
          .width('100%')
          .padding(14)
          .backgroundColor(COLOR_SURFACE)
          .borderRadius(14)
          .margin({ top: 14 })
          .alignItems(HorizontalAlign.Start)
        }

        if (this.showRetryToken()) {
          Text(this.shownError())
            .fontSize(12)
            .fontColor(COLOR_BAD)
            .width('100%')
            .lineHeight(18)
            .margin({ top: 12 })
          Row() {
            Button('重试获取账号信息')
              .fontSize(13)
              .fontColor('#0B1F2A')
              .backgroundColor(COLOR_ACCENT)
              .height(38)
              .borderRadius(19)
              .layoutWeight(1)
              .enabled(!this.authBusy)
              .onClick(() => {
                if (this.lastToken !== '') {
                  this.phase = 'authorizing';
                  this.onToken(this.lastToken);
                }
              })
            Button('重新获取验证码')
              .fontSize(13)
              .fontColor(COLOR_TEXT)
              .backgroundColor(COLOR_CARD_LIGHT)
              .height(38)
              .borderRadius(19)
              .layoutWeight(1)
              .margin({ left: 8 })
              .enabled(!this.authBusy)
              .onClick(() => {
                this.begin();
              })
          }
          .width('100%')
          .margin({ top: 10 })
        } else if (this.localError !== '' && this.phase !== 'ready') {
          Text(this.localError)
            .fontSize(12)
            .fontColor(COLOR_BAD)
            .width('100%')
            .lineHeight(18)
            .margin({ top: 12 })
        }

        if (this.showReacquire() && !this.showRetryToken()) {
          Button(this.authBusy ? '正在登录…' : '重新获取验证码')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor('#0B1F2A')
            .backgroundColor(COLOR_ACCENT)
            .height(42)
            .borderRadius(21)
            .width('100%')
            .margin({ top: 12 })
            .enabled(!this.authBusy)
            .onClick(() => {
              this.begin();
            })
        }

        Row() {
          Button('取消')
            .fontSize(14)
            .fontColor(COLOR_TEXT)
            .backgroundColor(COLOR_CARD_LIGHT)
            .height(42)
            .borderRadius(21)
            .layoutWeight(1)
            .enabled(!this.authBusy)
            .onClick(() => {
              this.onClose();
            })
        }
        .width('100%')
        .margin({ top: 14 })

        Text('验证码 15 分钟内有效；登录令牌只保存在本机应用沙箱，不会上传到第三方服务器，可随时在「我的」页面退出登录清除。')
          .fontSize(11)
          .fontColor(COLOR_TEXT_DIM)
          .width('100%')
          .lineHeight(16)
          .margin({ top: 10 })
      }
      .width('90%')
      .padding(18)
      .backgroundColor(COLOR_CARD)
      .borderRadius(20)
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        // 阻止点击穿透到卡片后方
      })
    }
    .width('100%')
    .height('100%')
    .alignContent(Alignment.Center)
  }
}