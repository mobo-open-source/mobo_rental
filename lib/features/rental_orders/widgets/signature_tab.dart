import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:mobo_rental/Core/Widgets/common/snack_bar.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/features/rental_orders/widgets/signature_capture_dialog.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/shared/widgets/pickers/mobo_date_picker.dart';

/// Shows the customer's signature on an order, or lets them sign it.
class SignatureTab extends StatefulWidget {
  final int orderID;
  final String? existingSignedBy;
  final String? existingSignedOn;
  final String? signatureBytes;

  const SignatureTab({
    super.key,
    required this.orderID,
    this.existingSignedBy,
    this.existingSignedOn,
    this.signatureBytes,
  });

  @override
  State<SignatureTab> createState() => _SignatureTabState();
}

class _SignatureTabState extends State<SignatureTab>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _signedByController = TextEditingController();
  DateTime? _signedOnDate;
  Uint8List? _capturedSignature;

  @override
  void initState() {
    super.initState();
    if (widget.existingSignedBy != null) {
      _signedByController.text = widget.existingSignedBy!;
    }

    if (widget.existingSignedOn != null) {
      try {
        _signedOnDate = DateTime.parse(widget.existingSignedOn!);
      } catch (_) {}
    }

    if (widget.signatureBytes != null && widget.signatureBytes!.isNotEmpty) {
      try {
        _capturedSignature = base64Decode(widget.signatureBytes!);
      } catch (_) {
        CustomSnackbar.showError(context, 'Failed to load Signature');
      }
    }
  }

  @override
  void dispose() {
    _signedByController.dispose();
    super.dispose();
  }

  /// The tab view drops a page once it is scrolled off, and with it everything
  /// held here — the name, the date, the strokes drawn so far, a captured or
  /// uploaded image — so switching tabs would start the form over. A text field
  /// with focus keeps its page alive on its own, which is why it only showed
  /// once the keyboard was closed.
  @override
  bool get wantKeepAlive => true;

  /// Opens the capture dialog and keeps what comes back. Nothing is sent to
  /// Odoo until Save Signature.
  Future<void> _captureSignature() async {
    final bytes = await SignatureCaptureDialog.show(context);
    if (bytes == null || !mounted) return;
    final replaced = _capturedSignature != null;
    setState(() => _capturedSignature = bytes);
    CustomSnackbar.showSuccess(
      context,
      replaced
          ? 'Signature updated — tap Save Signature to send it'
          : 'Signature captured — tap Save Signature to send it',
    );
  }

  void _clearSignature() {
    setState(() => _capturedSignature = null);
    CustomSnackbar.showSuccess(context, 'Signature image cleared');
  }

  /// A field label as the sales app draws it: 16px semibold, with a red star
  /// when the field is required.
  Widget _fieldLabel(String text, bool isDark, {bool isRequired = false}) {
    return Text.rich(
      TextSpan(
        text: text,
        children: [
          if (isRequired)
            const TextSpan(
              text: ' *',
              style: TextStyle(color: Colors.red),
            ),
        ],
      ),
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: isDark ? Colors.white : Colors.black87,
      ),
    );
  }

  static final ButtonStyle _actionStyle = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    minimumSize: const Size(80, 36),
  );

  Widget _actionDivider(bool isDark) => Container(
    height: 24,
    width: 1,
    color: isDark ? Colors.grey[600] : Colors.grey[300],
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasImage = _capturedSignature != null;

    return SingleChildScrollView(
      child: Consumer<RentalOrderProvider>(
        builder: (context, value, child) {
          final enabled = hasImage && !value.savingSignature;
          return Container(
            // Same 10 on every side (plus the page's 10): the space under Save Signature
          // equals the space beside it.
          padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _fieldLabel('Signed By', isDark, isRequired: true),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _signedByController,
                  // Any touch outside lets go of the field — including on the
                  // signature pad, the tab chips and the date row, which would
                  // swallow a tap meant for a screen-level GestureDetector.
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  // The sales app's field: 8px corners, a 1px grey outline and
                  // 16 x 12 padding (a 48px-high field).
                  decoration: InputDecoration(
                    hintText: "Enter name of person signing",
                    hintStyle: TextStyle(
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                    filled: true,
                    fillColor: isDark ? Colors.grey[800] : Colors.grey[50],
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                        color: isDark ? Colors.grey[600]! : Colors.grey[300]!,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                        color: isDark ? Colors.grey[600]! : Colors.grey[300]!,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                        color: Theme.of(context).primaryColor,
                        width: 2,
                      ),
                    ),
                  ),
                  style: TextStyle(color: isDark ? Colors.white : Colors.black),
                ),

                const SizedBox(height: 20),
                _fieldLabel('Signed On', isDark),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () async {
                    final pickedDate = await showMoboDatePicker(
                      context,
                      initialDate: _signedOnDate,
                    );

                    if (pickedDate == null) return;

                    final pickedTime = await showMoboTimePicker(
                      context,
                      initialTime: TimeOfDay.fromDateTime(
                        _signedOnDate ?? DateTime.now(),
                      ),
                    );

                    if (pickedTime == null) return;

                    setState(() {
                      _signedOnDate = DateTime(
                        pickedDate.year,
                        pickedDate.month,
                        pickedDate.day,
                        pickedTime.hour,
                        pickedTime.minute,
                      );
                    });
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.grey[800] : Colors.grey[50],
                      border: Border.all(
                        color: isDark ? Colors.grey[600]! : Colors.grey[300]!,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Text(
                          _signedOnDate != null
                              ? DateFormat(
                                  'MMM dd, yyyy hh:mm a',
                                ).format(_signedOnDate!)
                              : 'Select date and time',
                          style: TextStyle(
                            fontSize: 16,
                            color: _signedOnDate != null
                                ? (isDark ? Colors.white : Colors.black)
                                : Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),
                _fieldLabel('Signature', isDark, isRequired: true),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  height: 160,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(
                      color: isDark ? Colors.grey[600]! : Colors.grey[300]!,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: hasImage
                      ? Padding(
                          padding: const EdgeInsets.all(8),
                          child: Image.memory(
                            _capturedSignature!,
                            fit: BoxFit.contain,
                          ),
                        )
                      : Center(
                          child: Text(
                            'Not signed yet',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey[600],
                            ),
                          ),
                        ),
                ),

                // Drawing happens in a dialog, as in the sales app.
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton.icon(
                      onPressed: _captureSignature,
                      icon: HugeIcon(
                        icon: HugeIcons.strokeRoundedPenTool03,
                        size: 18,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                      label: Text(
                        hasImage ? 'Sign again' : 'Sign',
                        style: TextStyle(
                          color: isDark ? Colors.white : Colors.black87,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      style: _actionStyle,
                    ),
                    if (hasImage) ...[
                      _actionDivider(isDark),
                      TextButton.icon(
                        onPressed: _clearSignature,
                        icon: const Icon(
                          Icons.clear_outlined,
                          size: 18,
                          color: Colors.red,
                        ),
                        label: const Text(
                          'Clear',
                          style: TextStyle(
                            color: Colors.red,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        style: _actionStyle,
                      ),
                    ],
                  ],
                ),

                const SizedBox(height: 30),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    // Still tappable while there is nothing to save, so the tap
                    // can say why instead of doing nothing.
                    onPressed: value.savingSignature
                        ? null
                        : () async {
                            if (!hasImage) {
                              CustomSnackbar.showInfo(
                                context,
                                'There is nothing to save yet. Tap Sign to '
                                'capture a signature first.',
                              );
                              return;
                            }
                            if (_signedByController.text.trim().isEmpty) {
                              CustomSnackbar.showError(
                                context,
                                'Please enter who signed the document!',
                              );
                              return;
                            }
                            await value.saveSignature(
                              context,
                              widget.orderID,
                              _capturedSignature!,
                              _signedByController.text.trim(),
                              _signedOnDate ?? DateTime.now(),
                            );
                          },
                    icon: value.savingSignature
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                isDark ? Colors.grey[400]! : Colors.grey[600]!,
                              ),
                            ),
                          )
                        : Icon(
                            Icons.save,
                            size: 18,
                            color: enabled ? Colors.white : Colors.white70,
                          ),
                    label: Text(
                      value.savingSignature ? 'Saving...' : 'Save Signature',
                      style: TextStyle(
                        color: enabled ? Colors.white : Colors.white70,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: enabled
                          ? Theme.of(context).primaryColor
                          : (isDark ? Colors.grey[700] : Colors.grey[400]),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
