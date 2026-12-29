/// A document that can be added to a quotation.
class QuoteDocument {
  final int id;
  final String name;
  bool isSelected;

  QuoteDocument({
    required this.id,
    required this.name,
    this.isSelected = false,
  });

  factory QuoteDocument.fromJson(Map<String, dynamic> json) {
    return QuoteDocument(
      id: json['id'],
      name: json['name'],
      isSelected: json['is_selected'] ?? false,
    );
  }
}

/// An order line with the documents available for its product.
class QuoteLine {
  final int lineId;
  final String productName;
  final List<QuoteDocument> files;

  QuoteLine({
    required this.lineId,
    required this.productName,
    required this.files,
  });

  factory QuoteLine.fromJson(Map<String, dynamic> json) {
    return QuoteLine(
      lineId: json['id'],
      productName: json['name'],
      files: (json['files'] as List)
          .map((f) => QuoteDocument.fromJson(f))
          .toList(),
    );
  }
}

/// Everything the quote builder tab shows.
class QuoteBuilderData {
  List<QuoteDocument> headers = [];
  List<QuoteDocument> footers = [];
  List<QuoteLine> lines = [];
}
