import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:mobo_rental/shared/refresh/mobo_refresh.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/features/products/model/rental_periodicity.dart';
import 'package:mobo_rental/Core/utils/data_loss_warning.dart';
import 'package:mobo_rental/shared/widgets/forms/form_validation.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_bottom_action_bar.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_submit_button.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_text_field.dart';
import 'package:mobo_rental/shared/widgets/toggles/mobo_checkbox.dart';
import 'package:mobo_rental/shared/widgets/snackbars/custom_snackbar.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/products/widgets/custom_drop_down.dart'
    as simple;
import 'package:mobo_rental/Core/services/review_service.dart';
import 'package:mobo_rental/features/products/widgets/custom_text_feild.dart'
    as simple;
import 'package:mobo_rental/Core/utils/constants/theme/app_theme.dart';
import 'package:mobo_rental/Core/utils/dashbord_clear_helper.dart';
import 'package:mobo_rental/shared/design/mobo_tokens.dart';
import 'package:provider/provider.dart';
import 'package:shimmer/shimmer.dart';
import 'package:hugeicons/hugeicons.dart';

class ProductEditScreen extends StatefulWidget {
  final Map<String, dynamic>? product;
  final bool isEditing;
  final bool isTest;

  const ProductEditScreen({
    Key? key,
    this.product,
    this.isEditing = false,
    this.isTest = false,
  }) : super(key: key);

  @override
  State<ProductEditScreen> createState() => _ProductEditScreenState();
}

// Updated class to store specific recurrence ID
class _RentalPricingRule {
  TextEditingController priceController;
  String? recurrenceId; // Changed from String unit to String? recurrenceId
  int? id; // Pricing Rule ID (if editing)

  _RentalPricingRule({required double price, this.recurrenceId, this.id})
    : priceController = TextEditingController(text: price.toString());

  void dispose() {
    priceController.dispose();
  }
}

class _ProductEditScreenState extends State<ProductEditScreen>
    with DataLossWarningMixin {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _nameController;
  late TextEditingController _defaultCodeController;
  late TextEditingController _barcodeController;
  late TextEditingController _listPriceController;
  late TextEditingController _standardPriceController;
  late TextEditingController _weightController;
  late TextEditingController _volumeController;
  late TextEditingController _descriptionController;

  // New: List to hold multiple rental rules
  List<_RentalPricingRule> _rentalRules = [];

  List<Map<String, String>> _categoryOptions = [];
  List<Map<String, String>> _taxOptions = [];
  List<Map<String, String>> _uomOptions = [];
  List<Map<String, String>> _currencyOptions = [];

  // New: Dynamic Recurrence Options
  List<Map<String, String>> _rentalRecurrenceOptions = [];
  bool _dropdownsLoading = true;
  bool _recurrencesLoading = true; // New loading state

  String? _selectedCategory;
  String? _selectedTax;
  String? _selectedUOM;
  String? _selectedCurrency;
  bool _isActive = true;
  bool _canBeSold = true;
  bool _canBePurchased = true;
  bool _canBeRented = true;

  // Odoo 20 rents by periodicity — one period, one price, a pickup and a return
  // time — instead of by the list of pricing rules above. Decided once, from
  // what the server reported when the product list loaded.
  final bool _usesPeriodicity = OdooCompat.cached.usesRentPeriodicity;
  RentalPeriodicity _periodicity = RentalPeriodicity.defaultForNewProduct;
  double _pickupTime = RentalPeriodicity.defaultForNewProduct.defaultPickupTime;
  double _returnTime = RentalPeriodicity.defaultForNewProduct.defaultReturnTime;
  final TextEditingController _pickupTimeController = TextEditingController();
  final TextEditingController _returnTimeController = TextEditingController();

  bool _isLoading = false;
  bool _isEditMode = false;
  String? _imageBase64;
  File? _pickedImageFile;
  String? _pickedImageBase64;
  final ImagePickerPlatform _picker = ImagePickerPlatform.instance;

  bool get _isNameFilled => _nameController.text.trim().isNotEmpty;

  // What the form held when it opened, kept in three parts because three
  // different things fill it in, at different times. Taking one snapshot up
  // front would count the options and rental rules arriving from Odoo as
  // edits, and the button would be live before the user touched anything.
  //  * fields and switches — known as soon as the screen is built;
  //  * dropdown selections — set when the options have loaded, behind the
  //    loading shimmer, so the user cannot have changed them yet;
  //  * pricing rules — set when they have loaded.
  List<Object?> _baseFields = const [];
  List<Object?> _baseSelections = const [];
  List<Object?> _baseRules = const [];

  List<Object?> _fieldValues() => [
    _nameController.text.trim(),
    _defaultCodeController.text.trim(),
    _barcodeController.text.trim(),
    _descriptionController.text.trim(),
    _listPriceController.text.trim(),
    _standardPriceController.text.trim(),
    _weightController.text.trim(),
    _volumeController.text.trim(),
    _isActive,
    _canBeSold,
    _canBePurchased,
    _canBeRented,
    _periodicity,
    _pickupTime,
    _returnTime,
  ];

  List<Object?> _selectionValues() => [
    _selectedCategory,
    _selectedTax,
    _selectedUOM,
    _selectedCurrency,
  ];

  List<Object?> _ruleValues() => [
    for (final rule in _rentalRules)
      '${rule.id}|${rule.priceController.text.trim()}|${rule.recurrenceId}',
  ];

  bool get _hasEdits =>
      _pickedImageFile != null ||
      _pickedImageBase64 != null ||
      !listEquals(_fieldValues(), _baseFields) ||
      !listEquals(_selectionValues(), _baseSelections) ||
      !listEquals(_ruleValues(), _baseRules);

  /// A new product needs its name. An existing one needs that and a change:
  /// saving an untouched form would only write back what is already there.
  bool get _canSubmit => _isNameFilled && (!_isEditMode || _hasEdits);

  void _onFieldEdited() {
    if (mounted) setState(() {});
  }

  /// Set once the product has been written, so the pop that follows a save is
  /// never mistaken for walking away from unsaved work.
  bool _saved = false;

  /// Going back from here asks first when the form differs from how it opened
  /// — a new product with anything entered, or an existing one with anything
  /// changed. Not while the options are still loading: nothing has been shown
  /// to change yet, and the selections have no baseline until they arrive.
  @override
  bool get hasUnsavedData =>
      !widget.isTest && !_saved && !_dropdownsLoading && _hasEdits;

  @override
  void initState() {
    super.initState();
    if (widget.isTest) {
    } else {
      _isEditMode = widget.product != null;
      final p = widget.product;
      String clean(String? v) => (v == null || v == 'false') ? '' : v;

      _nameController = TextEditingController(
        text: clean(p?['name']?.toString()),
      );
      _defaultCodeController = TextEditingController(
        text: clean(p?['default_code']?.toString()),
      );
      _barcodeController = TextEditingController(
        text: clean(p?['barcode']?.toString()),
      );
      _descriptionController = TextEditingController(
        text: clean(p?['description_sale']?.toString()),
      );
      _listPriceController = TextEditingController(
        text: p?['list_price']?.toString() ?? '',
      );
      _standardPriceController = TextEditingController(
        text: p?['standard_price']?.toString() ?? '',
      );
      _weightController = TextEditingController(
        text: p?['weight']?.toString() ?? '',
      );
      _volumeController = TextEditingController(
        text: p?['volume']?.toString() ?? '',
      );

      _isActive = p?['active'] ?? true;
      _canBeSold = p?['sale_ok'] ?? true;
      _canBePurchased = p?['purchase_ok'] ?? true;

      if (_usesPeriodicity) {
        _initPeriodicRental(p);
        // Nothing to load: there are no pricing rules or recurrences on this
        // release, the price is the list price.
        _recurrencesLoading = false;
        if (p != null) _adoptProductImage(p);
      } else {
        _canBeRented = p?['rent_ok'] ?? true;

        // Load Recurrences first, then pricing if editing
        _fetchRentalRecurrences().then((_) {
          if (widget.product != null) {
            _adoptProductImage(p!);
            _fetchTemplateAndPricing(p['id']);
          } else {
            if (_canBeRented) {
              _addRentalRule();
            }
            // The rule a new product starts with is how it opened, not an edit.
            _baseRules = _ruleValues();
          }
        });
      }

      _baseFields = _fieldValues();

      _fetchDropdowns();
      Listenable.merge([
        _nameController,
        _defaultCodeController,
        _barcodeController,
        _listPriceController,
        _standardPriceController,
        _weightController,
        _volumeController,
        _descriptionController,
      ]).addListener(_onFieldEdited);
    }
  }

  void _adoptProductImage(Map<String, dynamic> p) {
    _imageBase64 =
        p['image_128']?.toString() ??
        p['image_256']?.toString() ??
        p['image_512']?.toString() ??
        p['image_1024']?.toString() ??
        p['image']?.toString();
  }

  /// Reads the rental fields of an Odoo 20 product — or sets a new product up
  /// the way Odoo's own "new rental product" action does.
  void _initPeriodicRental(Map<String, dynamic>? p) {
    final existing = RentalPeriodicity.fromOdoo(p?['rent_periodicity']);

    // A new product starts out rented, as it always has here; an existing one
    // is rented exactly when it has a periodicity.
    _canBeRented = p == null ? true : existing != null;
    _periodicity = existing ?? RentalPeriodicity.defaultForNewProduct;
    _pickupTime =
        (p?['pickup_time'] as num?)?.toDouble() ??
        _periodicity.defaultPickupTime;
    _returnTime =
        (p?['return_time'] as num?)?.toDouble() ??
        _periodicity.defaultReturnTime;
    _syncTimeControllers();
  }

  void _syncTimeControllers() {
    _pickupTimeController.text = RentalTimeOfDay.format(_pickupTime);
    _returnTimeController.text = RentalTimeOfDay.format(_returnTime);
  }

  /// Applies Odoo's `_onchange_rent_periodicity`, so changing the period here
  /// leaves the same pickup and return times the web form would.
  void _setPeriodicity(RentalPeriodicity periodicity) {
    setState(() {
      _periodicity = periodicity;
      final adjusted = periodicity.adjustTimes(_pickupTime, _returnTime);
      _pickupTime = adjusted.$1;
      _returnTime = adjusted.$2;
      _syncTimeControllers();
    });
  }

  Future<void> _pickTime({required bool pickup}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: RentalTimeOfDay.toTimeOfDay(
        pickup ? _pickupTime : _returnTime,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final hours = RentalTimeOfDay.fromTimeOfDay(picked);
      if (pickup) {
        _pickupTime = hours;
      } else {
        _returnTime = hours;
      }
      _syncTimeControllers();
    });
  }

  Future<void> _fetchTemplateAndPricing(int productVariantId) async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'product.product',
        'method': 'read',
        'args': [
          [productVariantId],
          ['product_tmpl_id'],
        ],
      });

      if (result == null || result.isEmpty) return;

      final templateId = result[0]['product_tmpl_id'][0];

      await _fetchRentalPricingByTemplate(templateId);
    } catch (e) {}
  }

  Future<void> _fetchRentalPricingByTemplate(int templateId) async {
    try {
      _rentalRules.clear();

      final pricing = await OdooSessionManager.callKwWithCompany({
        'model': 'product.pricing',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['product_template_id', '=', templateId],
          ],
          'fields': ['price', 'recurrence_id', 'id'],
        },
      });

      if (pricing != null && pricing is List) {
        for (final rule in pricing) {
          final recurrence = rule['recurrence_id'];
          String? recurrenceId;

          if (recurrence is List && recurrence.isNotEmpty) {
            recurrenceId = recurrence[0].toString();
          }

          if (recurrenceId != null) {
            _rentalRules.add(
              _trackedRule(
                price: (rule['price'] as num).toDouble(),
                recurrenceId: recurrenceId,
                id: rule['id'],
              ),
            );
          }
        }
      }

      if (_rentalRules.isEmpty && _canBeRented) {
        _addRentalRule();
      }

      // The loader replaces the whole list, so this is the moment the rules
      // are what the product has: from here on a difference is the user's.
      // (Measured here, not when the screen opened, so a rule added while they
      // were still loading cannot be mistaken for one that was always there.)
      _baseRules = _ruleValues();
      if (mounted) setState(() {});
    } catch (e) {
      _baseRules = _ruleValues();
    }
  }

  // Fetch dynamic rental durations from sale.temporal.recurrence
  Future<void> _fetchRentalRecurrences() async {
    setState(() {
      _recurrencesLoading = true;
    });

    try {
      final recurrences = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.temporal.recurrence',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'fields': ['id', 'display_name', 'duration', 'unit'],
          'order': 'duration asc, unit asc', // Sort nicely
        },
      });

      if (recurrences != null && recurrences is List) {
        _rentalRecurrenceOptions = recurrences.map<Map<String, String>>((r) {
          return {
            'value': r['id'].toString(),
            'label': r['display_name'].toString(),
          };
        }).toList();
      }
    } catch (e) {
    } finally {
      if (mounted) {
        setState(() {
          _recurrencesLoading = false;
        });
      }
    }
  }

  /// A pricing rule whose price field also wakes the save button.
  _RentalPricingRule _trackedRule({
    required double price,
    String? recurrenceId,
    int? id,
  }) {
    final rule = _RentalPricingRule(
      price: price,
      recurrenceId: recurrenceId,
      id: id,
    );
    rule.priceController.addListener(_onFieldEdited);
    return rule;
  }

  void _addRentalRule() {
    setState(() {
      // Default to the first available option if exists
      String? defaultRecurrenceId;
      if (_rentalRecurrenceOptions.isNotEmpty) {
        defaultRecurrenceId = _rentalRecurrenceOptions.first['value'];
      }
      _rentalRules.add(
        _trackedRule(price: 0.0, recurrenceId: defaultRecurrenceId),
      );
    });
  }

  void _removeRentalRule(int index) {
    setState(() {
      _rentalRules[index].dispose();
      _rentalRules.removeAt(index);
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _defaultCodeController.dispose();
    _barcodeController.dispose();
    _listPriceController.dispose();
    _standardPriceController.dispose();
    _weightController.dispose();
    _volumeController.dispose();
    _descriptionController.dispose();
    _pickupTimeController.dispose();
    _returnTimeController.dispose();
    for (var rule in _rentalRules) {
      rule.dispose();
    }
    super.dispose();
  }

  Future<void> _fetchDropdowns() async {
    setState(() {
      _dropdownsLoading = true;
    });

    try {
      final categories = await OdooSessionManager.callKwWithCompany({
        'model': 'product.category',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'fields': ['name'],
          'order': 'name asc',
        },
      });
      _categoryOptions = categories
          .map<Map<String, String>>(
            (c) => {'value': c['id'].toString(), 'label': c['name'].toString()},
          )
          .toList();

      final taxes = await OdooSessionManager.callKwWithCompany({
        'model': 'account.tax',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'fields': ['name'],
          'order': 'name asc',
        },
      });
      _taxOptions = taxes
          .map<Map<String, String>>(
            (t) => {'value': t['id'].toString(), 'label': t['name'].toString()},
          )
          .toList();

      final uoms = await OdooSessionManager.callKwWithCompany({
        'model': 'uom.uom',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'fields': ['name'],
          'order': 'name asc',
        },
      });
      _uomOptions = uoms
          .map<Map<String, String>>(
            (u) => {'value': u['id'].toString(), 'label': u['name'].toString()},
          )
          .toList();

      final currencies = await OdooSessionManager.callKwWithCompany({
        'model': 'res.currency',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'fields': ['name'],
          'order': 'name asc',
        },
      });
      _currencyOptions = currencies
          .map<Map<String, String>>(
            (c) => {'value': c['id'].toString(), 'label': c['name'].toString()},
          )
          .toList();

      final p = widget.product;
      if (p != null) {
        if (p['categ_id'] != null) {
          if (p['categ_id'] is List && p['categ_id'].length > 0) {
            _selectedCategory = p['categ_id'][0].toString();
          } else if (p['categ_id'] is int) {
            _selectedCategory = p['categ_id'].toString();
          }
        }

        if (p['taxes_id'] != null &&
            p['taxes_id'] is List &&
            (p['taxes_id'] as List).isNotEmpty) {
          _selectedTax = p['taxes_id'][0].toString();
        }

        if (p['uom_id'] != null) {
          if (p['uom_id'] is List && p['uom_id'].length > 0) {
            _selectedUOM = p['uom_id'][0].toString();
          } else if (p['uom_id'] is int) {
            _selectedUOM = p['uom_id'].toString();
          }
        }

        if (p['currency_id'] != null) {
          if (p['currency_id'] is List && p['currency_id'].length > 0) {
            _selectedCurrency = p['currency_id'][0].toString();
          } else if (p['currency_id'] is int) {
            _selectedCurrency = p['currency_id'].toString();
          }
        }
      }

      setState(() {
        _dropdownsLoading = false;
        _baseSelections = _selectionValues();
      });
    } catch (e) {
      setState(() {
        _dropdownsLoading = false;
        _baseSelections = _selectionValues();
      });
      if (mounted) {
        CustomSnackbar.showError(
          context,
          'Failed to load options: ${e.toString()}',
        );
      }
    }
  }

  Future<void> _pickImageFromSource(ImageSource source) async {
    final picked = await _picker.getImageFromSource(
      source: source,
      options: const ImagePickerOptions(imageQuality: 80, maxWidth: 600),
    );
    if (picked != null) {
      setState(() {
        _pickedImageFile = File(picked.path);
      });
      final bytes = await picked.readAsBytes();
      setState(() {
        _pickedImageBase64 = base64Encode(bytes);
      });
    }
  }

  void _showImageSourceActionSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      builder: (context) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: isDark ? Colors.grey[700] : Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            InkWell(
              onTap: () {
                Navigator.pop(context);
                _pickImageFromSource(ImageSource.camera);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.camera_alt,
                      size: 20,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                    const SizedBox(width: 16),
                    const Text('Take Photo', style: TextStyle(fontSize: 16)),
                  ],
                ),
              ),
            ),
            Divider(
              height: 1,
              thickness: 1,
              color: isDark ? Colors.grey[800] : Colors.grey[200],
            ),
            InkWell(
              onTap: () {
                Navigator.pop(context);
                _pickImageFromSource(ImageSource.gallery);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.photo_library,
                      size: 20,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                    const SizedBox(width: 16),
                    const Text(
                      'Choose from Gallery',
                      style: TextStyle(fontSize: 16),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = AppTheme.primaryColor;

    if (_dropdownsLoading) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            _isEditMode ? 'Edit Product' : 'Create Product',
            // Same as the rental order screens' title (CustomAppBar).
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black,
            ),
          ),
          backgroundColor: isDark ? Colors.grey[900] : Colors.white,
          foregroundColor: isDark ? Colors.white : primaryColor,
          elevation: 0,
          leading: IconButton(
            onPressed: () => Navigator.pop(context),
            icon: HugeIcon(
              icon: HugeIcons.strokeRoundedArrowLeft01,
              color: isDark ? Colors.white : Colors.black,
            ),
          ),
        ),
        backgroundColor: isDark ? Colors.grey[900] : Colors.white,
        body: _buildShimmerLoading(isDark),
      );
    }

    Widget photoWidget;
    if (_pickedImageFile != null) {
      photoWidget = CircleAvatar(
        radius: 48,
        backgroundColor: isDark
            ? Colors.grey.shade200
            : primaryColor.withOpacity(.1),
        backgroundImage: FileImage(_pickedImageFile!),
      );
    } else if (_imageBase64 != null && _imageBase64!.isNotEmpty) {
      try {
        final base64String = _imageBase64!.contains(',')
            ? _imageBase64!.split(',').last
            : _imageBase64!;
        final bytes = base64Decode(base64String);
        photoWidget = CircleAvatar(
          radius: 48,
          backgroundColor: isDark
              ? Colors.grey.shade200
              : primaryColor.withOpacity(.1),
          backgroundImage: MemoryImage(bytes),
        );
      } catch (e) {
        photoWidget = CircleAvatar(
          radius: 48,
          backgroundColor: isDark
              ? Colors.grey.shade200
              : primaryColor.withOpacity(.1),
          child: Icon(
            Icons.image,
            size: 48,
            color: isDark ? Colors.grey.shade800 : primaryColor,
          ),
        );
      }
    } else {
      photoWidget = CircleAvatar(
        radius: 48,
        backgroundColor: isDark
            ? Colors.grey.shade200
            : primaryColor.withOpacity(.1),
        child: Icon(
          Icons.image,
          size: 48,
          color: isDark ? Colors.grey.shade800 : primaryColor,
        ),
      );
    }

    return PopScope(
      canPop: !hasUnsavedData,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        final shouldPop = await handleWillPop();
        if (shouldPop && mounted) {
          Navigator.of(context).pop();
        }
      },
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              _isEditMode ? 'Edit Product' : 'Create Product',
              // Same as the rental order screens' title (CustomAppBar).
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : Colors.black,
              ),
            ),
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            surfaceTintColor: Colors.transparent,
            foregroundColor: isDark ? Colors.white : primaryColor,
            elevation: 0,
            leading: IconButton(
              onPressed: () => handleNavigation(() => Navigator.pop(context)),
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedArrowLeft01,
                color: isDark ? Colors.white : Colors.black,
              ),
            ),
          ),
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: AbsorbPointer(
            // Blocked while the save runs, in place of the dialog that used to
            // cover the form.
            absorbing: _isLoading,
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                // Small bottom inset: the pinned save bar already supplies the
                // breathing room below the last card.
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          photoWidget,
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: InkWell(
                              onTap: _isLoading
                                  ? null
                                  : _showImageSourceActionSheet,
                              borderRadius: BorderRadius.circular(20),
                              // The events app's avatar badge: 28px, white
                              // ring, soft shadow, stroke camera.
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: isDark ? Colors.grey : primaryColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.15,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: const HugeIcon(
                                  icon: HugeIcons.strokeRoundedCamera02,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Fields sit on a card, like the rental order form.
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.grey[900] : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: isDark ? const [] : MoboShadows.faded,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          simple.CustomTextField(
                            controller: _nameController,
                            labelText: 'Product Name',
                            isRequired: true,
                            hintText: 'Enter product name',
                            isDark: isDark,
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Product name is required';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          simple.CustomTextField(
                            controller: _defaultCodeController,
                            labelText: 'SKU/Default Code',
                            hintText: 'Enter SKU',
                            isDark: isDark,
                          ),
                          const SizedBox(height: 12),
                          simple.CustomTextField(
                            controller: _barcodeController,
                            labelText: 'Barcode',
                            hintText: 'Enter barcode',
                            isDark: isDark,
                            // Not an IconButton: Material enforces a 40-48px
                            // tap target on those, which stretched this box.
                            suffixIcon: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {},
                              child: Icon(
                                Icons.qr_code_scanner,
                                size: 22,
                                color: isDark ? Colors.white70 : Colors.black87,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          simple.CustomDropdownField(
                            value:
                                _categoryOptions.any(
                                  (m) => m['value'] == _selectedCategory,
                                )
                                ? _selectedCategory
                                : null,
                            labelText: 'Category',
                            hintText: 'Select a product category',
                            isDark: isDark,
                            items: _categoryOptions
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m['value'],
                                    child: Text(m['label']!),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _selectedCategory = v),
                          ),
                          const SizedBox(height: 12),
                          simple.CustomTextField(
                            controller: _listPriceController,
                            // On Odoo 20 the list price *is* the rental price: the amount
                            // charged for each period, which the order multiplies by the
                            // number of periods it spans.
                            labelText: _usesPeriodicity && _canBeRented
                                ? 'Price per ${_periodicity.singular}'
                                : 'List Price',
                            hintText: _usesPeriodicity && _canBeRented
                                ? 'Enter the price of one ${_periodicity.singular.toLowerCase()}'
                                : 'Enter selling price',
                            isDark: isDark,
                            keyboardType: TextInputType.number,
                            validator: (v) {
                              if (v != null && v.trim().isNotEmpty) {
                                if (double.tryParse(v.trim()) == null) {
                                  return 'Enter a valid number';
                                }
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          simple.CustomTextField(
                            controller: _standardPriceController,
                            labelText: 'Cost Price',
                            hintText: 'Enter cost price',
                            isDark: isDark,
                            keyboardType: TextInputType.number,
                            validator: (v) {
                              if (v != null && v.trim().isNotEmpty) {
                                if (double.tryParse(v.trim()) == null) {
                                  return 'Enter a valid number';
                                }
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          simple.CustomDropdownField(
                            value:
                                _taxOptions.any(
                                  (m) => m['value'] == _selectedTax,
                                )
                                ? _selectedTax
                                : null,
                            labelText: 'Tax',
                            hintText: 'Select applicable tax',
                            isDark: isDark,
                            items: _taxOptions
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m['value'],
                                    child: Text(m['label']!),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setState(() => _selectedTax = v),
                          ),
                          const SizedBox(height: 12),
                          simple.CustomDropdownField(
                            value:
                                _uomOptions.any(
                                  (m) => m['value'] == _selectedUOM,
                                )
                                ? _selectedUOM
                                : null,
                            labelText: 'Unit of Measure',
                            hintText: 'Select unit',
                            isDark: isDark,
                            items: _uomOptions
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m['value'],
                                    child: Text(m['label']!),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setState(() => _selectedUOM = v),
                          ),
                          const SizedBox(height: 12),
                          simple.CustomDropdownField(
                            value:
                                _currencyOptions.any(
                                  (m) => m['value'] == _selectedCurrency,
                                )
                                ? _selectedCurrency
                                : null,
                            labelText: 'Currency',
                            hintText: 'Select currency',
                            isDark: isDark,
                            items: _currencyOptions
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m['value'],
                                    child: Text(m['label']!),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _selectedCurrency = v),
                          ),
                          const SizedBox(height: 12),
                          simple.CustomTextField(
                            controller: _weightController,
                            labelText: 'Weight',
                            hintText: 'Enter weight in kg',
                            isDark: isDark,
                            keyboardType: TextInputType.number,
                          ),
                          const SizedBox(height: 12),
                          simple.CustomTextField(
                            controller: _volumeController,
                            labelText: 'Volume',
                            hintText: 'Enter volume in cubic meters',
                            isDark: isDark,
                            keyboardType: TextInputType.number,
                          ),
                          const SizedBox(height: 12),
                          simple.CustomTextField(
                            controller: _descriptionController,
                            labelText: 'Description',
                            hintText: 'Enter a product description',
                            isDark: isDark,
                            maxLines: 3,
                          ),
                          const SizedBox(height: 12),

                          // --- TOGGLES SECTION ---
                          Container(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.grey[800]
                                  : Colors.grey[50],
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDark
                                    ? Colors.grey[700]!
                                    : Colors.grey[200]!,
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Column(
                              children: [
                                _buildToggleRow(
                                  "Active",
                                  _isActive,
                                  (v) => setState(() => _isActive = v ?? true),
                                  isDark,
                                  primaryColor,
                                ),
                                _buildToggleRow(
                                  "Can be Sold",
                                  _canBeSold,
                                  (v) => setState(() => _canBeSold = v ?? true),
                                  isDark,
                                  primaryColor,
                                ),
                                _buildToggleRow(
                                  "Can be Purchased",
                                  _canBePurchased,
                                  (v) => setState(
                                    () => _canBePurchased = v ?? true,
                                  ),
                                  isDark,
                                  primaryColor,
                                ),
                                _buildToggleRow(
                                  "Can be Rented",
                                  _canBeRented,
                                  (v) => setState(() {
                                    _canBeRented = v ?? false;
                                    // Ensure at least one rule exists if rented is checked
                                    if (!_usesPeriodicity &&
                                        _canBeRented &&
                                        _rentalRules.isEmpty) {
                                      _addRentalRule();
                                    }
                                  }),
                                  isDark,
                                  primaryColor,
                                ),
                              ],
                            ),
                          ),

                          // --- RENTAL SECTION, Odoo 20: one periodicity and its times ---
                          if (_canBeRented && _usesPeriodicity) ...[
                            const SizedBox(height: 16),
                            _buildPeriodicitySection(isDark, primaryColor),
                          ],

                          // --- RENTAL PRICING SECTION (Multi-Rule), Odoo 19 and earlier ---
                          if (_canBeRented && !_usesPeriodicity) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.grey[800]
                                    : Colors.grey[50],
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.grey[700]!
                                      : Colors.grey[200]!,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          HugeIcon(
                                            icon:
                                                HugeIcons.strokeRoundedClock01,
                                            color: isDark
                                                ? Colors.white70
                                                : Colors.black54,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            "Rental Pricing Rules",
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w600,
                                              color: isDark
                                                  ? Colors.white
                                                  : Colors.black87,
                                            ),
                                          ),
                                        ],
                                      ),
                                      InkWell(
                                        onTap: _addRentalRule,
                                        child: Padding(
                                          padding: const EdgeInsets.all(4.0),
                                          child: Text(
                                            "+ Add Rule",
                                            style: TextStyle(
                                              color: primaryColor,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),

                                  if (_recurrencesLoading)
                                    Padding(
                                      padding: const EdgeInsets.all(8.0),
                                      child: Center(
                                        child: SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      ),
                                    )
                                  else if (_rentalRules.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8.0,
                                      ),
                                      child: Text(
                                        "No pricing rules. Add one to set rental prices.",
                                        style: TextStyle(
                                          color: Colors.orange,
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),
                                    ),

                                  ..._rentalRules.asMap().entries.map((entry) {
                                    int index = entry.key;
                                    _RentalPricingRule rule = entry.value;
                                    return Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 12.0,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            flex: 3,
                                            child: simple.CustomTextField(
                                              controller: rule.priceController,
                                              labelText: 'Price',
                                              hintText: '0.00',
                                              isDark: isDark,
                                              keyboardType:
                                                  TextInputType.number,
                                              validator: (v) {
                                                if (v == null ||
                                                    v.trim().isEmpty) {
                                                  return 'Req';
                                                }
                                                return null;
                                              },
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            flex: 3,
                                            child: simple.CustomDropdownField(
                                              value: rule.recurrenceId,
                                              labelText: 'Duration',
                                              hintText: 'Select Duration',
                                              isDark: isDark,
                                              items: _rentalRecurrenceOptions
                                                  .map(
                                                    (u) => DropdownMenuItem(
                                                      value: u['value'],
                                                      child: Text(u['label']!),
                                                    ),
                                                  )
                                                  .toList(),
                                              onChanged: (v) => setState(
                                                () => rule.recurrenceId = v,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          // A same-size invisible label above the button,
                                          // built from the exact same Text/padding the
                                          // field shell uses for its own label — so the
                                          // delete icon lines up with the input box
                                          // beneath it rather than with the "Price" /
                                          // "Duration" labels above that.
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  bottom: 8,
                                                ),
                                                child: Opacity(
                                                  opacity: 0,
                                                  child: Text(
                                                    ' ',
                                                    style: MoboType.label(
                                                      Colors.black,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              SizedBox(
                                                height:
                                                    MoboSpacing.fieldMinHeight,
                                                width:
                                                    MoboSpacing.minTouchTarget,
                                                child: IconButton(
                                                  padding: EdgeInsets.zero,
                                                  icon: HugeIcon(
                                                    icon: HugeIcons
                                                        .strokeRoundedDelete02,
                                                    color: Colors.red[400],
                                                  ),
                                                  onPressed: () =>
                                                      _removeRentalRule(index),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Pinned, not the last item of the list: on a form this long the
          // button used to be a full scroll away.
          bottomNavigationBar: MoboBottomActionBar(
            child: MoboSubmitButton(
              label: _isEditMode ? 'Save Changes' : 'Create Product',
              loadingLabel: _isEditMode ? 'Saving Product' : 'Creating Product',
              icon: _isEditMode
                  ? HugeIcons.strokeRoundedFloppyDisk
                  : HugeIcons.strokeRoundedPackageAdd,
              isLoading: _isLoading,
              onPressed: _canSubmit ? _saveProduct : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToggleRow(
    String title,
    bool value,
    ValueChanged<bool?> onChanged,
    bool isDark,
    Color primaryColor,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          MoboCheckbox(
            value: value,
            size: 24,
            onChanged: (checked) => onChanged(checked),
          ),
          const SizedBox(width: 12),
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  /// The rental settings of an Odoo 20 product: how it is charged, and — for
  /// everything but an hourly rental — when it is picked up and returned.
  Widget _buildPeriodicitySection(bool isDark, Color primaryColor) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[800] : Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.grey[700]! : Colors.grey[200]!,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HugeIcon(
                icon: HugeIcons.strokeRoundedClock01,
                color: isDark ? Colors.white70 : Colors.black54,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                'Rental',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          simple.CustomDropdownField(
            value: _periodicity.value,
            labelText: 'Periodicity',
            hintText: 'Select how this product is rented',
            isDark: isDark,
            isRequired: true,
            items: [
              for (final periodicity in RentalPeriodicity.values)
                DropdownMenuItem(
                  value: periodicity.value,
                  child: Text(periodicity.plural),
                ),
            ],
            onChanged: (v) {
              final next = RentalPeriodicity.fromOdoo(v);
              if (next != null) _setPeriodicity(next);
            },
          ),
          if (_periodicity.usesPickupAndReturnTimes) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: MoboTextField(
                    controller: _pickupTimeController,
                    label: 'Pickup',
                    readOnly: true,
                    onTap: () => _pickTime(pickup: true),
                    suffixIcon: const Icon(Icons.schedule, size: 18),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MoboTextField(
                    controller: _returnTimeController,
                    label: 'Return',
                    readOnly: true,
                    onTap: () => _pickTime(pickup: false),
                    suffixIcon: const Icon(Icons.schedule, size: 18),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'The price above is charged for each '
            '${_periodicity.singular.toLowerCase()} of a rental.',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.white60 : Colors.black54,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShimmerLoading(bool isDark) {
    final shimmerBase = isDark ? Colors.grey[800]! : Colors.grey[300]!;
    final shimmerHighlight = isDark ? Colors.grey[700]! : Colors.grey[100]!;

    return Shimmer.fromColors(
      baseColor: shimmerBase,
      highlightColor: shimmerHighlight,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: List.generate(
          10,
          (index) => Container(
            height: 44,
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: isDark ? Colors.grey[850] : Colors.grey[50],
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _saveProduct() async {
    if (!validateAndReveal(_formKey)) return;

    // Odoo refuses these combinations with a database error; saying so here
    // keeps the explanation beside the fields that caused it.
    if (_usesPeriodicity && _canBeRented) {
      final problem = _periodicity.validateTimes(_pickupTime, _returnTime);
      if (problem != null) {
        CustomSnackbar.showError(context, problem);
        return;
      }
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final Map<String, dynamic> productData = {
        'name': _nameController.text,
        'default_code': _defaultCodeController.text.isEmpty
            ? false
            : _defaultCodeController.text,
        'barcode': _barcodeController.text.isEmpty
            ? false
            : _barcodeController.text,
        'list_price': double.tryParse(_listPriceController.text) ?? 0.0,
        'standard_price': double.tryParse(_standardPriceController.text) ?? 0.0,
        'weight': double.tryParse(_weightController.text) ?? 0.0,
        'volume': double.tryParse(_volumeController.text) ?? 0.0,
        'description_sale': _descriptionController.text.isEmpty
            ? false
            : _descriptionController.text,
        'active': _isActive,
        'sale_ok': _canBeSold,
        'purchase_ok': _canBePurchased,
        if (_usesPeriodicity)
          // Odoo 20 has no `rent_ok`: a product is rented exactly when it has
          // a periodicity, and `false` is how that is taken away.
          'rent_periodicity': _canBeRented ? _periodicity.value : false
        else
          'rent_ok': _canBeRented,
      };
      if (_pickedImageBase64 != null) {
        productData['image_1920'] = _pickedImageBase64;
      }

      if (_selectedCategory != null) {
        final categoryId = int.tryParse(_selectedCategory!);
        if (categoryId != null) {
          productData['categ_id'] = categoryId;
        }
      }
      if (_selectedTax != null) {
        final taxId = int.tryParse(_selectedTax!);
        if (taxId != null) {
          productData['taxes_id'] = [
            [
              6,
              0,
              [taxId],
            ],
          ];
        }
      }
      if (_selectedUOM != null) {
        final uomId = int.tryParse(_selectedUOM!);
        if (uomId != null) {
          productData['uom_id'] = uomId;
        }
      }
      if (_selectedCurrency != null) {
        final currencyId = int.tryParse(_selectedCurrency!);
        if (currencyId != null) {
          productData['currency_id'] = currencyId;
        }
      }

      if (_canBeRented && _usesPeriodicity) {
        if (_periodicity.usesPickupAndReturnTimes) {
          productData['pickup_time'] = _pickupTime;
          productData['return_time'] = _returnTime;
        }
      } else if (_canBeRented) {
        List<List<dynamic>> pricingCommands = [];

        for (var rule in _rentalRules) {
          final price = double.tryParse(rule.priceController.text) ?? 0.0;

          if (rule.recurrenceId == null) continue;

          final recurrenceId = int.tryParse(rule.recurrenceId!);

          if (recurrenceId != null) {
            if (rule.id != null) {
              // Write existing rule
              pricingCommands.add([
                1,
                rule.id,
                {
                  'price': price,
                  'recurrence_id': recurrenceId, // Ensure recurrence is updated
                },
              ]);
            } else {
              pricingCommands.add([
                0,
                0,
                {
                  'recurrence_id': recurrenceId,
                  'price': price,
                  'currency_id': productData['currency_id'] ?? 1,
                },
              ]);
            }
          }
        }

        if (pricingCommands.isNotEmpty) {
          productData['product_pricing_ids'] = pricingCommands;
        }
      }

      // The save button itself shows the progress (animated dots) while the
      // write runs, and the form is blocked meanwhile (see the body), so
      // nothing is edited or submitted twice. No dialog over the screen.
      if (widget.product != null) {
        await OdooSessionManager.callKwWithCompany({
          'model': 'product.product',
          'method': 'write',
          'args': [
            [widget.product!['id']],
            productData,
          ],
          'kwargs': {},
        });
      } else {
        await OdooSessionManager.callKwWithCompany({
          'model': 'product.product',
          'method': 'create',
          'args': [productData],
          'kwargs': {},
        });
      }

      if (widget.product != null) {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
          // Not awaited: this pops back onto the list that is already built, so
          // the provider's notify is what updates it. Awaiting would hold the
          // form open on a spinner for a round trip the user cannot see.
          unawaited(MoboRefresh.after(context, MoboEntity.product));
          _saved = true;
          Navigator.pop(context, true);

          Future.delayed(const Duration(milliseconds: 100), () {
            if (context.mounted) {
              CustomSnackbar.showSuccess(
                context,
                'Product updated successfully',
              );
            }
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
          // Not awaited: this pops back onto the list that is already built, so
          // the provider's notify is what updates it. Awaiting would hold the
          // form open on a spinner for a round trip the user cannot see.
          unawaited(MoboRefresh.after(context, MoboEntity.product));
          _saved = true;
          Navigator.pop(context, true);

          Future.delayed(const Duration(milliseconds: 100), () {
            if (context.mounted) {
              CustomSnackbar.showSuccess(
                context,
                'Product created successfully',
              );
            }
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });

        String errorMsg = e.toString();
        if (errorMsg.contains("multiple pricing") ||
            errorMsg.contains("Duplicate")) {
          errorMsg =
              "Duplicate rule detected. You cannot have two pricing rules for the same duration.";
        }

        CustomSnackbar.showError(context, 'Failed to save product: $errorMsg');
      }
    }
  }
}
