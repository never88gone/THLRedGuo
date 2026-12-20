import 'package:flutter/material.dart';

import 'package:THLRedLook/utils/theme/app_colors.dart';
import 'package:THLRedLook/utils/emoji/emoji_helper.dart';
import 'package:THLRedLook/views/remote/tv_focus_frame.dart';

/// 支持超过 maxLines（默认 3 行）折叠与展开收起的多行评论文本组件
class ExpandableCommentText extends StatefulWidget {
  const ExpandableCommentText({
    super.key,
    required this.text,
    this.maxLines = 3,
    this.style,
  });

  final String text;
  final int maxLines;
  final TextStyle? style;

  @override
  State<ExpandableCommentText> createState() => _ExpandableCommentTextState();
}

class _ExpandableCommentTextState extends State<ExpandableCommentText> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant ExpandableCommentText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = EmojiHelper.withEmojiFont(
      widget.style ??
          const TextStyle(
            color: AppColors.white,
            fontSize: 14,
            height: 1.4,
          ),
    );
    final displayText = EmojiHelper.emojify(widget.text);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        if (!maxWidth.isFinite || maxWidth <= 0) {
          return Text(
            displayText,
            style: textStyle,
            maxLines: _expanded ? null : widget.maxLines,
            overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          );
        }

        final span = TextSpan(text: displayText, style: textStyle);
        final tp = TextPainter(
          text: span,
          maxLines: widget.maxLines,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: maxWidth);

        final bool isExceeded = tp.didExceedMaxLines;

        if (!isExceeded) {
          return Text(
            displayText,
            style: textStyle,
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              displayText,
              style: textStyle,
              maxLines: _expanded ? null : widget.maxLines,
              overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            TvFocusableControl(
              borderRadius: 6,
              borderWidth: 2,
              semanticLabel: _expanded ? '收起' : '展开全文',
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _expanded ? '收起' : '展开全文',
                      style: const TextStyle(
                        color: AppColors.hongguoRed,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 15,
                      color: AppColors.hongguoRed,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
