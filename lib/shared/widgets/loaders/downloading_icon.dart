import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

/// A looping Lottie download animation (arrow dropping into a tray), tinted to
/// [color], for "downloading" dialogs.
class DownloadingIcon extends StatelessWidget {
  const DownloadingIcon({super.key, required this.color, this.size = 36});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Lottie.asset(
      'assets/lotties/download.json',
      width: size,
      height: size,
      fit: BoxFit.contain,
      // The dialog still shows an icon when the animation file is missing.
      errorBuilder: (_, _, _) =>
          Icon(Icons.download_rounded, size: size, color: color),
      delegates: LottieDelegates(
        values: [
          ValueDelegate.color(const ['**', 'Stroke 1', 'Color'], value: color),
        ],
      ),
    );
  }
}
