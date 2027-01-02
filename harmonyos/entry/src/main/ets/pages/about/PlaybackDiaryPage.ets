import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import pasteboard from '@ohos.pasteboard';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';
import { RuntimeLogger, RuntimeLogEntry } from '../../core/log/RuntimeLogger';
import { CoreEngine } from '../../core/engine/CoreEngine';

interface DiaryLogEntry {
  level: string;
  tag: string;
  message: string;
  time: string;
}

@Entry
@Component
struct PlaybackDiaryPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State logList: DiaryLogEntry[] = [];
  @State filterMode: number = 0; // 0: 全部, 1: 警告与错误, 2: 网络请求
  @State runtimeReady: boolean = false;
  @State spiderVersion: string = '';

  aboutToAppear(): void {
    this.loadLogs();
  }

  onPageShow(): void {
    this.loadLogs();
  }

  private formatClock(ts: number): string {
    const d = new Date(ts > 0 ? ts : Date.now());
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    const ss = String(d.getSeconds()).padStart(2, '0');
    return `${hh}:${mm}:${ss}`;
  }

  private simplifyUrl(raw: string): string {
    if (!raw) return '';
    const qIdx = raw.indexOf('?');
    const base = qIdx >= 0 ? raw.substring(0, qIdx) : raw;
    return base.length > 72 ? base.substring(0, 72) + '...' : base;
  }

  private loadLogs(): void {
    const engine = CoreEngine.getInstance();
    this.runtimeReady = engine.isRuntimeReady();
    this.spiderVersion = engine.getSpiderVersion();

    const combined: DiaryLogEntry[] = [];
    const runtimeLogs: RuntimeLogEntry[] = RuntimeLogger.getInstance().getLogs();
    for (let i = 0; i < runtimeLogs.length; i++) {
      const r = runtimeLogs[i];
      if (this.filterMode === 1 && r.level !== 'WARN' && r.level !== 'ERROR') continue;
      if (this.filterMode === 2) continue;
      combined.push({
        level: r.level,
        tag: r.tag,
        message: r.message,
        time: r.time
      });
    }

    if (this.filterMode === 0 || this.filterMode === 2) {
      const netLogs = engine.getNetworkDiagnostics();
      for (let i = netLogs.length - 1; i >= 0; i--) {
        const n = netLogs[i];
        combined.push({
          level: n.ok ? 'INFO' : 'WARN',
          tag: 'Network',
          message: `${n.method} HTTP ${n.status} (${n.durationMs}ms) ${this.simplifyUrl(n.url)}${n.error ? ' · ' + n.error : ''}`,
          time: this.formatClock(n.time)
        });
      }
    }

    if (combined.length === 0) {
      combined.push({
        level: 'INFO',
        tag: 'JsSandbox',
        message: `站源引擎状态：${this.runtimeReady ? '已就绪' : '初始化中'} · hongguo.js v${this.spiderVersion}`,
        time: this.formatClock(Date.now())
      });
    }

    this.logList = combined;
  }

  private copyAllLogs(): void {
    const text = this.logList.map((item: DiaryLogEntry) => `[${item.time}] [${item.level}] [${item.tag}] ${item.message}`).join('\n');
    try {
      const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(pasteData);
      promptAction.showToast({ message: `已复制 ${this.logList.length} 条诊断日志到剪贴板` });
    } catch (_) {
      promptAction.showToast({ message: '复制日志失败' });
    }
  }

  private clearLogs(): void {
    RuntimeLogger.getInstance().clearLogs();
    RuntimeLogger.getInstance().info('Diary', '用户已手动清空运行日志，继续监听实时播放与解析轨迹');
    this.loadLogs();
    promptAction.showToast({ message: '日记已清空' });
  }

  build() {
    Column() {
      Row() {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_arrow_back'))
            .width(20)
            .height(20)
            .fillColor(AppColors.textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(AppColors.bgCard)
        .border({ width: 0.8, color: AppColors.divider })
        .onClick(() => {
          router.back();
        })

        Text('播放诊断日记')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)
          .margin({ left: 12 })

        Blank()

        Button('刷新')
          .fontSize(12)
          .fontColor(AppColors.textPrimary)
          .backgroundColor(AppColors.bgCard)
          .border({ width: 0.8, color: AppColors.divider })
          .borderRadius(14)
          .height(28)
          .padding({ left: 12, right: 12 })
          .margin({ right: 8 })
          .onClick(() => {
            this.loadLogs();
            promptAction.showToast({ message: '日志已刷新' });
          })

        Button('复制')
          .fontSize(12)
          .fontColor(AppColors.white)
          .backgroundColor(AppColors.hongguoRed)
          .borderRadius(14)
          .height(28)
          .padding({ left: 12, right: 12 })
          .onClick(() => {
            this.copyAllLogs();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 38, bottom: 12 })

      Column({ space: 8 }) {
        Row() {
          Text('内核实时诊断追踪')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.textPrimary)

          Blank()

          Text(this.runtimeReady ? `● 沙箱就绪 · v${this.spiderVersion}` : '● 初始化中')
            .fontSize(12)
            .fontColor(this.runtimeReady ? AppColors.success : AppColors.warning)
        }
        .width('100%')

        Text('实时采集 JS 站源解析、CENC AES-128-CTR 解密、AVPlayer 渲染管线及下载器轨迹。')
          .fontSize(12)
          .fontColor(AppColors.textSecondary)
          .lineHeight(17)

        Row({ space: 8 }) {
          Button('全部日志')
            .fontSize(11)
            .height(26)
            .borderRadius(13)
            .fontColor(this.filterMode === 0 ? AppColors.white : AppColors.textSecondary)
            .backgroundColor(this.filterMode === 0 ? AppColors.hongguoRed : AppColors.bgElevated)
            .onClick(() => {
              this.filterMode = 0;
              this.loadLogs();
            })

          Button('警告 / 错误')
            .fontSize(11)
            .height(26)
            .borderRadius(13)
            .fontColor(this.filterMode === 1 ? AppColors.white : AppColors.textSecondary)
            .backgroundColor(this.filterMode === 1 ? AppColors.hongguoRed : AppColors.bgElevated)
            .onClick(() => {
              this.filterMode = 1;
              this.loadLogs();
            })

          Button('网络请求')
            .fontSize(11)
            .height(26)
            .borderRadius(13)
            .fontColor(this.filterMode === 2 ? AppColors.white : AppColors.textSecondary)
            .backgroundColor(this.filterMode === 2 ? AppColors.hongguoRed : AppColors.bgElevated)
            .onClick(() => {
              this.filterMode = 2;
              this.loadLogs();
            })
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('100%')
      .padding(AppDimensions.paddingMd)
      .backgroundColor(AppColors.bgCard)
      .margin({ left: 16, right: 16, bottom: 12 })
      .borderRadius(AppDimensions.radiusMd)
      .alignItems(HorizontalAlign.Start)

      Scroll() {
        Column({ space: 8 }) {
          ForEach(this.logList, (log: DiaryLogEntry, index: number) => {
            Column({ space: 4 }) {
              Row() {
                Text(`[${log.level}]`)
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(log.level === 'ERROR' ? AppColors.error : (log.level === 'WARN' ? AppColors.warning : AppColors.hongguoRed))

                Text(`[${log.tag}]`)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(AppColors.textPrimary)
                  .margin({ left: 4 })

                Blank()

                Text(log.time)
                  .fontSize(11)
                  .fontColor(AppColors.textMuted)
              }
              .width('100%')

              Text(log.message)
                .fontSize(12)
                .fontColor(AppColors.textSecondary)
                .lineHeight(17)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .backgroundColor(AppColors.bgCard)
            .borderRadius(AppDimensions.radiusSm)
            .alignItems(HorizontalAlign.Start)
          }, (log: DiaryLogEntry, index: number) => `${index}_${log.time}_${log.tag}`)

          Row() {
            Blank()

            Button('清空日记')
              .fontSize(12)
              .fontColor(AppColors.textSecondary)
              .backgroundColor(AppColors.bgCard)
              .border({ width: 0.8, color: AppColors.divider })
              .borderRadius(14)
              .height(28)
              .padding({ left: 14, right: 14 })
              .margin({ top: 12, bottom: 32 })
              .onClick(() => {
                this.clearLogs();
              })

            Blank()
          }
          .width('100%')
        }
        .padding({ left: 16, right: 16, bottom: 30 })
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeVersion >= 0 ? AppColors.bgDark : AppColors.bgDark)
  }
}
