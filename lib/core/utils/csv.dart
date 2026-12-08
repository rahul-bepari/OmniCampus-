/// Minimal RFC 4180 CSV parser (quotes, escaped quotes, CRLF). Returns header-keyed rows.
List<Map<String, String>> parseCsv(String input) {
  final rows = <List<String>>[];
  var field = StringBuffer();
  var row = <String>[];
  var inQuotes = false;
  void endField() {
    row.add(field.toString());
    field = StringBuffer();
  }

  void endRow() {
    endField();
    if (!(row.length == 1 && row.first.trim().isEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < input.length; i++) {
    final c = input[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      inQuotes = true;
    } else if (c == ',') {
      endField();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      field.write(c);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) endRow();
  if (rows.isEmpty) return [];
  final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
  return [
    for (final r in rows.skip(1))
      {for (var i = 0; i < header.length; i++) header[i]: i < r.length ? r[i].trim() : ''}
  ];
}
