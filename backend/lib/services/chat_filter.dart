import 'dart:io';

/// MC-129: chat text is plain text. Control characters and HTML are removed.
class ChatSanitizer {
  static final RegExp _lineBreaks = RegExp(r'[\t\r\n]+');
  // Control characters, invisible spaces and direction overrides. U+200D stays
  // because it joins emoji together.
  static final RegExp _invisible = RegExp(
    '[\u0000-\u001F\u007F-\u009F\u200B\u200C\u200E\u200F'
    '\u202A-\u202E\u2060\u2066-\u2069\uFEFF]',
  );
  static final RegExp _html = RegExp(
    r'<!--[\s\S]*?-->|<\/?[A-Za-z][^<>]*>|<![A-Za-z][^<>]*>',
  );

  static String clean(String input) {
    var text =
        input.replaceAll(_lineBreaks, ' ').replaceAll(_invisible, '');
    // Repeat so that tags hidden inside tags are removed as well.
    var previous = '';
    while (previous != text) {
      previous = text;
      text = text.replaceAll(_html, '');
    }
    return text.trim();
  }
}

/// MC-130: replaces banned words with ***. The list is a text file with one
/// entry per line; it is read again whenever the file changes.
class BannedWordsFilter {
  final File? file;
  List<String> _words;
  DateTime? _loadedAt;
  RegExp? _pattern;

  BannedWordsFilter({this.file, List<String> words = const []})
      : _words = words {
    _compile();
  }

  String apply(String text) {
    _reload();
    final pattern = _pattern;
    return pattern == null ? text : text.replaceAll(pattern, '***');
  }

  void _reload() {
    final source = file;
    if (source == null || !source.existsSync()) {
      return;
    }
    final modified = source.lastModifiedSync();
    if (_loadedAt == modified) {
      return;
    }
    _loadedAt = modified;
    _words = source
        .readAsLinesSync()
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !line.startsWith('#'))
        .toList();
    _compile();
  }

  void _compile() {
    if (_words.isEmpty) {
      _pattern = null;
      return;
    }
    // Longest first, so a phrase wins over a word inside it.
    final sorted = [..._words]..sort((a, b) => b.length.compareTo(a.length));
    final alternatives = sorted
        .map(
          (word) => word.replaceAllMapped(
            RegExp(r'[\\^$.*+?()\[\]{}|]'),
            (match) => '\\${match[0]}',
          ),
        )
        .join('|');
    // A match must not be part of a longer word.
    _pattern = RegExp(
      '(?<![\\p{L}\\p{M}\\p{N}])(?:$alternatives)(?![\\p{L}\\p{M}\\p{N}])',
      unicode: true,
      caseSensitive: false,
    );
  }
}
