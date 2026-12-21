import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:mobo_rental/Core/Widgets/common/snack_bar.dart';
import 'package:signature/signature.dart';

/// A pop-up for capturing a signature, as the sales app does it.
///
/// Drawing inline left the canvas only as tall as the tab strip had room for;
/// a dialog gives it a canvas worth signing on. A signature can also be loaded
/// from the gallery instead of drawn.
///
/// Returns the signature as PNG bytes, or null if dismissed.
class SignatureCaptureDialog extends StatefulWidget {
  const SignatureCaptureDialog({super.key});

  static Future<Uint8List?> show(BuildContext context) {
    return showDialog<Uint8List>(
      context: context,
      builder: (_) => const SignatureCaptureDialog(),
    );
  }

  @override
  State<SignatureCaptureDialog> createState() => _SignatureCaptureDialogState();
}

class _SignatureCaptureDialogState extends State<SignatureCaptureDialog> {
  /// CSS `DarkBlue`, the colour Odoo's own signature widget draws in.
  static const Color _inkColor = Color(0xFF00008B);

  /// White space kept around the drawing when it is exported, so a short
  /// stroke is not cropped to a tiny image and then stretched.
  static const int _exportMargin = 32;

  static const double _canvasHeight = 220;

  late final SignatureController _controller;
  Uint8List? _loaded;

  @override
  void initState() {
    super.initState();
    _controller = SignatureController(penColor: _inkColor, penStrokeWidth: 2);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final image = await ImagePickerPlatform.instance.getImageFromSource(
        source: ImageSource.gallery,
        options: const ImagePickerOptions(imageQuality: 50),
      );
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      setState(() {
        _loaded = bytes;
        _controller.clear();
      });
    } catch (_) {
      if (mounted) {
        CustomSnackbar.showError(context, 'Could not open that image.');
      }
    }
  }

  void _clear() {
    setState(() {
      _controller.clear();
      _loaded = null;
    });
  }

  Future<void> _done() async {
    if (_loaded != null) {
      Navigator.pop(context, _loaded);
      return;
    }
    if (_controller.isEmpty) {
      CustomSnackbar.showError(context, 'Please sign before saving.');
      return;
    }
    final width = _controller.defaultWidth;
    final height = _controller.defaultHeight;
    final bytes = await _controller.toPngBytes(
      width: width == null ? null : width + _exportMargin * 2,
      height: height == null ? null : height + _exportMargin * 2,
    );
    if (bytes == null || !mounted) return;
    Navigator.pop(context, bytes);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).primaryColor;

    return Dialog(
      backgroundColor: isDark ? Colors.grey[900] : Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Signature',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: _clear,
                  child: Text(
                    'Clear',
                    style: TextStyle(
                      color: primary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _load,
                icon: Icon(
                  Icons.upload_file_outlined,
                  size: 18,
                  color: primary,
                ),
                label: Text(
                  _loaded == null ? 'Load from image' : 'Choose another',
                  style: TextStyle(
                    color: primary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              height: _canvasHeight,
              decoration: BoxDecoration(
                // White in both themes: a signature is ink on paper.
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: primary.withValues(alpha: 0.3),
                  width: 1.5,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: _loaded != null
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: Image.memory(_loaded!, fit: BoxFit.contain),
                    )
                  : Signature(
                      controller: _controller,
                      backgroundColor: Colors.white,
                      height: _canvasHeight,
                    ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primary,
                      side: BorderSide(color: primary),
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _done,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
