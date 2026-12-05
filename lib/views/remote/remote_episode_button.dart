import 'package:flutter/material.dart';

import 'package:THLRedLook/views/remote/remote_target.dart';

class RemoteEpisodeButton extends StatelessWidget {
  const RemoteEpisodeButton({
    super.key,
    required this.number,
    required this.onPressed,
    this.vip = false,
    this.current = false,
    this.downloaded = false,
    this.compact = false,
    this.focusNode,
    this.onFocus,
  });
  final int number;
  final bool vip;
  final bool current;
  final bool downloaded;
  final bool compact;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final VoidCallback? onFocus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RemoteTarget(
      focusNode: focusNode,
      onFocus: onFocus,
      selected: current && !downloaded,
      radius: compact ? 12 : 16,
      padding: compact ? const EdgeInsets.all(2) : const EdgeInsets.all(4),
      borderWidth: compact ? 0.8 : 1.2,
      outlined: true,
      onPressed: onPressed,
      label: '第 $number 集${vip ? '，VIP 试看' : ''}${downloaded ? '，已下载' : ''}',
      child: Opacity(
        opacity: downloaded ? 0.55 : 1.0,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  '$number',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 14 : 20,
                    fontWeight: current && !downloaded
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
              if (downloaded) ...[
                SizedBox(width: compact ? 2 : 4),
                Icon(
                  Icons.download_done_rounded,
                  color: scheme.primary,
                  size: compact ? 14 : 17,
                ),
              ] else if (vip) ...[
                SizedBox(width: compact ? 2 : 4),
                Icon(
                  Icons.workspace_premium_rounded,
                  color: scheme.tertiary,
                  size: compact ? 15 : 18,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
