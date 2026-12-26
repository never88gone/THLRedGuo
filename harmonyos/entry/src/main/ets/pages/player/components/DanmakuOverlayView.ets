import { AppColors } from '../../../common/AppColors';
import { DanmakuItem } from '../../../models/Episode';
import { EmojiHelper } from '../../../common/EmojiHelper';

@Observed
class VisibleDanmakuItem {
  id: string = '';
  text: string = '';
  color: string = '#FFFFFF';
  lane: number = 0;
  offsetPct: number = 100;

  constructor(id: string, text: string, color: string, lane: number, offsetPct: number) {
    this.id = id;
    this.text = text;
    this.color = color;
    this.lane = lane;
    this.offsetPct = offsetPct;
  }
}

@Component
struct DanmakuBulletView {
  @ObjectLink item: VisibleDanmakuItem;
  @Prop fontSize: number = 14;
  @Prop danmakuOpacity: number = 0.85;

  build() {
    Text(this.item.text)
      .fontSize(this.fontSize)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.item.color)
      .opacity(this.danmakuOpacity)
      .maxLines(1)
      .textShadow({ radius: 4, color: AppColors.black, offsetX: 1, offsetY: 1 })
      .position({ x: `${this.item.offsetPct.toFixed(1)}%`, y: 36 + this.item.lane * (this.fontSize + 14) })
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
  @Prop danmakuFontSize: number = 14;
  @Prop danmakuAreaRatio: number = 0.55;

  @State visibleItems: VisibleDanmakuItem[] = [];

  private smoothPositionMs: number = 0;
  private containerWidthVp: number = 390;
  private anchorPosMs: number = 0;
  private anchorWallMs: number = 0;
  private tickTimer: number = -1;

  private static readonly WINDOW_MS = 7000;

  aboutToAppear(): void {
    this.anchorPosMs = this.currentPositionMs;
    this.anchorWallMs = Date.now();
    this.smoothPositionMs = this.currentPositionMs;
    this.refreshVisibleDanmaku();
    this.syncTimer();
  }

  aboutToDisappear(): void {
    this.stopTimer();
  }

  onItemsChange(): void {
    this.refreshVisibleDanmaku();
    this.syncTimer();
  }

  onAnchorChange(): void {
    this.anchorPosMs = this.currentPositionMs;
    this.anchorWallMs = Date.now();
    this.smoothPositionMs = this.currentPositionMs;
    this.refreshVisibleDanmaku();
    this.syncTimer();
  }

  onPlaybackToggle(): void {
    this.anchorPosMs = this.smoothPositionMs > 0 ? this.smoothPositionMs : this.currentPositionMs;
    this.anchorWallMs = Date.now();
    this.refreshVisibleDanmaku();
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
          this.refreshVisibleDanmaku();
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

  private refreshVisibleDanmaku(): void {
    if (!this.isDanmakuEnabled || this.items.length === 0) {
      if (this.visibleItems.length > 0) {
        this.visibleItems = [];
      }
      return;
    }
    const now = this.smoothPositionMs;
    const candidates: DanmakuItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      const delta = now - it.timeMs;
      if (delta >= 0 && delta <= DanmakuOverlayView.WINDOW_MS) {
        candidates.push(it);
      }
    }
    if (candidates.length === 0) {
      if (this.visibleItems.length > 0) {
        this.visibleItems = [];
      }
      return;
    }
    candidates.sort((a: DanmakuItem, b: DanmakuItem) => a.timeMs - b.timeMs);

    const existingMap: Map<string, VisibleDanmakuItem> = new Map();
    for (let i = 0; i < this.visibleItems.length; i++) {
      existingMap.set(this.visibleItems[i].id, this.visibleItems[i]);
    }

    const laneCount = this.getLaneCount();
    const laneRightEdgePct: number[] = [];
    for (let l = 0; l < laneCount; l++) {
      laneRightEdgePct.push(-200);
    }

    const viewW = Math.max(240, this.containerWidthVp);
    const nextList: VisibleDanmakuItem[] = [];
    let structuralChanged = false;
    for (let i = 0; i < candidates.length; i++) {
      const it = candidates[i];
      const delta = now - it.timeMs;
      const progress = delta / DanmakuOverlayView.WINDOW_MS;
      const text = EmojiHelper.emojify(it.text);
      const estWidthPct = (this.estimateWidthVp(text) / viewW) * 100;
      const totalTravelPct = 100 + estWidthPct + 8;
      const leftPct = 100 - progress * totalTravelPct;
      const rightPct = leftPct + estWidthPct;

      const prev = existingMap.get(it.id);
      let chosenLane = prev ? Math.min(prev.lane, laneCount - 1) : -1;
      if (chosenLane < 0) {
        for (let l = 0; l < laneCount; l++) {
          if (laneRightEdgePct[l] + 6 <= leftPct) {
            chosenLane = l;
            break;
          }
        }
      }
      if (chosenLane < 0) {
        continue;
      }
      if (rightPct > laneRightEdgePct[chosenLane]) {
        laneRightEdgePct[chosenLane] = rightPct;
      }
      if (prev) {
        prev.lane = chosenLane;
        prev.offsetPct = leftPct;
        nextList.push(prev);
      } else {
        structuralChanged = true;
        nextList.push(new VisibleDanmakuItem(
          it.id,
          text,
          it.color || AppColors.white,
          chosenLane,
          leftPct
        ));
      }
      if (nextList.length >= laneCount * 3) break;
    }

    if (!structuralChanged && nextList.length === this.visibleItems.length) {
      let sameOrder = true;
      for (let i = 0; i < nextList.length; i++) {
        if (nextList[i].id !== this.visibleItems[i].id) {
          sameOrder = false;
          break;
        }
      }
      if (sameOrder) {
        return;
      }
    }
    this.visibleItems = nextList;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.isDanmakuEnabled && this.visibleItems.length > 0) {
        ForEach(this.visibleItems, (d: VisibleDanmakuItem) => {
          DanmakuBulletView({
            item: d,
            fontSize: this.danmakuFontSize,
            danmakuOpacity: this.danmakuOpacity
          })
        }, (d: VisibleDanmakuItem) => d.id)
      }
    }
    .width('100%')
    .height(`${Math.round(this.danmakuAreaRatio * 100)}%`)
    .clip(true)
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const w = Number(newVal.width);
      if (w > 0 && Math.abs(w - this.containerWidthVp) > 1) {
        this.containerWidthVp = w;
        this.refreshVisibleDanmaku();
      }
    })
  }
}
