import { AppColors } from '../../../common/AppColors';
import { DanmakuItem } from '../../../models/Episode';
import { EmojiHelper } from '../../../common/EmojiHelper';

interface VisibleDanmaku {
  id: string;
  text: string;
  color: string;
  lane: number;
  offsetPct: number;
}

@Component
export struct DanmakuOverlayView {
  @Prop @Watch('onPlaybackToggle') isDanmakuEnabled: boolean = true;
  @Prop @Watch('onPlaybackToggle') isPlaying: boolean = true;
  @Prop speed: number = 1.0;
  @Prop @Watch('onAnchorChange') currentPositionMs: number = 0;
  @Prop items: DanmakuItem[] = [];
  @Prop danmakuOpacity: number = 0.85;
  @Prop danmakuFontSize: number = 14;
  @Prop danmakuAreaRatio: number = 0.55;

  @State smoothPositionMs: number = 0;
  @State containerWidthVp: number = 390;

  private anchorPosMs: number = 0;
  private anchorWallMs: number = 0;
  private tickTimer: number = -1;

  private static readonly WINDOW_MS = 7000;

  aboutToAppear(): void {
    this.anchorPosMs = this.currentPositionMs;
    this.anchorWallMs = Date.now();
    this.smoothPositionMs = this.currentPositionMs;
    this.syncTimer();
  }

  aboutToDisappear(): void {
    this.stopTimer();
  }

  onAnchorChange(): void {
    this.anchorPosMs = this.currentPositionMs;
    this.anchorWallMs = Date.now();
    this.smoothPositionMs = this.currentPositionMs;
    this.syncTimer();
  }

  onPlaybackToggle(): void {
    this.anchorPosMs = this.smoothPositionMs > 0 ? this.smoothPositionMs : this.currentPositionMs;
    this.anchorWallMs = Date.now();
    this.syncTimer();
  }

  private stopTimer(): void {
    if (this.tickTimer !== -1) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  private syncTimer(): void {
    if (this.isDanmakuEnabled && this.isPlaying) {
      if (this.tickTimer === -1) {
        this.anchorWallMs = Date.now();
        this.tickTimer = setInterval(() => {
          if (this.items.length === 0) return;
          const elapsed = Math.min(2500, Math.max(0, Date.now() - this.anchorWallMs));
          this.smoothPositionMs = this.anchorPosMs + elapsed * Math.max(0.5, this.speed);
        }, 33);
      }
    } else {
      this.stopTimer();
    }
  }

  private getLaneCount(): number {
    if (this.danmakuAreaRatio <= 0.4) return 3;
    if (this.danmakuAreaRatio >= 0.8) return 7;
    return 5;
  }

  private estimateWidthVp(text: string): number {
    let w = 0;
    for (let i = 0; i < text.length; i++) {
      const code = text.charCodeAt(i);
      w += code > 255 ? this.danmakuFontSize * 1.06 : this.danmakuFontSize * 0.58;
    }
    return Math.max(this.danmakuFontSize * 2, w + 12);
  }

  private getVisibleDanmaku(): VisibleDanmaku[] {
    if (!this.isDanmakuEnabled || this.items.length === 0) return [];
    const now = this.smoothPositionMs;
    const candidates: DanmakuItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      const delta = now - it.timeMs;
      if (delta >= 0 && delta <= DanmakuOverlayView.WINDOW_MS) {
        candidates.push(it);
      }
    }
    if (candidates.length === 0) return [];
    candidates.sort((a: DanmakuItem, b: DanmakuItem) => a.timeMs - b.timeMs);

    const laneCount = this.getLaneCount();
    const laneRightEdgePct: number[] = [];
    for (let l = 0; l < laneCount; l++) {
      laneRightEdgePct.push(-200);
    }

    const viewW = Math.max(240, this.containerWidthVp);
    const result: VisibleDanmaku[] = [];
    for (let i = 0; i < candidates.length; i++) {
      const it = candidates[i];
      const delta = now - it.timeMs;
      const progress = delta / DanmakuOverlayView.WINDOW_MS;
      const text = EmojiHelper.emojify(it.text);
      const estWidthPct = (this.estimateWidthVp(text) / viewW) * 100;
      const totalTravelPct = 100 + estWidthPct + 8;
      const leftPct = 100 - progress * totalTravelPct;
      const rightPct = leftPct + estWidthPct;

      let chosenLane = -1;
      for (let l = 0; l < laneCount; l++) {
        if (laneRightEdgePct[l] + 6 <= leftPct) {
          chosenLane = l;
          break;
        }
      }
      if (chosenLane < 0) {
        continue;
      }
      if (rightPct > laneRightEdgePct[chosenLane]) {
        laneRightEdgePct[chosenLane] = rightPct;
      }
      result.push({
        id: it.id,
        text: text,
        color: it.color || AppColors.white,
        lane: chosenLane,
        offsetPct: leftPct
      });
      if (result.length >= laneCount * 3) break;
    }
    return result;
  }

  build() {
    if (this.isDanmakuEnabled && this.items.length > 0) {
      Stack({ alignContent: Alignment.TopStart }) {
        ForEach(this.getVisibleDanmaku(), (d: VisibleDanmaku) => {
          Text(d.text)
            .fontSize(this.danmakuFontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(d.color)
            .opacity(this.danmakuOpacity)
            .maxLines(1)
            .textShadow({ radius: 4, color: AppColors.black, offsetX: 1, offsetY: 1 })
            .position({ x: `${d.offsetPct.toFixed(1)}%`, y: 36 + d.lane * (this.danmakuFontSize + 14) })
        }, (d: VisibleDanmaku) => d.id)
      }
      .width('100%')
      .height(`${Math.round(this.danmakuAreaRatio * 100)}%`)
      .clip(true)
      .hitTestBehavior(HitTestMode.None)
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const w = Number(newVal.width);
        if (w > 0) {
          this.containerWidthVp = w;
        }
      })
    }
  }
}
