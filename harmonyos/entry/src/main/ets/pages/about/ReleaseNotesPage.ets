import router from '@ohos.router';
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
  private readonly releaseHistory: VersionItem[] = [
    {
      version: 'v1.0.0',
      date: '2026-12-20',
      badge: '当前最新',
      highlights: [
        '新增 WebDAV 跨端双向云同步（PBKDF2-SHA256 + AES-256-GCM 端到端加密与 30 天墓碑合并，兼容 Flutter 版）',
        '重构备份恢复、数字应用锁（setWindowPrivacyMode 后台隐私遮罩）、实时播放诊断日记与 JS 插件动态重载页',
        '升级黑曜石红视觉体系与冰糖葫芦串渐亮加载动画，详情页新增离线并发队列与“仅选未缓存”去重保护',
        '播放器新增左右滑屏快进 HUD、双击播停、横屏片源全屏自动旋屏、弹幕多轨道避让与推荐页上下滑防误触开关'
      ]
    },
    {
      version: 'v1.0.0',
      date: '2026-12-05',
      badge: '核心重构',
      highlights: [
        '同步 JS 运行时二进制 fetch（blob/base64）、cryptoHost.decryptAesCbc 硬件解密、封面钩子与 LRU 磁盘缓存服务',
        '离线下载新增 HLS（.m3u8）主/子清单解析、并发分片拉取、AES-128-CBC 端侧解密与本地无损合并播放支持',
        '离线缓存页面新增单集与整剧批量视频导出，支持系统“文件”选择器指定保存位置及应用共享目录导出',
        '优化离线与在线播放全屏沉浸系统栏防抖动与播放进度定时/切集/退出强制持久化，支持续播精准定位',
        'CENC 解密迁移至 taskpool 工作线程，消除大体积 1080P 视频解密对主线程的阻塞'
      ]
    },
    {
      version: 'v1.0.0',
      date: '2026-12-02',
      badge: '功能同步',
      highlights: [
        '全面对齐最新纯 JSON 官方数据源规范（hongguo.js v1.1.0-dev.23），修复接口分类与全部榜单解析',
        '同步播放器视口填充样式（纯黑 / 主题色 / 短剧海报氛围）、后台听剧模式、实时弹幕与评论表情解析',
        '推荐流支持 4 秒自动隐藏覆层、一键跳转全屏续播及切页自动静音暂停',
        '详情页新增待上线剧集预约同步、多季原地切换、智能续播与批量离线缓存队列',
        '离线下载全面升级为真实 CENC 解密落盘、按短剧合集分类聚合与离线播放全屏支持',
        '新增播放设置、播放器填充样式、存储空间与实时网络诊断二级页面，真实统计机身可用空间',
        '完善扫码/短信真实登录 Cookie 持久化与个人中心追剧、历史、点赞、关注主播与主播详情页'
      ]
    },
    {
      version: 'v1.0.0',
      date: '2026-11-19',
      badge: '历史里程碑',
      highlights: [
        '同步接入红果短剧官方逆向评论接口，播放器支持短剧评论与多级回复互动体系',
        '重构播放器居中暂停控制区，采用现代化毛玻璃质感悬浮圆钮，优化图标视觉重心',
        '“我的”页面追剧与历史记录全新升级为紧凑多列自适应网格，单屏展现更多剧目',
        '修复初次切换至历史记录标签页时未自动拉取数据的显示时序问题',
        '联系方式页面重构为单屏全览紧凑布局，更新官方反馈渠道并消除冗余商务文案',
        '深色模式全局背景底色升级融入暖橙质感炭黑，全方位优化浅色与深色对比度',
        '同步更新官方最新 hongguo.js 数据源引擎与创作者主播作品接口'
      ]
    },
    {
      version: 'v1.0.0',
      date: '2026-11-15',
      badge: '正式版本',
      highlights: [
        '采用纯血鸿蒙 HarmonyOS NEXT (API 12+) 原生 ArkTS / Stage 模型全新重构',
        '接入官方短剧规范数据源 hongguo.js，端侧独立沙箱执行',
        '支持 CENC AES-128-CTR 硬件级视频流解密与 1080P 高清流畅起播',
        '实现沉浸式推荐短剧流上滑无缝切集与首帧秒开体验',
        '支持官方二维码扫码登录、状态轮询与账号数据持久化',
        '设置页全功能全面重构为原生二级页面，对齐多端一致交互体验',
        '严格遵守单文件单类、行数解耦与集中色彩管理规范'
      ]
    },
    {
      version: 'v0.9.8',
      date: '2026-11-03',
      badge: '公测版本',
      highlights: [
        '接入官方数据源动态签名与沙箱调用机制',
        '支持沉浸全屏双击播放/暂停、滑动调节亮度与音量手势',
        '支持历史记录、追剧收藏与本地首选项存储'
      ]
    },
    {
      version: 'v0.9.0',
      date: '2026-10-23',
      badge: '首版原型',
      highlights: [
        '完成纯端侧无中心化代理服务的架构设计',
        '支持短剧列表浏览、搜索与分集切换'
      ]
    }
  ];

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
          .fontColor(AppColors.white)
          .backgroundColor(item.badge === '当前最新' ? AppColors.hongguoRed : AppColors.whiteAlpha20)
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
        ForEach(item.highlights, (highlight: string, index: number) => {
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
      // 顶部导航栏
      Row() {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_arrow_back'))
            .width(20)
            .height(20)
            .fillColor(AppColors.textPrimary)
        }
        .width(36)
        .height(36)
        .backgroundColor(AppColors.whiteAlpha10)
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

      // 内容列表
      Scroll() {
        Column({ space: 16 }) {
          ForEach(this.releaseHistory, (item: VersionItem) => {
            this.VersionCard(item);
          }, (item: VersionItem) => `${item.version}_${item.date}`)
        }
        .padding({ left: 16, right: 16, top: 8, bottom: 40 })
      }
      .align(Alignment.TopStart)
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColors.bgDark)
  }
}
