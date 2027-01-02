import router from '@ohos.router';
import util from '@ohos.util';
import common from '@ohos.app.ability.common';
import { AppColors } from '../../common/AppColors';
import { AppDimensions } from '../../common/AppDimensions';

interface VersionItem {
  version: string;
  date: string;
  badge: string;
  highlights: string[];
}

@Entry
@Component
struct ReleaseNotesPage {
  @StorageProp('themeVersion') themeVersion: number = 0;
  @State releaseHistory: VersionItem[] = [];

  aboutToAppear(): void {
    this.loadReleaseNotes();
  }

  private loadReleaseNotes(): void {
    let content = '';
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const bytes = ctx.resourceManager.getRawFileContentSync('release.md');
      content = util.TextDecoder.create('utf-8').decodeToString(bytes);
    } catch (_) {}

    const parsed = this.parseMarkdown(content);
    this.releaseHistory = parsed;
  }

  private parseMarkdown(markdown: string): VersionItem[] {
    if (!markdown || !markdown.trim()) {
      return [];
    }
    const lines = markdown.split(/\r?\n/);
    const notes: VersionItem[] = [];
    let currentHeader: string | null = null;
    let currentLines: string[] = [];

    const commit = () => {
      if (currentHeader === null) return;
      const header = currentHeader;
      const items: string[] = [];
      for (let i = 0; i < currentLines.length; i++) {
        const trimmed = currentLines[i].trim();
        if (trimmed.startsWith('- ') || trimmed.startsWith('* ') || trimmed.startsWith('• ')) {
          const itemText = trimmed.substring(2).trim();
          if (itemText) items.push(itemText);
        } else if (/^\d+\.\s+/.test(trimmed)) {
          const itemText = trimmed.replace(/^\d+\.\s+/, '').trim();
          if (itemText) items.push(itemText);
        } else if (trimmed && !trimmed.startsWith('#')) {
          items.push(trimmed);
        }
      }

      const dateMatch = /\b(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})\b/.exec(header);
      let dateStr = header;
      if (dateMatch) {
        const m = dateMatch[2].length < 2 ? `0${dateMatch[2]}` : dateMatch[2];
        const d = dateMatch[3].length < 2 ? `0${dateMatch[3]}` : dateMatch[3];
        dateStr = `${dateMatch[1]}-${m}-${d}`;
      }

      const verMatch = /\[?v?(\d+\.\d+(?:\.\d+)?(?:[-+][a-zA-Z0-9_.-]+)?)\]?/.exec(header);
      const rawVer = verMatch ? verMatch[1] : '1.0.0';
      const version = rawVer.startsWith('v') ? rawVer : `v${rawVer}`;

      notes.push({
        version: version,
        date: dateStr,
        badge: notes.length === 0 ? '当前最新' : '历史版本',
        highlights: items
      });
    };

    for (let i = 0; i < lines.length; i++) {
      const trimmed = lines[i].trim();
      if (trimmed.startsWith('## ')) {
        commit();
        currentHeader = trimmed.substring(3).trim();
        currentLines = [];
      } else if (currentHeader !== null) {
        currentLines.push(lines[i]);
      }
    }
    commit();

    notes.sort((a: VersionItem, b: VersionItem) => b.date.localeCompare(a.date));
    for (let i = 0; i < notes.length; i++) {
      notes[i].badge = i === 0 ? '当前最新' : '历史版本';
    }
    return notes;
  }

  @Builder
  VersionCard(item: VersionItem) {
    Column({ space: 12 }) {
      Row() {
        Text(item.version)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)

        Text(item.badge)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(item.badge === '当前最新' ? AppColors.white : AppColors.textSecondary)
          .backgroundColor(item.badge === '当前最新' ? AppColors.hongguoRed : AppColors.bgElevated)
          .border({
            width: 0.8,
            color: item.badge === '当前最新' ? AppColors.transparent : AppColors.divider
          })
          .borderRadius(10)
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
          .margin({ left: 10 })

        Blank()

        Text(item.date)
          .fontSize(12)
          .fontColor(AppColors.textSecondary)
      }
      .width('100%')

      Divider()
        .color(AppColors.divider)
        .height(1)

      Column({ space: 8 }) {
        ForEach(item.highlights, (highlight: string) => {
          Row() {
            Text('• ')
              .fontSize(14)
              .fontColor(AppColors.hongguoRed)
              .fontWeight(FontWeight.Bold)

            Text(highlight)
              .fontSize(13)
              .fontColor(AppColors.textSecondary)
              .lineHeight(19)
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }, (highlight: string) => highlight)
      }
      .width('100%')
    }
    .width('100%')
    .padding(AppDimensions.paddingMd)
    .backgroundColor(AppColors.bgCard)
    .borderRadius(AppDimensions.radiusMd)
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

        Text('更新内容')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.textPrimary)
          .margin({ left: 12 })

        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 38, bottom: 12 })

      Scroll() {
        Column({ space: 16 }) {
          if (this.releaseHistory.length === 0) {
            Text('暂无更新记录')
              .fontSize(13)
              .fontColor(AppColors.textSecondary)
              .padding({ top: 32 })
          } else {
            ForEach(this.releaseHistory, (item: VersionItem) => {
              this.VersionCard(item);
            }, (item: VersionItem) => `${item.version}_${item.date}`)
          }
        }
        .padding({ left: 16, right: 16, top: 8, bottom: 40 })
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
