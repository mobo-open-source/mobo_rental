import '../services/odoo_session_manager.dart';
import 'odoo_compat.dart';

/// One row of a grouped read: the value the records share, how many there
/// are, and the domain that selects exactly them.
///
/// The same shape on every release, whichever method produced it — see
/// [OdooCalls.readGroups].
class OdooGroup {
  const OdooGroup({
    required this.value,
    required this.count,
    required this.domain,
    required this.raw,
  });

  /// What the records share, as Odoo reports it: `false` for "none", a plain
  /// value for a selection or scalar, `[id, display_name]` for a many2one.
  final dynamic value;

  /// How many records are in the group.
  final int count;

  /// The complete domain for the group — the caller's own domain *and* the
  /// leaves that pick this group — ready to hand to `search_read`.
  final List<dynamic> domain;

  /// The row as the server sent it, for a caller that needs more of it.
  final Map<String, dynamic> raw;
}

/// Calls whose signature changed between Odoo releases, behind one interface.
///
/// Each prefers the method the connected release is meant to be called with and
/// retries the other way if the server says it does not have it. That second
/// step is what makes a session stored before a server upgrade — which still
/// carries the old version string — keep working instead of failing until the
/// next login.
class OdooCalls {
  OdooCalls._();

  /// Groups [model]'s records matching [domain] by [groupBy], and counts each
  /// group.
  ///
  /// Odoo 19 introduced `formatted_read_group` for clients, and 20 repurposed
  /// the name `read_group` for an internal tuple-returning method, so the old
  /// `read_group(fields=…, groupby=…)` call every earlier release answered now
  /// fails with "unexpected keyword argument". The two also disagree on what
  /// they return (`<field>_count` / `__domain` against `__count` /
  /// `__extra_domain`, the latter holding only the group's own leaves); this
  /// folds both into [OdooGroup].
  ///
  /// [largestFirst] orders the groups by size, largest first, and [limit] caps
  /// how many come back — together, "the top N".
  static Future<List<OdooGroup>> readGroups({
    required String model,
    required List<dynamic> domain,
    required String groupBy,
    bool largestFirst = false,
    int? limit,
  }) async {
    final compat = await OdooCompat.current();

    if (compat.usesFormattedReadGroup) {
      try {
        return await _formatted(model, domain, groupBy, largestFirst, limit);
      } catch (e) {
        if (!_methodMissing(e, 'formatted_read_group')) rethrow;
      }
      return _legacy(model, domain, groupBy, largestFirst, limit);
    }

    try {
      return await _legacy(model, domain, groupBy, largestFirst, limit);
    } catch (e) {
      // A 20 server behind a stored 19-or-older version string.
      if (!_rejectedKeyword(e)) rethrow;
    }
    return _formatted(model, domain, groupBy, largestFirst, limit);
  }

  static Future<List<OdooGroup>> _formatted(
    String model,
    List<dynamic> domain,
    String groupBy,
    bool largestFirst,
    int? limit,
  ) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': model,
      'method': 'formatted_read_group',
      'args': [domain],
      'kwargs': {
        'groupby': [groupBy],
        'aggregates': ['__count'],
        if (largestFirst) 'order': '__count desc',
        if (limit != null) 'limit': limit,
      },
    });

    return [
      for (final row in _rows(result))
        OdooGroup(
          value: row[groupBy],
          count: _asInt(row['__count']),
          // Only the group's own leaves come back, so the caller's domain is
          // prepended: concatenated domain lists are AND-ed.
          domain: [...domain, ...(row['__extra_domain'] as List? ?? const [])],
          raw: row,
        ),
    ];
  }

  static Future<List<OdooGroup>> _legacy(
    String model,
    List<dynamic> domain,
    String groupBy,
    bool largestFirst,
    int? limit,
  ) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': model,
      'method': 'read_group',
      'args': [domain],
      'kwargs': {
        'fields': [groupBy],
        'groupby': [groupBy],
        'lazy': true,
        if (largestFirst) 'orderby': '${groupBy}_count desc',
        if (limit != null) 'limit': limit,
      },
    });

    return [
      for (final row in _rows(result))
        OdooGroup(
          value: row[groupBy],
          count: _asInt(row['${groupBy}_count'] ?? row['__count']),
          // `__domain` already carries the caller's domain. Without it the
          // group's own leaf is rebuilt from its value — `[id, name]` for a
          // many2one, where the leaf compares the id.
          domain:
              (row['__domain'] as List?)?.cast<dynamic>() ??
              [...domain, [groupBy, '=', _leafValue(row[groupBy])]],
          raw: row,
        ),
    ];
  }

  /// Whether the current user may perform [operation] (`create`, `read`,
  /// `write` or `unlink`) on [model] at all.
  ///
  /// `check_access_rights` was deprecated in Odoo 18 and removed in 20, where
  /// `has_access` is the only way to ask. 17 and earlier have no `has_access`.
  static Future<bool> canAccess(String model, String operation) async {
    final compat = await OdooCompat.current();

    if (compat.hasHasAccess) {
      try {
        return await _hasAccess(model, operation);
      } catch (e) {
        if (!_methodMissing(e, 'has_access')) rethrow;
      }
      return _checkAccessRights(model, operation);
    }

    try {
      return await _checkAccessRights(model, operation);
    } catch (e) {
      if (!_methodMissing(e, 'check_access_rights')) rethrow;
    }
    return _hasAccess(model, operation);
  }

  static Future<bool> _hasAccess(String model, String operation) async {
    // An empty id list: `has_access` is a record method, and asking it of no
    // records is how the web client asks "on the model in general".
    final result = await OdooSessionManager.callKwWithCompany({
      'model': model,
      'method': 'has_access',
      'args': [
        <int>[],
        operation,
      ],
      'kwargs': const {},
    });
    return result == true;
  }

  static Future<bool> _checkAccessRights(String model, String operation) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': model,
      'method': 'check_access_rights',
      'args': [operation],
      'kwargs': {'raise_exception': false},
    });
    return result == true;
  }

  // ---------------------------------------------------------------- helpers

  static Iterable<Map<String, dynamic>> _rows(dynamic result) sync* {
    if (result is! List) return;
    for (final row in result) {
      if (row is Map) yield Map<String, dynamic>.from(row);
    }
  }

  static int _asInt(dynamic v) => v is num ? v.toInt() : 0;

  /// The value a `[field, '=', value]` leaf compares for a group's value.
  static dynamic _leafValue(dynamic groupValue) {
    if (groupValue == null || groupValue == false) return false;
    if (groupValue is List && groupValue.isNotEmpty) return groupValue.first;
    return groupValue;
  }

  /// Odoo answers "The method 'model.name' does not exist" for an unknown RPC
  /// method.
  static bool _methodMissing(Object error, String method) {
    final text = error.toString();
    return text.contains(method) && text.contains('does not exist');
  }

  /// The error Python raises when a call names a keyword the method lacks.
  static bool _rejectedKeyword(Object error) =>
      error.toString().contains('unexpected keyword argument');
}
