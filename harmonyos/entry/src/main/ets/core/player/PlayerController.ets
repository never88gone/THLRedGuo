import media from '@ohos.multimedia.media';
import fs from '@ohos.file.fs';
import hilog from '@ohos.hilog';
import { PlayResult, PlaybackState } from '../../models/Episode';
import { CencDecryptor } from './CencDecryptor';
import { LocalStore } from '../store/LocalStore';
import { RuntimeLogger } from '../log/RuntimeLogger';

const TAG = 'PlayerController';
const DOMAIN = 0x0000;

export type PlaybackCallback = (state: PlaybackState) => void;
export type PlaybackErrorCallback = (message: string) => void;

export class PlayerController {
  private avPlayer: media.AVPlayer | null = null;
  private surfaceId: string = '';
  private currentFile: fs.File | null = null;
  private pendingSeekMs: number = 0;
  private pendingSpeed: number = 1.0;
  private loadVersion: number = 0;
  private isReleased: boolean = false;
  private currentState: PlaybackState = {
    dramaId: '',
    dramaTitle: '',
    episodeIndex: 1,
    currentPosition: 0,
    duration: 0,
    isPlaying: false,
    isBuffering: false,
    speed: 1.0,
    autoAdvance: true
  };
  private callback: PlaybackCallback | null = null;
  private onCompletedCallback: (() => void) | null = null;
  private onErrorCallback: PlaybackErrorCallback | null = null;

  public setListener(cb: PlaybackCallback): void {
    this.callback = cb;
  }

  public setOnCompleted(cb: () => void): void {
    this.onCompletedCallback = cb;
  }

  public setOnError(cb: PlaybackErrorCallback): void {
    this.onErrorCallback = cb;
  }

  public setAutoAdvance(enabled: boolean): void {
    this.currentState.autoAdvance = enabled;
  }

  public setSurfaceId(id: string): void {
    this.surfaceId = id;
    if (this.avPlayer && id && this.avPlayer.state === 'initialized') {
      try {
        this.avPlayer.surfaceId = id;
      } catch (_) {}
    }
  }

  public async initPlayer(): Promise<void> {
    if (this.avPlayer || this.isReleased) return;
    try {
      this.avPlayer = await media.createAVPlayer();
      this.bindEvents();
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to create AVPlayer: %{public}s', JSON.stringify(err));
    }
  }

  private mapPlaybackSpeed(speed: number): media.PlaybackSpeed {
    if (speed <= 0.55) return media.PlaybackSpeed.SPEED_FORWARD_0_50_X;
    if (speed <= 0.8) return media.PlaybackSpeed.SPEED_FORWARD_0_75_X;
    if (speed <= 1.1) return media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
    if (speed <= 1.35) return media.PlaybackSpeed.SPEED_FORWARD_1_25_X;
    if (speed <= 1.65) return media.PlaybackSpeed.SPEED_FORWARD_1_50_X;
    return media.PlaybackSpeed.SPEED_FORWARD_2_00_X;
  }

  private bindEvents(): void {
    if (!this.avPlayer) return;

    this.avPlayer.on('stateChange', async (state: string) => {
      hilog.info(DOMAIN, TAG, 'AVPlayer stateChange: %{public}s', state);
      switch (state) {
        case 'initialized':
          if (this.isReleased || !this.avPlayer) return;
          if (this.surfaceId) {
            try {
              this.avPlayer.surfaceId = this.surfaceId;
            } catch (_) {}
          }
          try {
            await this.avPlayer?.prepare();
          } catch (e) {
            hilog.error(DOMAIN, TAG, 'prepare error: %{public}s', JSON.stringify(e));
          }
          break;
        case 'prepared':
          if (this.isReleased || !this.avPlayer) return;
          try {
            this.avPlayer.videoScaleType = media.VideoScaleType.VIDEO_SCALE_TYPE_FIT;
          } catch (_) {}
          this.currentState.duration = this.avPlayer.duration;
          RuntimeLogger.getInstance().info(
            'PlayerCore',
            `剧集就绪 第${this.currentState.episodeIndex}集 (${Math.round(this.currentState.duration / 1000)}s)`
          );
          if (this.pendingSeekMs > 1500 && this.currentState.duration > 0 && this.pendingSeekMs < this.currentState.duration - 2000) {
            try {
              this.avPlayer.seek(this.pendingSeekMs);
            } catch (_) {}
          }
          this.pendingSeekMs = 0;
          if (this.pendingSpeed !== 1.0) {
            try {
              this.avPlayer.setSpeed(this.mapPlaybackSpeed(this.pendingSpeed));
              this.currentState.speed = this.pendingSpeed;
            } catch (_) {}
          }
          await this.avPlayer.play();
          this.currentState.isPlaying = true;
          this.currentState.isBuffering = false;
          this.currentState.errorMessage = undefined;
          this.notify();
          break;
        case 'playing':
          this.currentState.isPlaying = true;
          this.currentState.isBuffering = false;
          this.notify();
          break;
        case 'paused':
          this.currentState.isPlaying = false;
          this.notify();
          break;
        case 'completed':
          this.currentState.isPlaying = false;
          this.currentState.isBuffering = false;
          this.notify();
          if (this.currentState.autoAdvance) {
            this.onPlaybackCompleted();
          }
          break;
        case 'error':
          this.currentState.isPlaying = false;
          this.currentState.isBuffering = false;
          this.currentState.errorMessage = '视频解码失败，正在尝试恢复';
          RuntimeLogger.getInstance().error('PlayerCore', `AVPlayer 解码状态异常 (第${this.currentState.episodeIndex}集)`);
          this.notify();
          if (this.onErrorCallback) {
            this.onErrorCallback('视频播放遇到错误');
          }
          break;
      }
    });

    this.avPlayer.on('timeUpdate', (time: number) => {
      this.currentState.currentPosition = time;
      this.notify();
    });

    this.avPlayer.on('videoSizeChange', (width: number, height: number) => {
      if (width > 0 && height > 0) {
        this.currentState.videoWidth = width;
        this.currentState.videoHeight = height;
        this.currentState.aspectRatio = width / height;
        this.notify();
      }
    });

    this.avPlayer.on('error', (err) => {
      hilog.error(DOMAIN, TAG, 'AVPlayer error event: %{public}s', JSON.stringify(err));
    });
  }

  public async loadMedia(
    dramaId: string,
    dramaTitle: string,
    epIndex: number,
    playResult: PlayResult,
    initialPositionMs: number = 0,
    initialSpeed: number = 1.0
  ): Promise<void> {
    if (this.isReleased) return;
    const version = ++this.loadVersion;
    if (!this.avPlayer) {
      await this.initPlayer();
    }
    if (this.isReleased || version !== this.loadVersion) return;

    this.pendingSeekMs = initialPositionMs;
    this.pendingSpeed = initialSpeed;
    this.currentState.dramaId = dramaId;
    this.currentState.dramaTitle = dramaTitle;
    this.currentState.episodeIndex = epIndex;
    this.currentState.currentPosition = initialPositionMs;
    this.currentState.isPlaying = false;
    this.currentState.isBuffering = true;
    this.currentState.errorMessage = undefined;
    RuntimeLogger.getInstance().info('Playback', `开始加载 《${dramaTitle}》 第${epIndex}集`);
    this.notify();

    if (!this.avPlayer) return;

    try {
      if (this.avPlayer.state && this.avPlayer.state !== 'idle') {
        await this.avPlayer.reset();
      }
      if (version !== this.loadVersion) return;

      if (this.currentFile) {
        try { fs.closeSync(this.currentFile); } catch (_) {}
        this.currentFile = null;
      }

      if (playResult.localFilePath && fs.accessSync(playResult.localFilePath)) {
        const file = fs.openSync(playResult.localFilePath, fs.OpenMode.READ_ONLY);
        this.currentFile = file;
        const stat = fs.statSync(playResult.localFilePath);
        this.avPlayer.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
        return;
      }

      const ctx = LocalStore.getInstance().getContext();
      if (playResult.decryptionKey && ctx) {
        const localPath = await CencDecryptor.prepareLocalMedia(
          ctx,
          dramaId,
          epIndex,
          playResult.url,
          playResult.headers,
          playResult.decryptionKey
        );
        if (version !== this.loadVersion || !this.avPlayer) return;
        const file = fs.openSync(localPath, fs.OpenMode.READ_ONLY);
        this.currentFile = file;
        const stat = fs.statSync(localPath);
        this.avPlayer.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
      } else {
        this.avPlayer.url = playResult.url;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'loadMedia error: %{public}s', JSON.stringify(e));
      this.currentState.isBuffering = false;
      this.currentState.errorMessage = '视频加载失败';
      this.notify();
      if (this.onErrorCallback) {
        this.onErrorCallback('视频流加载失败');
      }
    }
  }

  public async play(): Promise<void> {
    if (this.avPlayer && !this.currentState.isPlaying) {
      try {
        await this.avPlayer.play();
      } catch (_) {}
    }
  }

  public async pause(): Promise<void> {
    if (this.avPlayer && this.currentState.isPlaying) {
      try {
        await this.avPlayer.pause();
      } catch (_) {}
    }
  }

  public async seek(positionMs: number): Promise<void> {
    if (this.avPlayer) {
      try {
        this.avPlayer.seek(Math.max(0, Math.floor(positionMs)));
      } catch (_) {}
    }
  }

  public async setSpeed(speed: number): Promise<void> {
    this.pendingSpeed = speed;
    this.currentState.speed = speed;
    if (this.avPlayer) {
      try {
        this.avPlayer.setSpeed(this.mapPlaybackSpeed(speed));
      } catch (_) {}
    }
    this.notify();
  }

  public release(): void {
    this.isReleased = true;
    this.loadVersion++;
    this.callback = null;
    this.onCompletedCallback = null;
    this.onErrorCallback = null;
    if (this.currentFile) {
      try { fs.closeSync(this.currentFile); } catch (_) {}
      this.currentFile = null;
    }
    if (this.avPlayer) {
      try {
        this.avPlayer.release();
      } catch (_) {}
      this.avPlayer = null;
    }
  }

  private onPlaybackCompleted(): void {
    if (this.onCompletedCallback) {
      this.onCompletedCallback();
    }
  }

  private notify(): void {
    if (this.callback) {
      this.callback({
        dramaId: this.currentState.dramaId,
        dramaTitle: this.currentState.dramaTitle,
        episodeIndex: this.currentState.episodeIndex,
        currentPosition: this.currentState.currentPosition,
        duration: this.currentState.duration,
        isPlaying: this.currentState.isPlaying,
        isBuffering: this.currentState.isBuffering,
        speed: this.currentState.speed,
        autoAdvance: this.currentState.autoAdvance,
        videoWidth: this.currentState.videoWidth,
        videoHeight: this.currentState.videoHeight,
        aspectRatio: this.currentState.aspectRatio,
        errorMessage: this.currentState.errorMessage
      });
    }
  }
}
