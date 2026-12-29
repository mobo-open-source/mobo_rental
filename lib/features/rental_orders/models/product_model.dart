import 'dart:convert';
import 'dart:typed_data';

/// A product as the order form lists it.
class ProductModel {
  final int id;
  final String name;
  final String displayPrice;

  /// Odoo's internal reference, shown as the SKU. Empty when the product has
  /// none — Odoo sends `false` rather than null for an unset char field.
  final String sku;
  final double qty;
  final int variantCount;

  /// Base64 `image_128`, or null when the product has no picture.
  ///
  /// 128px rather than the full `image_1920`: this is drawn at about 34px in
  /// the picker, and sending the original of every product in a search result
  /// is a lot of bytes for a thumbnail.
  final String? image128;

  Uint8List? _cachedImageBytes;

  ProductModel({
    required this.id,
    required this.name,
    required this.displayPrice,
    this.sku = '',
    required this.qty,
    required this.variantCount,
    this.image128,
  });

  /// The decoded image, or null when there is none or it is not usable.
  ///
  /// Decoding is cached: this is read on every rebuild of a list row, and
  /// base64-decoding per frame would show.
  Uint8List? get imageBytes {
    if (_cachedImageBytes != null) return _cachedImageBytes;
    final raw = image128;
    if (raw == null || raw.isEmpty) return null;

    try {
      var data = raw.trim();
      // A data URI arrives with its prefix attached.
      if (data.contains(',')) data = data.split(',').last.trim();

      final padding = data.length % 4;
      if (padding != 0) {
        data = data.padRight(data.length + (4 - padding), '=');
      }

      final bytes = base64Decode(data);
      if (bytes.length < 4) return null;

      // Odoo occasionally returns a placeholder that is not an image; check
      // the magic number rather than trusting the field.
      final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8;
      final isPng =
          bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47;
      if (!isJpeg && !isPng) return null;

      _cachedImageBytes = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  factory ProductModel.fromJson(Map<String, dynamic> json) {
    return ProductModel(
      id: json['id'] as int,
      name: json['name'] as String,
      displayPrice: json['display_price'] as String,
      sku: (json['default_code'] is String)
          ? json['default_code'] as String
          : '',
      qty: (json['qty_available'] as num?)?.toDouble() ?? 0.0,
      variantCount: json['product_variant_count'] as int? ?? 0,
      image128: (json['image_128'] is String)
          ? json['image_128'] as String
          : null,
    );
  }
}
