/// A minimal YAML-subset parser (pure Dart, no dependencies).
///
/// The canonical scoring configuration `config/scoring_weights.yaml` uses a
/// deliberately small YAML subset (see the header of that file):
///
/// * nested maps (indentation based)
/// * block lists (`- item`) and lists of maps
/// * inline lists `[a, b]` and inline lists of lists `[[1, 2], [3, 4]]`
/// * **flow mappings** `{key: value, ...}` (also the empty `{}` and nested
///   flow mappings) — the goal profiles file `config/goal_profiles.yaml`
///   needs them (`weight_delta: {cooking_method: 0.15}`)
/// * scalars: quoted strings, numbers, `true`/`false`, `null`/`~`, bare strings
/// * `#` comments (outside quotes)
///
/// This mirrors the Python fallback parser `src/nutriaccess/_yaml.py` so that
/// both sides read the same file with the same semantics.  Anything outside
/// the subset raises [YamlError] instead of guessing.
library;

/// Thrown when the configuration file cannot be parsed.
class YamlError implements Exception {
  /// Human readable explanation.
  final String message;

  /// Creates a [YamlError].
  const YamlError(this.message);

  @override
  String toString() => 'YamlError: $message';
}

/// Parses [text] as YAML (or the supported YAML subset).
Object? parseYaml(String text) => _Parser(text).parse();

class _Parser {
  _Parser(String text) : _tokens = _tokenize(text);

  _Parser._fromTokens(this._tokens);

  final List<({int indent, String text})> _tokens;
  int _index = 0;

  Object? parse() {
    if (_tokens.isEmpty) return null;
    final value = _parseBlock(_tokens.first.indent);
    if (_index != _tokens.length) {
      throw YamlError('could not parse configuration near: ${_tokens[_index].text}');
    }
    return value;
  }

  Object? _parseBlock(int indent) {
    if (_index >= _tokens.length) return null;
    if (_tokens[_index].text.startsWith('- ')) {
      return _parseList(indent);
    }
    return _parseMap(indent);
  }

  Map<String, Object?> _parseMap(int indent) {
    final result = <String, Object?>{};
    while (_index < _tokens.length) {
      final token = _tokens[_index];
      if (token.indent < indent) break;
      if (token.indent > indent) {
        throw YamlError('unexpected indentation at ${token.text}');
      }
      if (token.text.startsWith('- ')) break;
      final separator = _splitKey(token.text);
      final key = separator.$1;
      final rest = separator.$2;
      if (rest.isEmpty) {
        if (_index + 1 < _tokens.length && _tokens[_index + 1].indent > indent) {
          final childIndent = _tokens[_index + 1].indent;
          _index++;
          result[key] = _parseBlock(childIndent);
        } else {
          _index++;
          result[key] = null;
        }
      } else {
        result[key] = _parseScalar(rest);
        _index++;
      }
    }
    return result;
  }

  List<Object?> _parseList(int indent) {
    final result = <Object?>[];
    while (_index < _tokens.length) {
      final token = _tokens[_index];
      if (token.indent < indent) break;
      if (token.indent > indent) {
        throw YamlError('unexpected indentation at ${token.text}');
      }
      if (!token.text.startsWith('- ')) break;
      final itemText = token.text.substring(2).trim();
      if (itemText.contains(':') && !itemText.startsWith('[')) {
        final childIndent = token.indent + 2;
        final subTokens = <({int indent, String text})>[(indent: childIndent, text: itemText)];
        _index++;
        while (_index < _tokens.length && _tokens[_index].indent > token.indent) {
          subTokens.add(_tokens[_index]);
          _index++;
        }
        final nested = _Parser._fromTokens(subTokens);
        result.add(nested._parseMap(childIndent));
      } else {
        result.add(_parseScalar(itemText));
        _index++;
      }
    }
    return result;
  }

  static List<({int indent, String text})> _tokenize(String text) {
    final tokens = <({int indent, String text})>[];
    for (final raw in text.split('\n')) {
      final line = _stripComment(raw);
      if (line.trim().isEmpty) continue;
      final indent = line.length - line.trimLeft().length;
      tokens.add((indent: indent, text: line.trim()));
    }
    return tokens;
  }
}

/// Removes a trailing `#` comment that is not inside a quoted string.
String _stripComment(String raw) {
  final out = StringBuffer();
  String? quote;
  for (var i = 0; i < raw.length; i++) {
    final char = raw[i];
    if (quote != null) {
      out.write(char);
      if (char == quote) quote = null;
      continue;
    }
    if (char == '"' || char == "'") {
      quote = char;
      out.write(char);
      continue;
    }
    if (char == '#') break;
    out.write(char);
  }
  return out.toString().trimRight();
}

/// Splits a `key: value` line into its two parts.
(String, String) _splitKey(String text) {
  String? quote;
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (quote != null) {
      if (char == quote) quote = null;
      continue;
    }
    if (char == '"' || char == "'") {
      quote = char;
      continue;
    }
    if (char == ':') {
      var key = text.substring(0, i).trim();
      if (key.length >= 2 && key[0] == key[key.length - 1] && (key[0] == '"' || key[0] == "'")) {
        key = key.substring(1, key.length - 1);
      }
      return (key, text.substring(i + 1).trim());
    }
  }
  throw YamlError("expected 'key: value' but got: $text");
}

/// Splits a comma separated list, ignoring commas inside brackets or quotes.
List<String> _splitTopLevel(String text, {String separator = ','}) {
  final parts = <String>[];
  var depth = 0;
  String? quote;
  final current = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (quote != null) {
      current.write(char);
      if (char == quote) quote = null;
      continue;
    }
    if (char == '"' || char == "'") {
      quote = char;
      current.write(char);
      continue;
    }
    if (char == '[' || char == '{') depth++;
    if (char == ']' || char == '}') depth--;
    if (char == separator && depth == 0) {
      parts.add(current.toString().trim());
      current.clear();
      continue;
    }
    current.write(char);
  }
  final tail = current.toString().trim();
  if (tail.isNotEmpty || parts.isNotEmpty) parts.add(tail);
  return parts.where((part) => part.isNotEmpty).toList();
}

/// Parses a single scalar (or inline list / flow mapping).
Object? _parseScalar(String text) {
  final value = text.trim();
  if (value.isEmpty) return null;
  if (value.startsWith('{')) {
    if (!value.endsWith('}')) {
      throw YamlError('unterminated flow mapping: $text');
    }
    final inner = value.substring(1, value.length - 1).trim();
    final mapping = <String, Object?>{};
    if (inner.isEmpty) return mapping;
    for (final part in _splitTopLevel(inner)) {
      final separator = _splitKey(part);
      mapping[separator.$1] = _parseScalar(separator.$2);
    }
    return mapping;
  }
  if (value.startsWith('[')) {
    if (!value.endsWith(']')) {
      throw YamlError('unterminated inline list: $text');
    }
    final inner = value.substring(1, value.length - 1).trim();
    if (inner.isEmpty) return <Object?>[];
    return _splitTopLevel(inner).map(_parseScalar).toList();
  }
  if (value.length >= 2 && value[0] == value[value.length - 1] && (value[0] == '"' || value[0] == "'")) {
    return value.substring(1, value.length - 1);
  }
  final lowered = value.toLowerCase();
  if (lowered == 'null' || lowered == '~') return null;
  if (lowered == 'true') return true;
  if (lowered == 'false') return false;
  final asInt = int.tryParse(value);
  if (asInt != null) return asInt;
  final asDouble = double.tryParse(value);
  if (asDouble != null) return asDouble;
  return value;
}
