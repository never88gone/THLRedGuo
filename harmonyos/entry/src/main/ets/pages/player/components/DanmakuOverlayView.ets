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

  private static readonly WINDOW_MS = 6500;
  private static readonly LANE_COUNT = 3;

  private getVisibleDanmaku(): VisibleDanmaku[] {
    if (!this.isDanmakuEnabled || this.items.length === 0) return [];
    const now = this.currentPositionMs;
    const result: VisibleDanmaku[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      const delta = now - it.timeMs;
      if (delta >= 0 && delta <= DanmakuOverlayView.WINDOW_MS) {
        const progress = delta / DanmakuOverlayView.WINDOW_MS;
        const offsetPct = 100 - progress * 145;
        result.push({
          id: it.id,
          text: EmojiHelper.emojify(it.text),
          color: it.color || AppColors.white,
          lane: i % DanmakuOverlayView.LANE_COUNT,
          offsetPct: offsetPct
        });
        if (result.length >= 9) break;
      }
    }
    return result;
  }

  build() {
    if (this.isDanmakuEnabled && this.items.length > 0) {
      Stack({ alignContent: Alignment.TopStart }) {
        ForEach(this.getVisibleDanmaku(), (d: VisibleDanmaku) => {
          Text(d.text)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(d.color)
            .maxLines(1)
            .textShadow({ radius: 4, color: AppColors.black, offsetX: 1, offsetY: 1 })
            .position({ x: `${d.offsetPct.toFixed(1)}%`, y: 42 + d.lane * 26 })
        }, (d: VisibleDanmaku) => d.id)
      }
      .width('100%')
      .height('55%')
      .clip(true)
      .hitTestBehavior(HitTestMode.None)
    }
  }
}
