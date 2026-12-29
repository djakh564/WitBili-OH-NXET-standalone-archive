import { window } from '@kit.ArkUI';

// The main window is shared by every destination in the entry ability.
class PlaybackScreen {
  private stage?: window.WindowStage;
  private playing: boolean = false;
  private foreground: boolean = false;
  private applied: boolean = false;

  attach(stage?: window.WindowStage): void {
    this.stage = stage;
    this.applied = false;
    this.playing = false;
  }

  setForeground(value: boolean): void {
    this.foreground = value;
    this.update();
  }

  setPlaying(value: boolean): void {
    this.playing = value;
    this.update();
  }

  private update(): void {
    const keepOn = this.foreground && this.playing;
    const stage = this.stage;
    if (!stage || this.applied === keepOn) { return; }
    this.applied = keepOn;
    try {
      stage.getMainWindowSync().setWindowKeepScreenOn(keepOn).then(() => {
        console.info(`[PlaybackScreen] keepOn=${keepOn}`);
      }).catch(() => {
        if (this.stage === stage && this.applied === keepOn) { this.applied = !keepOn; }
        console.warn('[PlaybackScreen] 设置常亮失败');
      });
    } catch (_) {
      this.applied = !keepOn;
      console.warn('[PlaybackScreen] 主窗口不可用');
    }
  }
}

export const playbackScreen = new PlaybackScreen();
