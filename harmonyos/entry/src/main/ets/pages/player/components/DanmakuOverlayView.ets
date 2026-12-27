import curves from '@ohos.curves';
import { AppColors } from '../../../common/AppColors';
import { DanmakuItem } from '../../../models/Episode';
import { EmojiHelper } from '../../../common/EmojiHelper';

@Observed
class VisibleDanmakuItem {
  keyId: string = '';
  id: string = '';
  text: string = '';
  color: string = '#FFFFFF';
  lane: number = 0;
  yVp: number = 12;
  startX: number = 390;
  endX: number = -200;
  spawnClockMs: number = 0;
  durationMs: number = 9000;
  revision: number = 0;

  constructor(
    keyId: string,
    id: string,
    text: string,
    color: string,
    lane: number,
    yVp: number,
    startX: number,
    endX: number,
    spawnClockMs: number,
    durationMs: number,
    revision: number
  ) {
    this.keyId = keyId;
    this.id = id;
    this.text = text;
    this.color = color;
    this.lane = lane;
    this.yVp = yVp;
    this.startX = startX;
    this.endX = endX;
    this.spawnClockMs = spawnClockMs;
    this.durationMs = durationMs;
    this.revision = revision;
  }
}

@Component
struct DanmakuBulletView {
  @ObjectLink item: VisibleDanmakuItem;
  @Prop @Watch('onPlayStateChange') isPlaying: boolean = true;
  @Prop fontSize: number = 14;
  @Prop danmakuOpacity: number = 0.85;
  @Prop speed: number = 1.0;

  @State translateX: number = 0;
  private animStartWallMs: number = 0;
  private animStartX: number = 0;
  private animDurationMs: number = 0;
  private currentX: number = 0;
  private isMounted: boolean = false;
  private launchTimer: number = -1;

  aboutToAppear(): void {
    this.isMounted = true;
    this.currentX = this.item.startX;
    this.translateX = this.item.startX;
  }

  aboutToDisappear(): void {
    this.isMounted = false;
    if (this.launchTimer !== -1) {
      clearTimeout(this.launchTimer);
      this.launchTimer = -1;
    }
  }

  onPlayStateChange(): void {
    if (!this.isMounted) return;
    if (this.isPlaying) {
      const totalDist = this.item.startX - this.item.endX;
      const doneFrac = totalDist > 0
        ? Math.max(0, Math.min(1, (this.item.startX - this.currentX) / totalDist))
        : 1;
      const remMs = Math.max(80, Math.round(this.item.durationMs * (1 - doneFrac)));
      this.startFlight(remMs);
    } else {
      const elapsed = Math.max(0, Date.now() - this.animStartWallMs);
      const frac = this.animDurationMs > 0 ? Math.min(1, elapsed / this.animDurationMs) : 1;
      this.currentX = this.animStartX + (this.item.endX - this.animStartX) * frac;
      try {
        this.getUIContext().animateTo({
          duration: 0,
          curve: Curve.Linear
        }, () => {
          this.translateX = this.currentX;
        });
      } catch (_) {
        this.translateX = this.currentX;
      }
    }
  }

  private startFlight(remMs: number): void {
    if (!this.isPlaying || !this.isMounted) {
      return;
    }
    const safeSpeed = Math.max(0.5, this.speed);
    const actualDuration = Math.max(120, Math.round(remMs / safeSpeed));
    this.animStartWallMs = Date.now();
    this.animStartX = this.currentX;
    this.animDurationMs = actualDuration;
    try {
      this.getUIContext().animateTo({
        duration: actualDuration,
        curve: curves.initCurve(Curve.Linear)
      }, () => {
        this.translateX = this.item.endX;
      });
    } catch (_) {
      this.translateX = this.item.endX;
    }
  }

  build() {
    Text(this.item.text)
      .fontSize(this.fontSize)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.item.color)
      .opacity(this.danmakuOpacity)
      .maxLines(1)
      .constraintSize({ maxWidth: 2400 })
      .textShadow({ radius: 2, color: 'rgba(0, 0, 0, 0.72)', offsetX: 1, offsetY: 1 })
      .position({ x: 0, y: this.item.yVp })
      .translate({ x: this.translateX })
      .onAppear(() => {
        this.launchTimer = setTimeout(() => {
          this.launchTimer = -1;
          this.startFlight(this.item.durationMs);
        }, 16);
      })
  }
}

@Component
export struct DanmakuOverlayView {
  @Prop @Watch('onPlaybackToggle') isDanmakuEnabled: boolean = true;
  @Prop @Watch('onPlaybackToggle') isPlaying: boolean = true;
  @Prop speed: number = 1.0;
  @Prop @Watch('onAnchorChange') currentPositionMs: number = 0;
  @Prop @Watch('onItemsChange') items: DanmakuItem[] = [];
  @Prop danmakuOpacity: number = 0.85;
  @Prop @Watch('onLayoutConfigChange') danmakuFontSize: number = 14;
  @Prop @Watch('onLayoutConfigChange') danmakuAreaRatio: number = 0.55;
  @Prop topInsetVp: number = 12;

  @State visibleItems: VisibleDanmakuItem[] = [];

  private smoothPositionMs: number = 0;
  private containerWidthVp: number = 390;
  private containerHeightVp: number = 270;
  private lastClockWallMs: number = 0;
  private tickTimer: number = -1;
  private revision: number = 1;
  private spawnedIds: Set<string> = new Set();
  private laneLastEndTimeMs: number[] = [];
  private lanePrevSpeedVpPerMs: number[] = [];
  private lanePrevWidthVp: number[] = [];
  private lanePrevStartMs: number[] = [];

  aboutToAppear(): void {
    this.smoothPositionMs = this.currentPositionMs;
    this.lastClockWallMs = Date.now();
    this.resetTimeline();
    this.syncTimer();
  }

  aboutToDisappear(): void {
    this.stopTimer();
  }

  onItemsChange(): void {
    this.refreshVisibleDanmaku();
    this.syncTimer();
  }

  onLayoutConfigChange(): void {
    this.resetTimeline();
    this.syncTimer();
  }

  onAnchorChange(): void {
    const incoming = this.currentPositionMs;
    const diff = incoming - this.smoothPositionMs;
    if (incoming === 0 || diff < -600 || diff > 1500) {
      this.smoothPositionMs = incoming;
      this.lastClockWallMs = Date.now();
      this.resetTimeline();
    } else if (Math.abs(diff) > 350) {
      this.smoothPositionMs = this.smoothPositionMs + diff * 0.25;
    }
    this.syncTimer();
  }

  onPlaybackToggle(): void {
    this.advanceClock();
    if (!this.isDanmakuEnabled) {
      this.visibleItems = [];
      this.spawnedIds.clear();
    }
    this.syncTimer();
  }

  private resetTimeline(): void {
    this.revision++;
    this.visibleItems = [];
    this.spawnedIds.clear();
    this.laneLastEndTimeMs = [];
    this.lanePrevSpeedVpPerMs = [];
    this.lanePrevWidthVp = [];
    this.lanePrevStartMs = [];
    this.refreshVisibleDanmaku();
  }

  private stopTimer(): void {
    if (this.tickTimer !== -1) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  private advanceClock(): void {
    const nowWall = Date.now();
    if (this.lastClockWallMs > 0 && this.isPlaying) {
      const dt = Math.min(350, Math.max(0, nowWall - this.lastClockWallMs));
      this.smoothPositionMs += dt * Math.max(0.5, this.speed);
    }
    this.lastClockWallMs = nowWall;
  }

  private syncTimer(): void {
    if (this.isDanmakuEnabled && this.isPlaying) {
      if (this.tickTimer === -1) {
        this.lastClockWallMs = Date.now();
        this.tickTimer = setInterval(() => {
          this.advanceClock();
          if (this.items.length > 0) {
            this.refreshVisibleDanmaku();
          }
        }, 100);
      }
    } else {
      this.stopTimer();
    }
  }

  private getBandHeightVp(): number {
    const ratio = Math.max(0.25, Math.min(0.95, this.danmakuAreaRatio));
    return Math.max(96, this.containerHeightVp * ratio);
  }

  private getRowHeightVp(): number {
    return Math.max(24, this.danmakuFontSize * 1.65 + 4);
  }

  private getLaneCount(): number {
    const rowH = this.getRowHeightVp();
    const usable = Math.max(rowH, this.getBandHeightVp() - 16);
    const byHeight = Math.floor(usable / rowH);
    const cap = this.containerWidthVp > 800 ? 6 : 9;
    return Math.max(2, Math.min(cap, byHeight));
  }

  private estimateWidthVp(text: string): number {
    let w = 0;
    for (let i = 0; i < text.length; i++) {
      const code = text.charCodeAt(i);
      w += code > 255 ? this.danmakuFontSize * 1.06 : this.danmakuFontSize * 0.6;
    }
    return Math.max(this.danmakuFontSize * 2, w + 14);
  }

  private computeDurationMs(itemId: string, viewW: number): number {
    let hash = 0;
    for (let i = 0; i < itemId.length; i++) {
      hash = (hash * 31 + itemId.charCodeAt(i)) | 0;
    }
    const baseMs = Math.max(8800, Math.min(13000, Math.round(viewW * 8.5 + 5400)));
    const jitter = ((Math.abs(hash) % 1000) / 1000 - 0.5) * 1800;
    return Math.round(baseMs + jitter);
  }

  private canEnterLane(lane: number, nowMs: number, widthVp: number, durationMs: number, viewW: number): boolean {
    if (lane >= this.lanePrevStartMs.length || this.lanePrevStartMs[lane] <= 0) {
      return true;
    }
    const prevStart = this.lanePrevStartMs[lane];
    const prevWidth = this.lanePrevWidthVp[lane];
    const prevSpeed = this.lanePrevSpeedVpPerMs[lane];
    const prevEnd = this.laneLastEndTimeMs[lane];
    if (nowMs >= prevEnd) {
      return true;
    }
    const gapMs = nowMs - prevStart;
    if (gapMs <= 0) {
      return false;
    }
    const prevTailDist = prevSpeed * gapMs - prevWidth;
    if (prevTailDist < 28) {
      return false;
    }
    const currSpeed = (viewW + widthVp + 24) / durationMs;
    const remMs = prevEnd - nowMs;
    if (currSpeed * remMs > viewW - 28) {
      return false;
    }
    return true;
  }

  private refreshVisibleDanmaku(): void {
    if (!this.isDanmakuEnabled) {
      return;
    }
    const now = this.smoothPositionMs;
    const nextAlive: VisibleDanmakuItem[] = [];
    let removed = false;
    for (let i = 0; i < this.visibleItems.length; i++) {
      const existing = this.visibleItems[i];
      if (now < existing.spawnClockMs + existing.durationMs + 200) {
        nextAlive.push(existing);
      } else {
        removed = true;
      }
    }

    if (this.items.length === 0) {
      if (removed) {
        this.visibleItems = nextAlive;
      }
      return;
    }

    const viewW = Math.max(240, this.containerWidthVp);
    const laneCount = this.getLaneCount();
    const rowH = this.getRowHeightVp();
    const maxConcurrent = viewW > 800 ? 18 : 26;

    while (this.laneLastEndTimeMs.length < laneCount) {
      this.laneLastEndTimeMs.push(0);
      this.lanePrevSpeedVpPerMs.push(0);
      this.lanePrevWidthVp.push(0);
      this.lanePrevStartMs.push(0);
    }

    const candidates: DanmakuItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (!it.id || this.spawnedIds.has(it.id)) continue;
      const delta = now - it.timeMs;
      if (delta >= -80 && delta <= 4500) {
        candidates.push(it);
      }
    }

    let added = false;
    if (candidates.length > 0 && nextAlive.length < maxConcurrent) {
      candidates.sort((a: DanmakuItem, b: DanmakuItem) => a.timeMs - b.timeMs);
      for (let i = 0; i < candidates.length; i++) {
        if (nextAlive.length >= maxConcurrent) break;
        const it = candidates[i];
        const text = EmojiHelper.emojify(it.text);
        const widthVp = this.estimateWidthVp(text);
        const fullDuration = this.computeDurationMs(it.id, viewW);
        const totalDist = viewW + widthVp + 24;
        const delta = Math.max(0, now - it.timeMs);
        if (delta >= fullDuration - 400) {
          this.spawnedIds.add(it.id);
          continue;
        }
        let chosenLane = -1;
        for (let l = 0; l < laneCount; l++) {
          if (this.canEnterLane(l, now, widthVp, fullDuration, viewW)) {
            chosenLane = l;
            break;
          }
        }
        if (chosenLane < 0) {
          this.spawnedIds.add(it.id);
          continue;
        }
        this.spawnedIds.add(it.id);
        const speedVpPerMs = totalDist / fullDuration;
        const progress = delta / fullDuration;
        const startX = viewW - progress * totalDist;
        const endX = -(widthVp + 24);
        const remDuration = Math.max(400, fullDuration - delta);

        this.lanePrevStartMs[chosenLane] = now - delta;
        this.laneLastEndTimeMs[chosenLane] = now + remDuration;
        this.lanePrevWidthVp[chosenLane] = widthVp;
        this.lanePrevSpeedVpPerMs[chosenLane] = speedVpPerMs;

        nextAlive.push(new VisibleDanmakuItem(
          `${this.revision}_${it.id}`,
          it.id,
          text,
          it.color || AppColors.white,
          chosenLane,
          8 + chosenLane * rowH,
          startX,
          endX,
          now,
          remDuration,
          this.revision
        ));
        added = true;
      }
    }

    if (added || removed) {
      this.visibleItems = nextAlive;
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.isDanmakuEnabled && this.visibleItems.length > 0) {
          ForEach(this.visibleItems, (d: VisibleDanmakuItem) => {
            DanmakuBulletView({
              item: d,
              isPlaying: this.isPlaying,
              fontSize: this.danmakuFontSize,
              danmakuOpacity: this.danmakuOpacity,
              speed: this.speed
            })
          }, (d: VisibleDanmakuItem) => d.keyId)
        }
      }
      .width('100%')
      .height(`${Math.round(this.danmakuAreaRatio * 100)}%`)
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topInsetVp })
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const w = Number(newVal.width || 0);
      const totalH = Number(newVal.height || 0);
      const h = Math.max(80, totalH - this.topInsetVp);
      if (w > 0 && h > 0 && (Math.abs(w - this.containerWidthVp) > 4 || Math.abs(h - this.containerHeightVp) > 4)) {
        this.containerWidthVp = w;
        this.containerHeightVp = h;
        this.resetTimeline();
      }
    })
  }
}
