import 'dart:typed_data';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'text_rows.dart';

/// Reads a text-based PDF fully on the device and returns its text, one visual row per line.
/// Throws [PdfReadException] for unreadable, encrypted or image-only (scanned) PDFs.
class PdfReadException implements Exception {
  PdfReadException(this.message);
  final String message;
  @override
  String toString() => message;
}

String extractPdfText(Uint8List bytes) {
  PdfDocument? doc;
  try {
    doc = PdfDocument(inputBytes: bytes);
    final extractor = PdfTextExtractor(doc);
    final out = StringBuffer();
    for (var i = 0; i < doc.pages.count; i++) {
      final words = <PositionedWord>[];
      for (final line in extractor.extractTextLines(startPageIndex: i, endPageIndex: i)) {
        for (final w in line.wordCollection) {
          words.add(PositionedWord(w.text, left: w.bounds.left, top: w.bounds.top, height: w.bounds.height));
        }
      }
      out.write(wordsToRows(words));
    }
    final text = out.toString();
    if (text.trim().isEmpty) {
      throw PdfReadException('This PDF has no selectable text (it may be a scan or a photo). Download the transcript PDF directly from the IUB student portal.');
    }
    return text;
  } on PdfReadException {
    rethrow;
  } catch (_) {
    throw PdfReadException('Could not read this PDF. Make sure it is the original transcript file from the IUB student portal and is not password protected.');
  } finally {
    doc?.dispose();
  }
}
