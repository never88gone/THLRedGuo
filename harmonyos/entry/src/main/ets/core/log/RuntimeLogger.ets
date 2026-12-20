import hilog from '@ohos.hilog';

const DOMAIN = 0x0000;

export interface RuntimeLogEntry {
  id: number;
  level: string;
  tag: string;
  message: string;
  time: string;
  timestamp: number;
}

export class RuntimeLogger {
  private static instance: RuntimeLogger;
  private entries: RuntimeLogEntry[] = [];
  private nextId: number = 1;
  private readonly maxEntries: number = 300;

  public static getInstance(): RuntimeLogger {
    if (!RuntimeLogger.instance) {
      RuntimeLogger.instance = new RuntimeLogger();
    }
    return RuntimeLogger.instance;
  }

  private formatTime(ts: number): string {
    const d = new Date(ts);
    const hh = String(d.getHours()).padStart(2, '0');
    const mm = String(d.getMinutes()).padStart(2, '0');
    const ss = String(d.getSeconds()).padStart(2, '0');
    return `${hh}:${mm}:${ss}`;
  }

  public log(level: string, tag: string, message: string): void {
    const now = Date.now();
    const entry: RuntimeLogEntry = {
      id: this.nextId++,
      level: level,
      tag: tag,
      message: message,
      time: this.formatTime(now),
      timestamp: now
    };
    this.entries.unshift(entry);
    if (this.entries.length > this.maxEntries) {
      this.entries = this.entries.slice(0, this.maxEntries);
    }
    if (level === 'ERROR') {
      hilog.error(DOMAIN, tag, '%{public}s', message);
    } else if (level === 'WARN') {
      hilog.warn(DOMAIN, tag, '%{public}s', message);
    } else {
      hilog.info(DOMAIN, tag, '%{public}s', message);
    }
  }

  public info(tag: string, message: string): void {
    this.log('INFO', tag, message);
  }

  public warn(tag: string, message: string): void {
    this.log('WARN', tag, message);
  }

  public error(tag: string, message: string): void {
    this.log('ERROR', tag, message);
  }

  public getLogs(): RuntimeLogEntry[] {
    return this.entries.slice();
  }

  public clearLogs(): void {
    this.entries = [];
  }

  public exportText(): string {
    const ordered = this.entries.slice().reverse();
    const lines: string[] = [];
    for (let i = 0; i < ordered.length; i++) {
      const e = ordered[i];
      lines.push(`[${e.time}] [${e.level}] [${e.tag}] ${e.message}`);
    }
    return lines.join('\n');
  }
}
