/// A customer with all the fields of the customer form.
class Customer {
  final int? id;
  final String name;
  final String? email;
  final String? phone;
  final String? mobile;
  final String? vat;
  final String? street;
  final String? street2;
  final String? city;
  final String? zip;
  final String? website;
  final String? comment;
  final bool isCompany;
  final int customerRank;
  final int supplierRank;
  final String? image128;
  final String? companyType; // 'person' or 'company'
  final String? title; // Mr., Mrs., Ms., etc.
  final String? function; // Job position
  final String? lang; // Language
  final String? category; // Customer category
  final int? countryId;
  final String? countryName;
  final int? stateId;
  final String? stateName;
  final String? ref; // Internal reference
  final bool active;
  final String? industry;
  final String? creditLimit;
  final String? companyName;
  final DateTime? createDate;
  final DateTime? writeDate;

  Customer({
    this.id,
    required this.name,
    this.email,
    this.phone,
    this.mobile,
    this.vat,
    this.street,
    this.street2,
    this.city,
    this.zip,
    this.website,
    this.comment,
    this.isCompany = false,
    this.customerRank = 1,
    this.supplierRank = 0,
    this.image128,
    this.companyType,
    this.title,
    this.function,
    this.lang,
    this.category,
    this.countryId,
    this.countryName,
    this.stateId,
    this.stateName,
    this.ref,
    this.active = true,
    this.industry,
    this.creditLimit,
    this.companyName,
    this.createDate,
    this.writeDate,
  });

  factory Customer.fromJson(Map<String, dynamic> json) {
    String? getString(dynamic value) {
      if (value == null || value == false) return null;
      return value.toString();
    }

    int? getInt(dynamic value) {
      if (value is int) return value;
      if (value is List && value.isNotEmpty && value[0] is int) return value[0];
      return null;
    }

    /// The display name of a relational field.
    ///
    /// Odoo sends a many2one as `[id, name]`, but a many2many — `category_id`
    /// on a partner is one — as a bare list of ids, `[3]` or `[3, 7]`. Reading
    /// `value[1]` blindly crashed on a contact with exactly one tag, and would
    /// have returned an id as a name on a contact with two. Only a pair whose
    /// second element is text is a name; anything else has none to show
    /// without a second request.
    String? relationName(dynamic value) {
      if (value == null || value == false) return null;
      if (value is List) {
        if (value.length >= 2 && value[1] is String) return value[1] as String;
        return null;
      }
      return value.toString();
    }

    return Customer(
      id: getInt(json['id']),
      name: json['name'] ?? '',
      email: getString(json['email']),
      phone: getString(json['phone']),
      mobile: getString(json['mobile']),
      vat: getString(json['vat']),
      street: getString(json['street']),
      street2: getString(json['street2']),
      city: getString(json['city']),
      zip: getString(json['zip']),
      website: getString(json['website']),
      comment: getString(json['comment']),
      isCompany: json['is_company'] == true,
      customerRank: json['customer_rank'] is int ? json['customer_rank'] : 0,
      supplierRank: json['supplier_rank'] is int ? json['supplier_rank'] : 0,
      image128: getString(json['image_128']),
      companyType: getString(json['company_type']),
      title: relationName(json['title']),
      function: getString(json['function']),
      lang: getString(json['lang']),
      category: relationName(json['category_id']),
      countryId: getInt(json['country_id']),
      countryName: relationName(json['country_id']),
      stateId: getInt(json['state_id']),
      stateName: relationName(json['state_id']),
      ref: getString(json['ref']),
      active: json['active'] ?? true,
      industry: relationName(json['industry_id']),
      creditLimit: getString(json['credit_limit']),
      companyName: getString(json['company_name']),
      createDate: json['create_date'] != null
          ? DateTime.tryParse(json['create_date'].toString())
          : null,
      writeDate: json['write_date'] != null
          ? DateTime.tryParse(json['write_date'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = {
      'name': name,
      'is_company': isCompany,
      'customer_rank': customerRank,
      'supplier_rank': supplierRank,
      'active': active,
    };

    // Add optional fields only if they have values
    if (email != null && email!.isNotEmpty) data['email'] = email;
    if (phone != null && phone!.isNotEmpty) data['phone'] = phone;
    if (mobile != null && mobile!.isNotEmpty) data['mobile'] = mobile;
    if (vat != null && vat!.isNotEmpty) data['vat'] = vat;
    if (street != null && street!.isNotEmpty) data['street'] = street;
    if (street2 != null && street2!.isNotEmpty) data['street2'] = street2;
    if (city != null && city!.isNotEmpty) data['city'] = city;
    if (zip != null && zip!.isNotEmpty) data['zip'] = zip;
    if (website != null && website!.isNotEmpty) data['website'] = website;
    if (comment != null && comment!.isNotEmpty) data['comment'] = comment;
    if (image128 != null && image128!.isNotEmpty) data['image_128'] = image128;
    if (companyType != null) data['company_type'] = companyType;
    if (title != null && title!.isNotEmpty) data['title'] = title;
    if (function != null && function!.isNotEmpty) data['function'] = function;
    if (lang != null && lang!.isNotEmpty) data['lang'] = lang;
    if (countryId != null) data['country_id'] = countryId;
    if (stateId != null) data['state_id'] = stateId;
    if (ref != null && ref!.isNotEmpty) data['ref'] = ref;
    if (industry != null && industry!.isNotEmpty)
      data['industry_id'] = industry;
    if (creditLimit != null && creditLimit!.isNotEmpty)
      data['credit_limit'] = creditLimit;
    if (companyName != null && companyName!.isNotEmpty)
      data['company_name'] = companyName;

    return data;
  }

  Customer copyWith({
    int? id,
    String? name,
    String? email,
    String? phone,
    String? mobile,
    String? vat,
    String? street,
    String? street2,
    String? city,
    String? zip,
    String? website,
    String? comment,
    bool? isCompany,
    int? customerRank,
    int? supplierRank,
    String? image128,
    String? companyType,
    String? title,
    String? function,
    String? lang,
    String? category,
    int? countryId,
    String? countryName,
    int? stateId,
    String? stateName,
    String? ref,
    bool? active,
    String? industry,
    String? creditLimit,
    String? companyName,
    DateTime? createDate,
    DateTime? writeDate,
  }) {
    return Customer(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      mobile: mobile ?? this.mobile,
      vat: vat ?? this.vat,
      street: street ?? this.street,
      street2: street2 ?? this.street2,
      city: city ?? this.city,
      zip: zip ?? this.zip,
      website: website ?? this.website,
      comment: comment ?? this.comment,
      isCompany: isCompany ?? this.isCompany,
      customerRank: customerRank ?? this.customerRank,
      supplierRank: supplierRank ?? this.supplierRank,
      image128: image128 ?? this.image128,
      companyType: companyType ?? this.companyType,
      title: title ?? this.title,
      function: function ?? this.function,
      lang: lang ?? this.lang,
      category: category ?? this.category,
      countryId: countryId ?? this.countryId,
      countryName: countryName ?? this.countryName,
      stateId: stateId ?? this.stateId,
      stateName: stateName ?? this.stateName,
      ref: ref ?? this.ref,
      active: active ?? this.active,
      industry: industry ?? this.industry,
      creditLimit: creditLimit ?? this.creditLimit,
      companyName: companyName ?? this.companyName,
      createDate: createDate ?? this.createDate,
      writeDate: writeDate ?? this.writeDate,
    );
  }

  @override
  String toString() {
    return 'Customer{id: $id, name: $name, isCompany: $isCompany, email: $email}';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Customer &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name;

  @override
  int get hashCode => id.hashCode ^ name.hashCode;
}
