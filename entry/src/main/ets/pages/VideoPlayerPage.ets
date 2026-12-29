import { playbackScreen } from '../utils/PlaybackScreen';
/**
 * 视频播放页面
 *
 * 支持 DASH（IJKPlayer 视频 + DashAudioRenderer 音频分离渲染）
 * 和 MP4（IJKPlayer 一体渲染）两种模式。
 *
 * 导航参数：{ videoCard, cid, qn }
 */

import {
  IjkMediaPlayer,
  OnPreparedListener,
  OnErrorListener,
  OnCompletionListener,
  OnVideoSizeChangedListener,
  OnBufferingUpdateListener,
  OnSeekCompleteListener,
  OnInfoListener
} from '@ohos/ijkplayer';
import { common } from '@kit.AbilityKit';
import { VideoCard } from '../model/ContentCard';
import { getDashPlayUrl, DashPlayUrlResult } from '../api/VideoStreamApi';
import { av2bv } from '../api/CommonApi';
import { WatchProgress } from '../utils/WatchProgress';
import { commentIndex, resumePosition, retryQuality } from '../utils/PlaybackPolicy';
import { isWatchQn } from '../utils/QualityPolicy';
import { DashAudioRenderer, AudioRenderState } from '../utils/DashAudioRenderer';
import { BarrageView, BarrageController, BarrageItem, BarrageOption } from '@esky/barrage';
import { getDanmakuItems, DanmakuData, createBarrageItem } from '../api/DanmakuApi';
import { VideoQuality } from '../api/VideoDetailApi';
import batteryInfo from '@ohos.batteryInfo';
import vibrator from '@ohos.vibrator';
import { audio as harmoniousAudio } from '@kit.AudioKit';
import { LengthMetrics, window } from '@kit.ArkUI';
import { applyDefaultPlayerOptions, setupPlayerHeaders, formatTime } from '../utils/VideoPlayerUtils';
import { VideoPlayerMoreSheetContent } from '../components/VideoPlayerMoreSheetContent';

@Component
export struct VideoPlayerPage {
  @StorageProp('AccentColor') accentColor: string = '#FB7299';
  @Consume('pageStack') pageStack: NavPathStack;
  // ===== 导航参数 =====
  @State videoCard: VideoCard | null = null;
  @State cid: number = 0;
  @State qn: number = 80;
  // ===== 播放器状态 =====
  @State videoUrl: string = '';
  @State audioUrl: string = '';
  @State isDashStream: boolean = false;
  @State isLoading: boolean = true;
  @State errorMsg: string = '';
  @State isPlaying: boolean = false;
  @State playSpeed: number = 1.0;
  // ===== 音频 =====
  @State stateText: string = '';
  // ===== 手势缩放与拖拽 =====
  @State curScale: number = 1.0;
  @State curOffsetX: number = 0;
  @State curOffsetY: number = 0;
  @State containerWidth: number = 0;
  @State containerHeight: number = 0;
  @State private baseWidth: number = 0;
  @State private baseHeight: number = 0;
  // ===== 弹幕 =====
  private barrageController: BarrageController = new BarrageController();
  @State barrageReady: boolean = false;
  // ===== UI 控制 =====
  @State showControls: boolean = false;
  @State showMoreSheet: boolean = false;
  @State currentSpeed: number = 1.0;
  @State currentProgress: number = 0;
  private isSeeking: boolean = false;
  @State isSeekLoading: boolean = false;
  @State isBuffering: boolean = false;
  @State isReconnecting: boolean = false;
  @State retryCount: number = 0;
  private restarting: boolean = false;
  private prepared: boolean = false;
  private disposed: boolean = false;
  private generation: number = 0;
  private nativeActive: boolean = false;
  private retryTimer: number = -1;
  private prepareTimer: number = -1;
  private progressTimer: number = -1;
  private stableSince: number = 0;
  private backupUrl: string = '';
  private watch: WatchProgress | undefined = undefined;
  private initialPosition: Promise<number> | undefined = undefined;
  private finished: boolean = false;
  private continuePlaying: boolean = true;
  private loadingComments: boolean = false;
  private commentsLoaded: boolean = false;
  private canvasReady: boolean = false;
  private savedPositionOnError: number = 0;
  private readonly MAX_RETRY: number = 3;
  @State totalDuration: number = 0;
  @State wasPlayingBeforeSheet: boolean = false;
  @State danmakuEnabled: boolean = false;
  @State currentVolume: number = 0.8;
  @State currentBrightness: number = 0.5;
  @State batteryLevel: number = 100;
  @State availableQualities: VideoQuality[] = [];
  @State currentQnName: string = '';
  // ===== 视频尺寸 =====
  @State private videoWidth: number = 16;
  @State private videoHeight: number = 9;
  private audioRenderer: DashAudioRenderer | null = null;
  private audioWaiting: boolean = false;
  private audioInitStarted: boolean = false;
  private syncTimerId: number | undefined = undefined;
  private lastAudioSeekMs: number = 0;
  private readonly MIN_SCALE: number = 0.5;
  private readonly MAX_SCALE: number = 3.0;
  private maxOffsetX: number = 0;
  private minOffsetX: number = 0;
  private maxOffsetY: number = 0;
  private minOffsetY: number = 0;
  private saveScale: number = 1.0;
  private saveOffsetX: number = 0;
  private saveOffsetY: number = 0;
  private speedBeforeLongPress: number = 1.0;
  // ===== IJKPlayer =====
  private mIjkMediaPlayer = IjkMediaPlayer.getInstance();
  private mContext: object | undefined = undefined;
  private readonly XCOMPONENT_ID: string = 'xcomponentId';
  private xcController: XComponentController = new XComponentController();
  private danmakuDataList: Array<DanmakuData> = [];
  private danmakuIndex: number = 0;
  private danmakuTimer: number | undefined = undefined;
  private lastCheckedPosition: number = 0;
  // ===== 历史记录上报 =====
  private controlsTimerId: number | undefined = undefined;
  private seekTimeout: number = -1;
  private noticeTimeout: number = -1;
  private audioResumeTimeout: number = -1;


  pause(): void {
    this.saveProgress();
    this.stopPlaybackTimers();
    try {
      this.mIjkMediaPlayer.pause();
    } catch (_e) { /* ignore */
    }
    if (this.isDashStream && this.audioRenderer) {
      this.audioRenderer.pause();
    }
    this.isPlaying = false;
    if (this.canvasReady) { this.barrageController.pause(); }
  }

  resume(seekMs?: number): void {
    if (!this.prepared || this.disposed) { return; }
    this.finished = false;
    try {
      if (seekMs !== undefined) {
        this.mIjkMediaPlayer.seekTo(String(Math.round(seekMs)));
      }
      this.mIjkMediaPlayer.start();
    } catch (_) {
      this.scheduleRetry('启动播放失败');
      return;
    }
    if (this.isDashStream && this.audioRenderer && !this.isBuffering) {
      if (seekMs !== undefined) {
        this.audioRenderer.seekTo(seekMs);
      }
      this.audioWaiting = false;
      this.audioRenderer.play();
    }
    this.isPlaying = true;
    playbackScreen.setPlaying(true);
    if (this.isDashStream && this.audioRenderer) { this.startSyncTimer(); }
    this.stableSince = Date.now();
    this.startDanmakuTimer();
    if (this.progressTimer < 0) {
      this.progressTimer = setInterval(() => {
        if (!this.isBuffering && this.isPlaying) {
          this.saveProgress();
          if (Date.now() - this.stableSince >= 30000) { this.retryCount = 0; }
        }
      }, 10000);
    }
  }

  private saveProgress(): void {
    if (this.prepared && !this.finished && !this.isSeekLoading) {
      this.watch?.save(this.getVideoPosition());
    }
  }

  private stopPlaybackTimers(): void {
    playbackScreen.setPlaying(false);
    this.stopSyncTimer();
    clearTimeout(this.audioResumeTimeout);
    if (this.progressTimer >= 0) { clearInterval(this.progressTimer); }
    this.progressTimer = -1;
    this.stopDanmakuTimer();
  }

  togglePlayPause(): void {
    if (this.isPlaying) {
      this.pause();
    } else {
      this.resume();
    }
  }

  seekTo(positionMs: number): void {
    let pos: number = Math.round(Math.max(0, positionMs));
    this.isSeekLoading = true;
    clearTimeout(this.seekTimeout);
    this.seekTimeout = setTimeout(() => {
      this.isSeekLoading = false;
    }, 3000);
    try {
      this.mIjkMediaPlayer.seekTo(String(pos));
    } catch (_e) {
      this.isSeekLoading = false;
    }
    if (this.isDashStream && this.audioRenderer) {
      this.audioRenderer.seekTo(pos);
    }
    this.finished = false;
    this.danmakuIndex = commentIndex(this.danmakuDataList, pos / 1000);
    this.lastCheckedPosition = pos / 1000;
    if (this.canvasReady) { this.barrageController.clearInScreen(); }
  }

  setSpeed(speed: number): void {
    try {
      console.info("[IjkPlayer] Try change speed to " + speed)
      this.mIjkMediaPlayer.setSpeed(String(speed) + 'f');
    } catch (e) {
      console.error("[IjkPlayer] 变速失败，原因：" + JSON.stringify(e))
    }
    if (this.isDashStream && this.audioRenderer) {
      this.audioRenderer.setSpeed(speed);
    }
  }

  // ===================================================================
  //  生命周期
  // ===================================================================

  aboutToDisappear(): void {
    this.saveProgress();
    this.disposed = true;
    this.generation++;
    clearTimeout(this.retryTimer);
    this.stopPlaybackTimers();
    this.releasePlayer();
    this.releaseAudio();
    this.clearControlsTimer();
    clearTimeout(this.seekTimeout);
    clearTimeout(this.noticeTimeout);
  }

  build() {
    NavDestination() {
      Stack() {
        // ── 内层：视频内容 + 弹幕 + 原有手势 ──
        Stack() {
          if (this.isLoading) {
            LoadingProgress().width(40).height(40).align(Alignment.Center)
          } else if (this.errorMsg) {
            Column({ space: 10 }) {
              Text(this.errorMsg).fontSize(14).fontColor(Color.White).textAlign(TextAlign.Center)
              if (this.videoCard && this.cid > 0) {
                Button('重新播放').onClick(() => {
                  this.retryCount = 0;
                  this.errorMsg = '';
                  this.isLoading = true;
                  this.fetchPlayUrl();
                })
              }
            }.width('75%')
          } else {
            XComponent({
              id: this.XCOMPONENT_ID,
              type: XComponentType.SURFACE,
              controller: this.xcController,
              libraryname: 'ijkplayer_napi'
            })
              .onLoad((context: object) => {
                this.mContext = context;
                this.startPlay();
              })
              .onDestroy(() => {
                this.saveProgress();
                this.mContext = undefined;
                this.releasePlayer();
              })
              .width(this.baseWidth * this.curScale)
              .height(this.baseHeight * this.curScale)
              .translate({ x: this.curOffsetX, y: this.curOffsetY })

            if (this.isReconnecting) {
              Column() {
                LoadingProgress().width(40).height(40).color(Color.White)
                Text('正在重连 (' + this.retryCount + '/' + this.MAX_RETRY + ')')
                  .fontSize(12)
                  .fontColor(Color.White)
                  .margin({ top: 8 })
              }
              .justifyContent(FlexAlign.Center)
              .backgroundColor('rgba(0,0,0,0.3)')
              .borderRadius(12)
              .padding(16)
            } else if (this.isBuffering) {
              Column() {
                LoadingProgress().width(40).height(40).color(Color.White)
                Text('加载中')
                  .fontSize(12)
                  .fontColor(Color.White)
                  .margin({ top: 8 })
              }
              .justifyContent(FlexAlign.Center)
              .backgroundColor('rgba(0,0,0,0.3)')
              .borderRadius(12)
              .padding(16)
            }

            if (this.stateText) {
              Row() {
                Text(this.stateText)
                  .fontSize(12)
                  .fontColor('#AAAAAA')
                  .padding({
                    left: 8,
                    right: 8,
                    top: 4,
                    bottom: 4
                  })
                  .backgroundColor('rgba(0,0,0,0.5)')
                  .borderRadius(8)
              }
              .position({ x: 0, y: 8 })
              .justifyContent(FlexAlign.Center)
              .width('100%')
            }

            if (this.barrageReady && this.danmakuEnabled) {
              BarrageView({
                barrageController: this.barrageController,
                option: {
                  maxLine: 3,
                  speed: 1.5,
                  textAlpha: 0.7,
                  isShowFPS: false
                } as BarrageOption,
                onCanvasReady: () => {
                  this.canvasReady = true;
                  this.startDanmakuTimer();
                },
                onTouchBarrage: (item: BarrageItem) => {
                  console.info('[VideoPlayerPage] 点击弹幕: ' + item.text);
                }
              }).width('100%').height('100%')
            }
          }
        }
        .width('100%').height('100%')
        .clip(true)
        .align(Alignment.Center)
        .onAreaChange((_: Area, newValue: Area) => {
          this.containerWidth = newValue.width as number;
          this.containerHeight = newValue.height as number;
          this.calcBaseSize();
          this.calcBoundary();
        })
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            TapGesture({ count: 2 }).onAction(() => {
              this.onDoubleTap();
            }),
            PinchGesture()
              .onActionStart(() => {
                this.onPinchStart();
              })
              .onActionUpdate((e) => {
                this.onPinchUpdate(e);
              })
              .onActionEnd(() => {
                this.onPinchEnd();
              }),
            PanGesture({ fingers: 1, distance: 3 })
              .onActionStart(() => {
                this.onPanStart();
              })
              .onActionUpdate((e) => {
                this.onPanUpdate(e);
              })
              .onActionEnd(() => {
                this.onPanEnd();
              }),
            LongPressGesture({ duration: 500 })
              .onAction(() => {
                this.onLongPressStart();
              })
              .onActionEnd(() => {
                this.onLongPressEnd();
              })
          )
        )
        .focusable(true)
        .focusOnTouch(true)
        .defaultFocus(!this.showMoreSheet)
        .onDigitalCrown((event: CrownEvent) => {
          event.stopPropagation();
          this.onDigitalCrownAction(event);
        })

        // ── Controls 覆盖层 ──
        Column() {
          this.ControlsOverlay()
        }
        .visibility(this.showControls ? Visibility.Visible : Visibility.Hidden)
        .animation({ duration: 100, curve: Curve.EaseOut })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Black)
      .gesture(
        TapGesture({ count: 1 }).onAction(() => {
          this.onSingleTap();
        })
      )
      .bindSheet($$this.showMoreSheet, this.MoreSheet(), {
        detents: [SheetSize.MEDIUM,SheetSize.LARGE],
        backgroundColor: 'rgba(28,28,30,0.45)',
        blurStyle: BlurStyle.BACKGROUND_THIN,
        onDisappear: () => {
          this.isSeeking = false;
          if (this.wasPlayingBeforeSheet && this.prepared && !this.isPlaying) {
            this.resume();
          }
        }
      })
    }
    .hideBackButton(true).hideTitleBar(true)
    .onReady((context: NavDestinationContext) => {
      let param = context.pathInfo.param as Record<string, Object>;
      if (param) {
        this.videoCard = param['videoCard'] as VideoCard;
        this.cid = param['cid'] as number;
        if (param['qn'] !== undefined) {
          this.qn = param['qn'] as number;
        }
      }
      if (this.videoCard && this.cid > 0) {
        this.watch = new WatchProgress(this.videoCard.aid, this.cid);
        this.initialPosition = this.watch.restore();
        this.fetchPlayUrl();
      } else {
        this.errorMsg = '参数错误';
        this.isLoading = false;
      }
    })
  }

  // ===================================================================
  //  播放地址获取
  // ===================================================================

  getVideoPosition(): number {
    try {
      return this.mIjkMediaPlayer.getCurrentPosition();
    } catch (_e) {
      return -1;
    }
  }

  // ===================================================================
  //  DASH 音频渲染
  // ===================================================================

  getCurrentPosition(): number {
    if (this.isDashStream && this.audioRenderer) {
      let audioPos = this.audioRenderer.getCurrentPositionMs();
      if (audioPos > 0) {
        return audioPos;
      }
    }
    return this.getVideoPosition();
  }

  getDuration(): number {
    try {
      return this.mIjkMediaPlayer.getDuration();
    } catch (_e) {
      return -1;
    }
  }

  // ===================================================================
  //  音画同步
  // ===================================================================

  toggleDanmaku(): void {
    this.danmakuEnabled = !this.danmakuEnabled;
    if (this.danmakuEnabled) {
      this.loadDanmaku();
    } else {
      this.stopDanmakuTimer();
      if (this.canvasReady) {
        this.barrageController.pause();
        this.barrageController.clearInScreen();
      }
      this.canvasReady = false;
    }
  }

  showControlsWithTimer(): void {
    if (!this.prepared) { return; }
    this.showControls = true;
    this.clearControlsTimer();
    this.controlsTimerId = setTimeout(() => {
      this.showControls = false;
    }, 5000);
  }

  clearControlsTimer(): void {
    if (this.controlsTimerId !== undefined) {
      clearTimeout(this.controlsTimerId);
      this.controlsTimerId = undefined;
    }
  }

  hideControls(): void {
    this.showControls = false;
    this.clearControlsTimer();
  }

  // ===================================================================
  //  工具方法
  // ===================================================================

  openMoreSheet(): void {
    this.wasPlayingBeforeSheet = this.isPlaying;
    this.pause();
    this.currentProgress = this.getCurrentPosition();
    this.totalDuration = this.getDuration();
    this.showMoreSheet = true;
    this.initMoreSheetState();
  }

  onSingleTap(): void {
    if (this.showControls) {
      this.hideControls();
    } else {
      this.showControlsWithTimer();
    }
  }

  @Builder
  ControlsOverlay() {
    Column() {
      Row() {
        Button() {
          Text('←').fontSize(22).fontColor(Color.White)
        }
        .width(44)
        .height(44)
        .backgroundColor('rgba(0,0,0,0.45)')
        .borderRadius(22)
        .onClick(() => {
          this.clearControlsTimer();
          this.pageStack.pop();
        })

        Blank()
      }
      .width('100%')
      .padding({ left: 16, top: 56 })

      Blank()

      Row() {
        Button() {
          Column() {
            Text("∷")
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
            Text("更多")
              .fontSize(7)
              .fontColor(Color.White)
              .margin({ top: 8 })
          }
        }
        .width(56)
        .height(56)
        .backgroundColor('rgba(0,0,0,0.45)')
        .borderRadius(28)
        .onClick(() => {
          this.clearControlsTimer();
          this.openMoreSheet();
        })

        Blank()

        Button() {
          Column() {
            SymbolGlyph($r("sys.symbol.sort"))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor([this.danmakuEnabled ? this.accentColor : Color.White])
            Text(this.danmakuEnabled ? '弹幕开' : '弹幕关')
              .fontSize(7)
              .fontColor(this.danmakuEnabled ? this.accentColor : Color.White)
              .margin({ top: 8 })
          }
        }
        .width(56)
        .height(56)
        .backgroundColor(
          this.danmakuEnabled ? '#4D' + this.accentColor.slice(1) : 'rgba(0,0,0,0.45)'
        )
        .borderRadius(28)
        .onClick(() => {
          this.toggleDanmaku();
        })
      }
      .width('100%')
      .padding({ left: 24, right: 24 })

      Blank()

      Row() {
        Blank()
        Button() {
          SymbolGlyph(
            this.isPlaying ? $r("sys.symbol.pause_round_triangle_fill") : $r("sys.symbol.play_circle_fill"))
            .fontSize(20).fontColor([Color.White])
        }
        .width(64)
        .height(64)
        .backgroundColor('rgba(0,0,0,0.45)')
        .borderRadius(32)
        .onClick(() => {
          this.togglePlayPause();
          this.clearControlsTimer();
          this.showControlsWithTimer();
        })
        Blank()
      }
      .width('100%')
      .padding({ bottom: 56 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('rgba(0,0,0,0.30)')
    .onClick(() => {
      this.hideControls();
    })
  }

  @Builder
  MoreSheet() {
    VideoPlayerMoreSheetContent({
      currentProgress: this.currentProgress,
      totalDuration: this.totalDuration,
      isSeekLoading: this.isSeekLoading,
      currentSpeed: this.currentSpeed,
      currentVolume: this.currentVolume,
      currentBrightness: this.currentBrightness,
      availableQualities: this.availableQualities,
      currentQn: this.qn,
      batteryLevel: this.batteryLevel,
      onSeekStart: (): void => {
        this.isSeeking = true;
      },
      onSeek: (value: number): void => {
        this.isSeeking = false;
        this.currentProgress = value;
        this.seekTo(value);
      },
      onSpeedChange: (speed: number): void => {
        this.currentSpeed = speed;
        this.setSpeed(speed);
      },
      onVolumeChange: (value: number): void => {
        this.currentVolume = value;
        try {
          let audioManager = harmoniousAudio.getAudioManager();
          audioManager.setVolume(
            harmoniousAudio.AudioVolumeType.MEDIA,
            Math.round(value * 15),
            (_err: Error) => {
            }
          );
        } catch (_e) { /* ignore */
        }
      },
      onBrightnessChange: (value: number): void => {
        this.currentBrightness = value;
        try {
          let uiContext = AppStorage.get<common.UIAbilityContext>('UiAbilityContext');
          if (uiContext) {
            window.getLastWindow(uiContext).then((win: window.Window) => {
              win.setWindowBrightness(value);
            });
          }
        } catch (_e) { /* ignore */
        }
      },
      onQualitySwitch: (qn: number): void => {
        this.switchQuality(qn);
      }
    })
  }

  private async fetchPlayUrl(): Promise<void> {
    const token = ++this.generation;
    try {
      const card = this.videoCard!;
      const result: DashPlayUrlResult = await getDashPlayUrl(card.bvid || av2bv(card.aid), this.cid, this.qn);
      const initial = this.initialPosition ? await this.initialPosition : 0;
      if (this.disposed || token !== this.generation) { return; }
      if (this.initialPosition) {
        this.savedPositionOnError = initial;
        this.initialPosition = undefined;
      }
      this.videoUrl = result.videoUrl;
      this.backupUrl = result.backupVideoUrl;
      this.audioUrl = result.audioUrl;
      this.isDashStream = result.isDash;
      this.qn = result.actualQn;
      const qualities: VideoQuality[] = [];
      this.currentQnName = '';
      for (let i = 0; i < result.acceptQuality.length; i++) {
        const id = result.acceptQuality[i];
        if (!isWatchQn(id)) { continue; }
        const label = result.acceptDescription[i] || String(id);
        qualities.push({ name: label, qn: id });
        if (id === this.qn) { this.currentQnName = label; }
      }
      this.availableQualities = qualities;
      this.isLoading = false;
      // First load creates the surface. Retries reuse it without racing onDestroy.
      if (this.mContext) { this.startPlay(); }
    } catch (_) {
      if (token === this.generation) { this.scheduleRetry('获取播放地址失败'); }
    }
  }

  private switchQuality(newQn: number): void {
    if (!this.prepared || newQn === this.qn || !isWatchQn(newQn)) { return; }
    this.continuePlaying = this.wasPlayingBeforeSheet || this.isPlaying;
    this.savedPositionOnError = Math.max(0, this.getVideoPosition());
    this.retryCount = 0;
    this.qn = newQn;
    this.showMoreSheet = false;
    this.isReconnecting = true;
    this.stopStream();
    this.fetchPlayUrl();
  }

  private stopStream(): void {
    this.generation++;
    this.hideControls();
    this.isPlaying = false;
    this.isBuffering = false;
    clearTimeout(this.seekTimeout);
    this.isSeekLoading = false;
    this.stopPlaybackTimers();
    if (this.canvasReady) {
      this.barrageController.pause();
      this.barrageController.clearInScreen();
    }
    this.releaseAudio();
    this.releasePlayer();
  }

  private scheduleRetry(reason: string): void {
    if (this.disposed || this.retryTimer >= 0) { return; }
    if (this.prepared) {
      const pos = this.getVideoPosition();
      if (pos > 0) { this.savedPositionOnError = pos; }
      this.continuePlaying = this.isPlaying || (this.showMoreSheet && this.wasPlayingBeforeSheet);
    }
    this.stopStream();
    if (this.retryCount >= this.MAX_RETRY) {
      this.canvasReady = false;
      this.barrageReady = false;
      this.errorMsg = reason;
      this.isReconnecting = false;
      this.isLoading = false;
      return;
    }
    this.retryCount++;
    this.isReconnecting = true;
    this.retryTimer = setTimeout(() => {
      this.retryTimer = -1;
      if (this.disposed) { return; }
      if (this.retryCount === 1 && this.backupUrl && this.mContext) {
        this.videoUrl = this.backupUrl;
        this.backupUrl = '';
        this.startPlay();
        return;
      }
      this.qn = retryQuality(this.qn, this.availableQualities.map((q: VideoQuality) => q.qn));
      this.fetchPlayUrl();
    }, this.retryCount * 800);
  }

  private async startAudioRendering(): Promise<void> {
    if (this.audioInitStarted) {
      return;
    }
    this.audioInitStarted = true;
    const token = this.generation;

    try {
      let uiContext = AppStorage.get<common.UIAbilityContext>('UiAbilityContext');
      if (!uiContext) {
        this.setStateText('音频不可用');
        return;
      }

      this.audioRenderer = new DashAudioRenderer();
      this.audioRenderer.onStateChange((state: AudioRenderState) => {
        if (token === this.generation && !this.disposed && state === AudioRenderState.PLAYING) {
          this.setStateText('音频已同步');
        }
      });

      this.setStateText('音频加载中...');
      const renderer = this.audioRenderer;
      await renderer.init(this.audioUrl);
      if (token !== this.generation || this.disposed) {
        renderer.release();
        return;
      }

      let videoPosMs: number = this.getVideoPosition();
      if (videoPosMs > 500) {
        this.audioRenderer.seekTo(videoPosMs);
      }
      renderer.setSpeed(this.currentSpeed);
      if (this.isPlaying && !this.isBuffering) {
        renderer.play();
      } else {
        this.audioWaiting = true;
      }
      if (this.isPlaying) { this.startSyncTimer(); }
      this.setStateText('音频就绪');
    } catch (e) {
      if (token !== this.generation || this.disposed) { return; }
      console.error('[VideoPlayerPage] 音频初始化失败: ' + String(e));
      this.setStateText('音频不可用');
    }
  }

  private setStateText(content: string): void {
    this.stateText = content;
    clearTimeout(this.noticeTimeout);
    this.noticeTimeout = setTimeout(() => {
      this.stateText = '';
    }, 3000);
  }

  private startSyncTimer(): void {
    this.stopSyncTimer();
    this.syncTimerId = setInterval(() => this.syncAudioWithVideo(), 2000);
  }

  // ===================================================================
  //  IJKPlayer 播放初始化
  // ===================================================================

  private stopSyncTimer(): void {
    if (this.syncTimerId !== undefined) {
      clearInterval(this.syncTimerId);
      this.syncTimerId = undefined;
    }
  }

  // ===================================================================
  //  UI 控制按钮
  // ===================================================================

  private handleBufferingStart(): void {
    this.isBuffering = true;
    if (this.prepared) {
      clearTimeout(this.prepareTimer);
      const token = this.generation;
      this.prepareTimer = setTimeout(() => {
        if (this.isBuffering && this.isPlaying && token === this.generation) { this.scheduleRetry('缓冲超时'); }
      }, 15000);
    }
    this.stopDanmakuTimer();
    if (this.canvasReady) { this.barrageController.pause(); }
    if (this.isDashStream && this.audioRenderer) {
      let audioState: AudioRenderState = this.audioRenderer.getState();
      if (audioState === AudioRenderState.PLAYING) {
        this.audioRenderer.pause();
      }
    }
  }

  private handleBufferingEnd(): void {
    if (this.prepared) { clearTimeout(this.prepareTimer); }
    this.isBuffering = false;
    this.stableSince = Date.now();
    this.startDanmakuTimer();
    if (this.isDashStream && this.audioRenderer && this.isPlaying) {
      let audioState: AudioRenderState = this.audioRenderer.getState();
      if (this.audioWaiting || audioState === AudioRenderState.PAUSED) {
        this.audioWaiting = false;
        let videoPosMs: number = this.getVideoPosition();
        if (videoPosMs > 0) {
          this.audioRenderer.seekTo(videoPosMs);
          clearTimeout(this.audioResumeTimeout);
          this.audioResumeTimeout = setTimeout(() => {
            if (this.isPlaying && !this.isBuffering && this.audioRenderer) {
              this.audioRenderer.play();
            }
          }, 200);
        } else {
          this.audioRenderer.play();
        }
      }
    }
  }

  private syncAudioWithVideo(): void {
    if (!this.audioRenderer) {
      return;
    }
    let audioState: AudioRenderState = this.audioRenderer.getState();
    if (audioState === AudioRenderState.ERROR || audioState === AudioRenderState.RELEASED) {
      return;
    }
    if (this.isBuffering) {
      return;
    }

    try {
      let videoPosMs: number = this.getVideoPosition();

      if (this.isPlaying && audioState === AudioRenderState.PAUSED) {
        this.audioRenderer.play();
      } else if (!this.isPlaying && audioState === AudioRenderState.PLAYING) {
        this.audioRenderer.pause();
      }

      if (this.isPlaying && videoPosMs >= 0) {
        let elapsedSinceSeek: number = Date.now() - this.lastAudioSeekMs;
        if (elapsedSinceSeek > 3000) {
          this.audioRenderer.syncPosition(videoPosMs);
        }
      }
    } catch (_e) { /* ignore */
    }
  }

  private onAudioSeek(): void {
    this.lastAudioSeekMs = Date.now();
  }

  private async loadDanmaku(): Promise<void> {
    if (this.loadingComments || this.commentsLoaded) { return; }
    this.loadingComments = true;
    try {
      const all = await getDanmakuItems(this.cid);
      if (this.disposed) { return; }
      const step = Math.max(1, all.length / 1000);
      for (let i = 0; i < all.length; i += step) {
        const item = all[Math.floor(i)];
        if (Number.isFinite(item.time)) { this.danmakuDataList.push(item); }
      }
      this.commentsLoaded = true;
      this.startDanmakuTimer();
    } catch (_) {
      if (!this.disposed) { this.setStateText('弹幕加载失败，请重新开启'); }
    } finally {
      this.loadingComments = false;
    }
  }

  private startDanmakuTimer(): void {
    if (!this.canvasReady || !this.danmakuEnabled || !this.isPlaying || this.isBuffering ||
      this.disposed || this.danmakuTimer !== undefined || this.danmakuDataList.length === 0) { return; }
    this.barrageController.start();
    this.lastCheckedPosition = Math.max(0, this.getVideoPosition() / 1000);
    this.danmakuIndex = commentIndex(this.danmakuDataList, this.lastCheckedPosition);
    this.danmakuTimer = setInterval(() => this.syncDanmaku(), 500);
  }

  private stopDanmakuTimer(): void {
    if (this.danmakuTimer !== undefined) {
      clearInterval(this.danmakuTimer);
      this.danmakuTimer = undefined;
    }
  }

  private syncDanmaku(): void {
    if (!this.isPlaying || this.isBuffering || this.isSeekLoading || !this.canvasReady) { return; }
    const now = this.getVideoPosition() / 1000;
    if (now < 0 || now === this.lastCheckedPosition) { return; }
    const items = this.danmakuDataList;
    if (now < this.lastCheckedPosition || (this.danmakuIndex < items.length && items[this.danmakuIndex].time < now - 0.6)) {
      this.danmakuIndex = commentIndex(items, now - 0.6);
    }
    this.lastCheckedPosition = now;
    // One item per tick; drop a dense burst instead of replaying it later.
    if (this.danmakuIndex < items.length && items[this.danmakuIndex].time <= now) {
      this.barrageController.addBarrage(createBarrageItem(items[this.danmakuIndex]));
      this.danmakuIndex = commentIndex(items, now + 0.001);
    }
  }

  private startPlay(): void {
    if (this.disposed || this.nativeActive) { return; }
    const token = ++this.generation;
    if (!this.videoUrl || !this.mContext) {
      this.errorMsg = '播放器初始化失败';
      return;
    }

    try {
      this.mIjkMediaPlayer = IjkMediaPlayer.getInstance();
      this.mIjkMediaPlayer.setDebug(false);
      this.mIjkMediaPlayer.setContext(this.mContext, this.XCOMPONENT_ID);
      this.mIjkMediaPlayer.native_setup();
      this.nativeActive = true;

      applyDefaultPlayerOptions(this.mIjkMediaPlayer);

      this.mIjkMediaPlayer.setOnPreparedListener({
        onPrepared: () => {
          if (token !== this.generation || this.disposed) { return; }
          clearTimeout(this.prepareTimer);
          this.prepared = true;
          this.isBuffering = false;
          this.isReconnecting = false;
          this.stableSince = Date.now();
          this.totalDuration = this.getDuration();
          const pos = this.restarting ? this.savedPositionOnError :
            resumePosition(this.savedPositionOnError, this.totalDuration);
          if (!this.restarting && pos > 0) { this.setStateText('已续播至 ' + formatTime(pos)); }
          this.restarting = true;
          this.savedPositionOnError = 0;
          if (this.continuePlaying && !this.showMoreSheet) {
            this.resume(pos > 0 ? pos : undefined);
          } else if (pos > 0) {
            this.seekTo(pos);
          }
          if (token !== this.generation) { return; }
          if (this.currentSpeed !== 1) { this.setSpeed(this.currentSpeed); }
          if (this.isDashStream && this.audioUrl) { this.startAudioRendering(); }
          this.barrageReady = true;
        }
      } as OnPreparedListener);

      this.mIjkMediaPlayer.setOnErrorListener({
        onError: (what: number, extra: number) => {
          if (token === this.generation) { this.scheduleRetry(`播放失败 (${what},${extra})`); }
        }
      } as OnErrorListener);

      this.mIjkMediaPlayer.setOnCompletionListener({
        onCompletion: () => {
          if (token !== this.generation || !this.prepared) { return; }
          this.finished = true;
          this.watch?.save(Math.max(0, this.totalDuration, this.getVideoPosition()), true);
          this.pause();
        }
      } as OnCompletionListener);

      this.mIjkMediaPlayer.setOnVideoSizeChangedListener({
        onVideoSizeChanged: (width: number, height: number) => {
          if (token !== this.generation || this.disposed) { return; }
          if (width > 0 && height > 0) {
            this.videoWidth = width;
            this.videoHeight = height;
            this.calcBaseSize();
            this.calcBoundary();
          }
        }
      } as OnVideoSizeChangedListener);

      this.mIjkMediaPlayer.setOnSeekCompleteListener({
        onSeekComplete: () => {
          if (token !== this.generation || this.disposed) { return; }
          clearTimeout(this.seekTimeout);
          this.isSeekLoading = false;
          this.onAudioSeek();
          const pos = this.getVideoPosition();
          if (this.showMoreSheet && !this.isSeeking && pos >= 0) { this.currentProgress = pos; }
          if (pos > 0 && this.isDashStream && this.audioRenderer) {
            this.audioRenderer.syncPosition(pos);
          }
        }
      } as OnSeekCompleteListener);

      this.mIjkMediaPlayer.setOnBufferingUpdateListener({
        onBufferingUpdate: (_percent: number) => {
        }
      } as OnBufferingUpdateListener);

      this.mIjkMediaPlayer.setOnInfoListener({
        onInfo: (what: number, _extra: number) => {
          if (token !== this.generation || this.disposed) { return; }
          if (what === 701) {
            this.handleBufferingStart();
          } else if (what === 702) {
            this.handleBufferingEnd();
          }
        }
      } as OnInfoListener);

      this.mIjkMediaPlayer.setMessageListener(); //不加这行就会SIGSEGV！！！！别问我怎么知道的，Debug了一整天😇

      setupPlayerHeaders(this.mIjkMediaPlayer);
      this.mIjkMediaPlayer.setDataSource(this.videoUrl);

      this.isBuffering = true;
      this.prepareTimer = setTimeout(() => {
        if (token === this.generation && !this.prepared) { this.scheduleRetry('加载超时'); }
      }, 15000);
      this.mIjkMediaPlayer.prepareAsync();
    } catch (e) {
      this.scheduleRetry('播放器初始化失败');
    }
  }

  // ===================================================================
  //  清理
  // ===================================================================

  private initMoreSheetState(): void {
    // 电池
    try {
      this.batteryLevel = batteryInfo.batterySOC;
    } catch (_e) {
      this.batteryLevel = -1;
    }
    // 亮度
    try {
      let uiContext = AppStorage.get<common.UIAbilityContext>('UiAbilityContext');
      if (uiContext) {
        window.getLastWindow(uiContext).then((win: window.Window) => {
          let val: number = win.getWindowProperties().brightness;
          if (val >= 0) {
            this.currentBrightness = val;
          }
        });
      }
    } catch (_e) {
      this.currentBrightness = 0.5;
    }
    // 音量
    try {
      let audioManager = harmoniousAudio.getAudioManager();
      audioManager.getVolume(harmoniousAudio.AudioVolumeType.MEDIA, (_err: Error, vol: number) => {
        this.currentVolume = vol / 15;
      });
    } catch (_e) {
      this.currentVolume = 0.8;
    }
  }

  // ===================================================================
  //  手势
  // ===================================================================

  private releaseAudio(): void {
    this.stopSyncTimer();
    this.audioRenderer?.release();
    this.audioRenderer = null;
    this.audioWaiting = false;
    this.audioInitStarted = false;
  }

  private releasePlayer(): void {
    clearTimeout(this.prepareTimer);
    this.prepared = false;
    if (!this.nativeActive) { return; }
    this.nativeActive = false;
    try {
      this.mIjkMediaPlayer.stop();
    } catch (_) { /* stop may fail during prepare */ }
    try {
      this.mIjkMediaPlayer.release();
    } catch (_e) { /* ignore */
    }
  }

  private calcBaseSize(): void {
    if (this.containerWidth <= 0 || this.containerHeight <= 0) {
      return;
    }
    let videoRatio: number = this.videoWidth / this.videoHeight;
    let containerRatio: number = this.containerWidth / this.containerHeight;
    if (videoRatio > containerRatio) {
      this.baseWidth = this.containerWidth;
      this.baseHeight = this.containerWidth / videoRatio;
    } else {
      this.baseHeight = this.containerHeight;
      this.baseWidth = this.containerHeight * videoRatio;
    }
  }

  private calcBoundary(): void {
    let scaledW: number = this.baseWidth * this.curScale;
    let scaledH: number = this.baseHeight * this.curScale;
    this.maxOffsetX = scaledW > this.containerWidth ? (scaledW - this.containerWidth) / 2 : 0;
    this.minOffsetX = -this.maxOffsetX;
    this.maxOffsetY = scaledH > this.containerHeight ? (scaledH - this.containerHeight) / 2 : 0;
    this.minOffsetY = -this.maxOffsetY;
  }

  private restrictBoundary(): void {
    this.calcBoundary();
    this.curOffsetX = Math.max(this.minOffsetX, Math.min(this.maxOffsetX, this.curOffsetX));
    this.curOffsetY = Math.max(this.minOffsetY, Math.min(this.maxOffsetY, this.curOffsetY));
  }

  private onPinchStart(): void {
    this.saveScale = this.curScale;
  }

  private onPinchUpdate(event: GestureEvent): void {
    this.curScale = Math.max(this.MIN_SCALE, Math.min(this.MAX_SCALE, this.saveScale * event.scale));
  }

  private onPinchEnd(): void {
  }

  private onDigitalCrownAction(event: CrownEvent): void {
    let delta: number = event.degree * 0.005;
    let newScale: number = Math.max(this.MIN_SCALE, Math.min(this.MAX_SCALE, this.curScale + delta));
    if (newScale === this.curScale) {
      return;
    }
    this.curScale = newScale;
    this.restrictBoundary();
    try {
      vibrator.startVibration({
        type: 'time',
        duration: 15
      }, {
        id: 0,
        usage: 'touch'
      });
    } catch (_e) { /* ignore */
    }
  }

  private onPanStart(): void {
    this.saveOffsetX = this.curOffsetX;
    this.saveOffsetY = this.curOffsetY;
  }

  private onPanUpdate(event: GestureEvent): void {
    this.curOffsetX = this.saveOffsetX + event.offsetX;
    this.curOffsetY = this.saveOffsetY + event.offsetY;
  }

  private onPanEnd(): void {
    this.restrictBoundary();
  }

  private onDoubleTap(): void {
    if (this.curScale > 1.1) {
      // 缩放状态 → 回到原大小
      this.curScale = 1.0;
      this.curOffsetX = 0;
      this.curOffsetY = 0;
    } else {
      // 未缩放状态 → 暂停/继续
      this.togglePlayPause();
    }
  }

  // ===================================================================
  //  更多面板（半模态）
  // ===================================================================

  private onLongPressStart(): void {
    this.setStateText("3.0x");
    this.speedBeforeLongPress = this.currentSpeed;
    this.setSpeed(3.0);
  }

  private onLongPressEnd(): void {
    this.setSpeed(this.speedBeforeLongPress);
  }

}
