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
  @Prop isDanmakuEnabled: boolean = true;
  @Prop currentPositionMs: number = 0;
  @Prop items: DanmakuItem[] = [];
  @Prop danmakuOpacity: number = 0.85;
  @Prop danmakuFontSize: number = 14;
  @Prop danmakuAreaRatio: number = 0.55;

  private static readonly WINDOW_MS = 6500;

  private getLaneCount(): number {
    if (this.danmakuAreaRatio <= 0.4) return 3;
    if (this.danmakuAreaRatio >= 0.8) return 7;
    return 5;
  }

  private getVisibleDanmaku(): VisibleDanmaku[] {
    if (!this.isDanmakuEnabled || this.items.length === 0) return [];
    const now = this.currentPositionMs;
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
      laneRightEdgePct.push(-100);
    }

    const result: VisibleDanmaku[] = [];
    for (let i = 0; i < candidates.length; i++) {
      const it = candidates[i];
      const delta = now - it.timeMs;
      const progress = delta / DanmakuOverlayView.WINDOW_MS;
      const text = EmojiHelper.emojify(it.text);
      const estWidthPct = Math.min(55, Math.max(12, text.length * (this.danmakuFontSize * 0.24)));
      const leftPct = 100 - progress * 145;
      const rightPct = leftPct + estWidthPct;

      let chosenLane = -1;
      for (let l = 0; l < laneCount; l++) {
        if (laneRightEdgePct[l] + 4 <= leftPct) {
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
            .position({ x: `${d.offsetPct.toFixed(1)}%`, y: 40 + d.lane * (this.danmakuFontSize + 12) })
        }, (d: VisibleDanmaku) => d.id)
      }
      .width('100%')
      .height(`${Math.round(this.danmakuAreaRatio * 100)}%`)
      .clip(true)
      .hitTestBehavior(HitTestMode.None)
    }
  }
}
