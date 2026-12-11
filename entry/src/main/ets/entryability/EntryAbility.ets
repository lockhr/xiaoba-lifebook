import { Configuration, ConfigurationConstant, UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export default class EntryAbility extends UIAbility {
  private mainWindow?: window.Window;
  private immersive = false;
  private readonly onInsetsChange = (change: window.AvoidAreaOptions): void => {
    if (change.type === window.AvoidAreaType.TYPE_SYSTEM || change.type === window.AvoidAreaType.TYPE_CUTOUT ||
      change.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
      this.updateInsets();
    }
  };

  onWindowStageCreate(stage: window.WindowStage): void {
    this.onConfigurationUpdate(this.context.config);
    this.loadNotebook(stage);
  }

  onConfigurationUpdate(config: Configuration): void {
    AppStorage.setOrCreate('lifebookSystemDark', config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
  }

  onWindowStageDestroy(): void {
    this.mainWindow?.off('avoidAreaChange', this.onInsetsChange);
    AppStorage.delete('lifebookMainWindow');
    this.mainWindow = undefined;
    this.immersive = false;
  }

  private async loadNotebook(stage: window.WindowStage): Promise<void> {
    const win = stage.getMainWindowSync();
    this.mainWindow = win;
    AppStorage.setOrCreate('lifebookMainWindow', win);
    try {
      await win.setWindowLayoutFullScreen(true);
      this.immersive = true;
      this.updateInsets();
      win.on('avoidAreaChange', this.onInsetsChange);
    } catch {
      // Leave the system's safe layout in effect if the window has no immersive capability.
    }
    try {
      await win.setWindowSystemBarProperties({
        statusBarColor: '#00000000', navigationBarColor: '#00000000',
        statusBarContentColor: '#F9EEE0', navigationBarContentColor: '#F9EEE0'
      });
    } catch {
      // Keep the system's bar appearance if this window cannot change it.
    }
    await stage.loadContent('pages/Index');
  }

  private updateInsets(): void {
    const win = this.mainWindow;
    if (!win || !this.immersive) {
      return;
    }
    const system = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
    const cutout = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
    const navigation = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
    AppStorage.setOrCreate('lifebookTopInset', Math.max(system.topRect.height, cutout.topRect.height));
    AppStorage.setOrCreate('lifebookBottomInset',
      Math.max(system.bottomRect.height, navigation.bottomRect.height, cutout.bottomRect.height));
    AppStorage.setOrCreate('lifebookLeftInset', Math.max(system.leftRect.width, cutout.leftRect.width));
    AppStorage.setOrCreate('lifebookRightInset', Math.max(system.rightRect.width, cutout.rightRect.width));
  }
}
