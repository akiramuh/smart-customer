import 'dart:convert';
import 'dart:html' as html;

void downloadCsv(String filename, List<List<Object?>> rows) {
  String quote(Object? value) {
    final valueText = value?.toString() ?? '';
    return '"' + valueText.replaceAll('"', '""') + '"';
  }

  final csv = rows.map((row) => row.map(quote).join(',')).join('\r\n');
  final bytes = utf8.encode('\uFEFF' + csv);
  final blob = html.Blob([bytes], 'text/csv;charset=utf-8');
  final url = html.Url.createObjectUrlFromBlob(blob);
  final anchor = html.AnchorElement(href: url)
    ..download = filename
    ..style.display = 'none';
  html.document.body?.children.add(anchor);
  anchor.click();
  anchor.remove();
  html.Url.revokeObjectUrl(url);
}
