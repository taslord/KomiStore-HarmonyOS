import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';

const DOMAIN: number = 0x0001;
const TAG: string = 'KomiStore';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      try {
        const win: window.Window = windowStage.getMainWindowSync();
        win.setWindowBackgroundColor('#0B0F14');
        // 退出沉浸式全屏：让窗口内容避开顶部状态栏与底部导航条，状态栏正常显示
        win.setWindowLayoutFullScreen(false).catch((e: BusinessError) => {
          hilog.warn(DOMAIN, TAG, 'setWindowLayoutFullScreen failed: %{public}s', JSON.stringify(e));
        });
        // 确保状态栏与底部导航条处于显示状态
        win.setSpecificSystemBarEnabled('status', true).catch((e: BusinessError) => {
          hilog.warn(DOMAIN, TAG, 'enable status bar failed: %{public}s', JSON.stringify(e));
        });
        win.setSpecificSystemBarEnabled('navigationIndicator', true).catch((e: BusinessError) => {
          hilog.warn(DOMAIN, TAG, 'enable navigation bar failed: %{public}s', JSON.stringify(e));
        });
        // 状态栏/导航条配色：深色底 + 白色图标文字，图标清晰可见
        win.setWindowSystemBarProperties({
          statusBarColor: '#0B0F14',
          statusBarContentColor: '#FFFFFF',
          navigationBarColor: '#11171E',
          navigationBarContentColor: '#FFFFFF'
        }).catch((e: BusinessError) => {
          hilog.warn(DOMAIN, TAG, 'setWindowSystemBarProperties failed: %{public}s', JSON.stringify(e));
        });
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'window layout setup failed');
      }
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onBackground');
  }
}