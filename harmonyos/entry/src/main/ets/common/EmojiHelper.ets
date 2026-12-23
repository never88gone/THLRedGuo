export class EmojiHelper {
  private static readonly CUSTOM_MAP: Record<string, string> = {
    '[微笑]': '😊',
    '[大笑]': '😆',
    '[笑哭]': '😂',
    '[偷笑]': '🤭',
    '[呲牙]': '😁',
    '[调皮]': '😜',
    '[捂脸]': '🤦',
    '[机智]': '🤓',
    '[思考]': '🤔',
    '[流泪]': '😭',
    '[哭]': '😭',
    '[发怒]': '😡',
    '[生气]': '😡',
    '[可爱]': '🥰',
    '[害羞]': '😳',
    '[白眼]': '🙄',
    '[委屈]': '🥺',
    '[酷]': '😎',
    '[困]': '🥱',
    '[给力]': '💪',
    '[加油]': '💪',
    '[666]': '🤙',
    '[点赞]': '👍',
    '[赞]': '👍',
    '[强]': '👍',
    '[爱心]': '❤️',
    '[心]': '❤️',
    '[比心]': '🫰',
    '[鼓掌]': '👏',
    '[抱拳]': '🙏',
    '[握手]': '🤝',
    '[胜利]': '✌️',
    '[耶]': '✌️',
    '[庆祝]': '🎉',
    '[火]': '🔥',
    '[便便]': '💩',
    '[衰]': '😞',
    '[吐血]': '🤮',
    '[汗]': '😅',
    '[问号]': '❓',
    '[叹号]': '❗️',
    '[100]': '💯',
    '[红包]': '🧧',
    '[玫瑰]': '🌹',
    '[爽]': '🤩',
    '[爱慕]': '😍',
    '[震惊]': '😲',
    '[惊呆]': '😱',
    '[惊喜]': '🥳',
    '[飞吻]': '😘',
    '[泪奔]': '😭',
    '[笑]': '😄',
    '[坏笑]': '😏',
    '[打call]': '👏',
    '[看]': '👀',
    '[吃瓜]': '🍉',
    '[绝了]': '🔥',
    '[酷拽]': '😎',
    '[舔屏]': '🤤'
  };

  private static readonly SHORTCODE_MAP: Record<string, string> = {
    ':smile:': '😄',
    ':joy:': '😂',
    ':rofl:': '🤣',
    ':heart:': '❤️',
    ':fire:': '🔥',
    ':thumbsup:': '👍',
    ':+1:': '👍',
    ':clap:': '👏',
    ':cry:': '😢',
    ':sob:': '😭',
    ':angry:': '😡',
    ':sunglasses:': '😎',
    ':thinking:': '🤔',
    ':tada:': '🎉',
    ':100:': '💯',
    ':ok_hand:': '👌',
    ':pray:': '🙏',
    ':rose:': '🌹'
  };

  public static emojify(input: string): string {
    if (!input) return '';
    let result = input;
    if (result.indexOf('[') >= 0 && result.indexOf(']') >= 0) {
      result = result.replace(/\[[^\]\s]{1,6}\]/g, (match: string) => {
        const mapped = EmojiHelper.CUSTOM_MAP[match];
        return mapped !== undefined ? mapped : match;
      });
    }
    if (result.indexOf(':') >= 0) {
      result = result.replace(/:[a-zA-Z0-9_+-]{1,24}:/g, (match: string) => {
        const mapped = EmojiHelper.SHORTCODE_MAP[match.toLowerCase()];
        return mapped !== undefined ? mapped : match;
      });
    }
    return result;
  }
}
