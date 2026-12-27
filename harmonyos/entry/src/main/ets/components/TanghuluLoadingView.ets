import animator, { AnimatorOptions, AnimatorResult } from '@ohos.animator';
import { AppColors } from '../common/AppColors';

@Component
export struct TanghuluLoadingView {
  @Prop label: string = '正在加载精选短剧...';
  @Prop hint: string = '正在连接短剧数据源，请稍候片刻';
  @StorageProp('effectiveLayoutMode') effectiveLayoutMode: string = 'mobile';
  @StorageProp('themeVersion') @Watch('onThemeChange') themeVersion: number = 0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private anim: AnimatorResult | null = null;
  private canvasReady: boolean = false;
  private currentProgress: number = 0;

  private isTelevision(): boolean {
    return this.effectiveLayoutMode === 'tv';
  }

  private getCanvasWidth(): number {
    return this.isTelevision() ? 92 : 76;
  }

  private getCanvasHeight(): number {
    return this.isTelevision() ? 104 : 88;
  }

  private startAnimator(): void {
    this.stopAnimator();
    try {
      const options: AnimatorOptions = {
        duration: 1400,
        easing: 'linear',
        delay: 0,
        fill: 'none',
        direction: 'normal',
        iterations: -1,
        begin: 0,
        end: 1
      };
      const instance = animator.create(options);
      instance.onFrame = (value: number) => {
        this.currentProgress = value;
        if (this.canvasReady) {
          this.drawFrame(value);
        }
      };
      this.anim = instance;
      instance.play();
    } catch (_) {
      this.drawFrame(0.5);
    }
  }

  private stopAnimator(): void {
    if (this.anim !== null) {
      try {
        this.anim.cancel();
      } catch (_) {}
      this.anim = null;
    }
  }

  aboutToAppear(): void {
    this.startAnimator();
  }

  aboutToDisappear(): void {
    this.stopAnimator();
    this.canvasReady = false;
  }

  onThemeChange(): void {
    if (this.canvasReady && this.themeVersion >= 0) {
      this.drawFrame(this.currentProgress);
    }
  }

  private clamp01(v: number): number {
    if (v <= 0) return 0;
    if (v >= 1) return 1;
    return v;
  }

  private easeOutCubic(t: number): number {
    const inv = 1 - t;
    return 1 - inv * inv * inv;
  }

  private colorWithAlpha(hex: string, alpha: number): string {
    const clean = hex.replace('#', '');
    if (clean.length === 6) {
      const r = parseInt(clean.substring(0, 2), 16);
      const g = parseInt(clean.substring(2, 4), 16);
      const b = parseInt(clean.substring(4, 6), 16);
      return `rgba(${r}, ${g}, ${b}, ${this.clamp01(alpha).toFixed(3)})`;
    }
    return hex;
  }

  private drawFrame(progress: number): void {
    const w = this.ctx.width || this.getCanvasWidth();
    const h = this.ctx.height || this.getCanvasHeight();
    if (w <= 0 || h <= 0) return;

    const s = h / 88.0;
    const ctx = this.ctx;

    ctx.clearRect(0, 0, w, h);
    ctx.save();
    ctx.translate(w * 0.5, h * 0.5);
    ctx.rotate(0.20);

    ctx.beginPath();
    ctx.strokeStyle = AppColors.textSecondary;
    ctx.lineWidth = 2.6 * s;
    ctx.lineCap = 'round';
    ctx.moveTo(0, -39 * s);
    ctx.lineTo(0, 39 * s);
    ctx.stroke();

    const centersY: number[] = [14.5 * s, 0.5 * s, -13.5 * s, -27.5 * s];
    const radius = 7.4 * s;
    const fadeOut = progress > 0.86 ? this.clamp01(1.0 - (progress - 0.86) / 0.14) : 1.0;

    for (let i = 0; i < centersY.length; i++) {
      const start = i * 0.18;
      const raw = this.clamp01((progress - start) / 0.16);
      const lit = this.easeOutCubic(raw) * fadeOut;
      const cy = centersY[i];
      const pop = (raw > 0 && raw < 1.0) ? Math.sin(raw * Math.PI) * 0.16 : 0.0;
      const r = radius * (1.0 + pop * fadeOut);

      if (lit > 0.05) {
        const glowRadius = r * 1.55;
        const glowGrad = ctx.createRadialGradient(0, cy, r * 0.25, 0, cy, glowRadius);
        glowGrad.addColorStop(0.0, this.colorWithAlpha(AppColors.hongguoRed, 0.30 * lit));
        glowGrad.addColorStop(1.0, this.colorWithAlpha(AppColors.hongguoRed, 0.0));
        ctx.beginPath();
        ctx.fillStyle = glowGrad;
        ctx.arc(0, cy, glowRadius, 0, Math.PI * 2);
        ctx.fill();
      }

      ctx.beginPath();
      ctx.fillStyle = AppColors.bgElevated;
      ctx.arc(0, cy, r, 0, Math.PI * 2);
      ctx.fill();

      ctx.beginPath();
      ctx.strokeStyle = AppColors.divider;
      ctx.lineWidth = 1.2 * s;
      ctx.arc(0, cy, r, 0, Math.PI * 2);
      ctx.stroke();

      if (lit > 0.01) {
        const grad = ctx.createRadialGradient(-0.32 * r, cy - 0.35 * r, 0, 0, cy, r * 0.95);
        grad.addColorStop(0.0, this.colorWithAlpha(AppColors.hongguoRedLight, lit));
        grad.addColorStop(0.65, this.colorWithAlpha(AppColors.hongguoRed, lit));
        grad.addColorStop(1.0, this.colorWithAlpha(AppColors.hongguoOrange, lit));

        ctx.beginPath();
        ctx.fillStyle = grad;
        ctx.arc(0, cy, r, 0, Math.PI * 2);
        ctx.fill();

        ctx.beginPath();
        ctx.fillStyle = `rgba(255, 255, 255, ${(0.78 * lit).toFixed(3)})`;
        ctx.arc(-0.34 * r, cy - 0.34 * r, 1.9 * s, 0, Math.PI * 2);
        ctx.fill();
      }
    }

    ctx.restore();
  }

  build() {
    Column() {
      Canvas(this.ctx)
        .width(this.getCanvasWidth())
        .height(this.getCanvasHeight())
        .onReady(() => {
          this.canvasReady = true;
          this.drawFrame(this.currentProgress);
        })

      Text(this.label || '正在加载精选短剧...')
        .fontSize(this.isTelevision() ? 18 : 15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColors.textPrimary)
        .textAlign(TextAlign.Center)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 14 })

      if (this.hint) {
        Text(this.hint)
          .fontSize(this.isTelevision() ? 14.5 : 13)
          .fontColor(AppColors.textSecondary)
          .textAlign(TextAlign.Center)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ top: 6 })
      }
    }
    .padding({ left: 24, right: 24 })
    .alignItems(HorizontalAlign.Center)
  }
}
