/// Binary fields as the app wants them: a base64 string, or `false`.
///
/// Up to Odoo 19 a `read` answers a binary field (`image_1920`, `image_128`,
/// `signature`, …) with its base64 content as a plain string. Odoo 20 answers
/// with an object — `{'content': <base64>, 'size': <bytes>}`, plus `filename`
/// when the field has a real one — and `false` only when it is empty. Every
/// place that drew a picture or a signature checked `is String`, so on 20 the
/// profile photo, every customer and product image and the order signature
/// all silently read as "none". (`toString()` on the object is no better: it
/// yields `{content: iVBOR…, size: 70}`, which fails to decode.)
///
/// [flatten] undoes that at the point a result enters the app, so nothing
/// downstream — including values cached from it — ever sees the object form.
/// It is a no-op on every release before 20, where no such object exists.
///
/// An object whose `content` is empty (the record says it has a file, which
/// the server could not supply) becomes `false`, the same as no picture at all
/// — before 20 an absent binary was never an empty string.
abstract final class OdooBinary {
  /// Whether [value] is the object Odoo 20 reads a binary field as.
  ///
  /// Matched by shape — exactly `content` and `size`, and `filename` when
  /// present — so an unrelated map that happens to carry a `content` key is
  /// left alone. (`web_read` describes a binary by `size` and `checksum`
  /// without its content, and is deliberately not matched.)
  static bool isBinaryObject(Object? value) {
    if (value is! Map) return false;
    if (value['content'] is! String || value['size'] is! num) return false;
    for (final key in value.keys) {
      if (key != 'content' && key != 'size' && key != 'filename') return false;
    }
    return true;
  }

  /// [result] with every binary object replaced by its base64 string.
  ///
  /// Walks lists and maps, replacing in place — a decoded JSON result belongs
  /// to the caller that just received it, and an image is not copied by
  /// handing its string over. Anything that is not a list or a map comes back
  /// unchanged, as does a structure that cannot be modified.
  static dynamic flatten(dynamic result) {
    if (isBinaryObject(result)) return _contentOf(result as Map);
    try {
      _flattenInPlace(result);
    } on UnsupportedError {
      // An unmodifiable collection: leave it as it came.
    } on TypeError {
      // A collection typed too narrowly to hold the string: likewise. (A
      // decoded JSON result is `Map<String, dynamic>`, which holds anything.)
    }
    return result;
  }

  /// The base64 string of a binary object, or `false` when it has none.
  static Object _contentOf(Map binary) {
    final content = binary['content'] as String;
    return content.isEmpty ? false : content;
  }

  static void _flattenInPlace(dynamic node) {
    if (node is List) {
      for (var i = 0; i < node.length; i++) {
        final item = node[i];
        if (isBinaryObject(item)) {
          node[i] = _contentOf(item as Map);
        } else if (item is Map || item is List) {
          _flattenInPlace(item);
        }
      }
    } else if (node is Map) {
      for (final key in node.keys.toList()) {
        final item = node[key];
        if (isBinaryObject(item)) {
          node[key] = _contentOf(item as Map);
        } else if (item is Map || item is List) {
          _flattenInPlace(item);
        }
      }
    }
  }
}
