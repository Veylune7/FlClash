enum CustomProxyConfigsKind { declaration, property }

class CustomProxyConfigsBlock {
  final int start;
  final int end;
  final int valueStart;
  final int valueEnd;
  final CustomProxyConfigsKind kind;
  final String rawBlock;
  final String rawValue;
  final bool isEmptyLiteral;

  const CustomProxyConfigsBlock({
    required this.start,
    required this.end,
    required this.valueStart,
    required this.valueEnd,
    required this.kind,
    required this.rawBlock,
    required this.rawValue,
    required this.isEmptyLiteral,
  });
}

class CustomProxyConfigsMergeResult {
  final String content;
  final bool preserved;

  const CustomProxyConfigsMergeResult({
    required this.content,
    required this.preserved,
  });
}

const _targetIdentifier = 'customProxyConfigs';

bool _isIdentStart(int unit) =>
    (unit >= 0x41 && unit <= 0x5A) ||
    (unit >= 0x61 && unit <= 0x7A) ||
    unit == 0x5F ||
    unit == 0x24;

bool _isIdentPart(int unit) =>
    _isIdentStart(unit) || (unit >= 0x30 && unit <= 0x39);

bool _isWhitespace(int unit) =>
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0D ||
    unit == 0x0A ||
    unit == 0xFEFF;

bool _isRegexPrefixChar(int unit) =>
    unit == 0x3D ||
    unit == 0x28 ||
    unit == 0x5B ||
    unit == 0x7B ||
    unit == 0x2C ||
    unit == 0x3B ||
    unit == 0x3A ||
    unit == 0x21 ||
    unit == 0x26 ||
    unit == 0x7C ||
    unit == 0x3F ||
    unit == 0x2B ||
    unit == 0x2D ||
    unit == 0x2A ||
    unit == 0x25 ||
    unit == 0x3C ||
    unit == 0x3E ||
    unit == 0x7E ||
    unit == 0x5E;

const _regexPrefixKeywords = <String>{
  'return',
  'throw',
  'case',
  'typeof',
  'void',
  'delete',
  'in',
  'of',
  'instanceof',
  'new',
  'await',
  'yield',
  'do',
  'else',
};

bool _isRegexPrefixKeyword(String word) => _regexPrefixKeywords.contains(word);

int _skipLineComment(String source, int start) {
  var i = start + 2;
  while (i < source.length && source.codeUnitAt(i) != 0x0A) {
    i++;
  }
  return i < source.length ? i + 1 : i;
}

int _skipBlockComment(String source, int start) {
  var i = start + 2;
  while (i + 1 < source.length) {
    if (source.codeUnitAt(i) == 0x2A && source.codeUnitAt(i + 1) == 0x2F) {
      return i + 2;
    }
    i++;
  }
  return source.length;
}

int _skipQuotedString(String source, int start, int quote) {
  var i = start + 1;
  while (i < source.length) {
    final unit = source.codeUnitAt(i);
    if (unit == 0x5C) {
      i += 2;
      continue;
    }
    if (unit == quote) {
      return i + 1;
    }
    i++;
  }
  return source.length;
}

int _skipRegexLiteral(String source, int start) {
  var i = start + 1;
  var inClass = false;
  while (i < source.length) {
    final unit = source.codeUnitAt(i);
    if (unit == 0x0A || unit == 0x0D) {
      return start + 1;
    }
    if (unit == 0x5C) {
      i += 2;
      continue;
    }
    if (unit == 0x5B) {
      inClass = true;
    } else if (unit == 0x5D) {
      inClass = false;
    } else if (unit == 0x2F && !inClass) {
      i++;
      while (i < source.length && _isIdentStart(source.codeUnitAt(i))) {
        i++;
      }
      return i;
    }
    i++;
  }
  return start + 1;
}

int _skipTemplateLiteral(String source, int start) {
  var i = start + 1;
  while (i < source.length) {
    final unit = source.codeUnitAt(i);
    if (unit == 0x5C) {
      i += 2;
      continue;
    }
    if (unit == 0x60) {
      return i + 1;
    }
    if (unit == 0x24 &&
        i + 1 < source.length &&
        source.codeUnitAt(i + 1) == 0x7B) {
      final close = _findMatchingBracket(source, i + 1);
      if (close == -1) {
        return source.length;
      }
      i = close + 1;
      continue;
    }
    i++;
  }
  return source.length;
}

int _skipTrivia(String source, int index) {
  var i = index;
  while (i < source.length) {
    final unit = source.codeUnitAt(i);
    if (_isWhitespace(unit)) {
      i++;
      continue;
    }
    if (unit == 0x2F && i + 1 < source.length) {
      final next = source.codeUnitAt(i + 1);
      if (next == 0x2F) {
        i = _skipLineComment(source, i);
        continue;
      }
      if (next == 0x2A) {
        i = _skipBlockComment(source, i);
        continue;
      }
    }
    break;
  }
  return i;
}

int _findMatchingBracket(String source, int openIndex) {
  if (openIndex >= source.length) {
    return -1;
  }
  final open = source.codeUnitAt(openIndex);
  if (open != 0x5B && open != 0x7B) {
    return -1;
  }
  final stack = <int>[open == 0x5B ? 0x5D : 0x7D];
  var prevSig = open;
  var prevWord = '';
  var i = openIndex + 1;
  while (i < source.length) {
    final unit = source.codeUnitAt(i);
    if (_isWhitespace(unit)) {
      i++;
      continue;
    }
    if (unit == 0x27 || unit == 0x22) {
      i = _skipQuotedString(source, i, unit);
      prevSig = unit;
      prevWord = '';
      continue;
    }
    if (unit == 0x60) {
      i = _skipTemplateLiteral(source, i);
      prevSig = unit;
      prevWord = '';
      continue;
    }
    if (unit == 0x2F && i + 1 < source.length) {
      final next = source.codeUnitAt(i + 1);
      if (next == 0x2F) {
        i = _skipLineComment(source, i);
        continue;
      }
      if (next == 0x2A) {
        i = _skipBlockComment(source, i);
        continue;
      }
      if (_isRegexPrefixChar(prevSig) || _isRegexPrefixKeyword(prevWord)) {
        i = _skipRegexLiteral(source, i);
        prevSig = 0x2F;
        prevWord = '';
        continue;
      }
    }
    if (_isIdentStart(unit)) {
      final start = i;
      i++;
      while (i < source.length && _isIdentPart(source.codeUnitAt(i))) {
        i++;
      }
      prevWord = source.substring(start, i);
      prevSig = 0x61;
      continue;
    }
    if (unit == 0x5B) {
      stack.add(0x5D);
    } else if (unit == 0x7B) {
      stack.add(0x7D);
    } else if (unit == 0x5D || unit == 0x7D) {
      if (stack.isEmpty || stack.last != unit) {
        return -1;
      }
      stack.removeLast();
      if (stack.isEmpty) {
        return i;
      }
    }
    prevSig = unit;
    prevWord = '';
    i++;
  }
  return -1;
}

bool _isPrecededByDot(String source, int identStart) {
  var i = identStart - 1;
  while (i >= 0 && _isWhitespace(source.codeUnitAt(i))) {
    i--;
  }
  return i >= 0 && source.codeUnitAt(i) == 0x2E;
}

bool _isObjectPropertyContext(String source, int identStart) {
  var i = identStart - 1;
  while (i >= 0 && _isWhitespace(source.codeUnitAt(i))) {
    i--;
  }
  return i >= 0 &&
      (source.codeUnitAt(i) == 0x7B || source.codeUnitAt(i) == 0x2C);
}

int _declarationStart(String source, int identStart) {
  var i = identStart - 1;
  while (i >= 0 && _isWhitespace(source.codeUnitAt(i))) {
    i--;
  }
  final wordEnd = i + 1;
  while (i >= 0 && _isIdentPart(source.codeUnitAt(i))) {
    i--;
  }
  final wordStart = i + 1;
  if (wordStart < wordEnd) {
    final keyword = source.substring(wordStart, wordEnd);
    if (keyword == 'const' || keyword == 'let' || keyword == 'var') {
      return wordStart;
    }
  }
  return identStart;
}

int _statementEnd(String source, int closeIndex) {
  var blockEnd = closeIndex + 1;
  var i = blockEnd;
  while (i < source.length &&
      (source.codeUnitAt(i) == 0x20 || source.codeUnitAt(i) == 0x09)) {
    i++;
  }
  if (i < source.length && source.codeUnitAt(i) == 0x3B) {
    blockEnd = i + 1;
  }
  return blockEnd;
}

CustomProxyConfigsBlock? _tryParseBlockAt(
  String source,
  int identStart,
  int identEnd,
) {
  final afterIdent = _skipTrivia(source, identEnd);
  if (afterIdent >= source.length) {
    return null;
  }
  final op = source.codeUnitAt(afterIdent);
  final CustomProxyConfigsKind kind;
  if (op == 0x3D) {
    if (afterIdent + 1 < source.length &&
        source.codeUnitAt(afterIdent + 1) == 0x3D) {
      return null;
    }
    kind = CustomProxyConfigsKind.declaration;
  } else if (op == 0x3A) {
    if (!_isObjectPropertyContext(source, identStart)) {
      return null;
    }
    kind = CustomProxyConfigsKind.property;
  } else {
    return null;
  }
  final valueStart = _skipTrivia(source, afterIdent + 1);
  if (valueStart >= source.length) {
    return null;
  }
  final open = source.codeUnitAt(valueStart);
  if (open != 0x5B && open != 0x7B) {
    return null;
  }
  final closeIndex = _findMatchingBracket(source, valueStart);
  if (closeIndex == -1) {
    return null;
  }
  final valueEnd = closeIndex + 1;
  final start = kind == CustomProxyConfigsKind.declaration
      ? _declarationStart(source, identStart)
      : identStart;
  final end = kind == CustomProxyConfigsKind.declaration
      ? _statementEnd(source, closeIndex)
      : valueEnd;
  return CustomProxyConfigsBlock(
    start: start,
    end: end,
    valueStart: valueStart,
    valueEnd: valueEnd,
    kind: kind,
    rawBlock: source.substring(start, end),
    rawValue: source.substring(valueStart, valueEnd),
    isEmptyLiteral: _skipTrivia(source, valueStart + 1) == closeIndex,
  );
}

CustomProxyConfigsBlock? findCustomProxyConfigsBlock(String source) {
  var prevSig = 0x3B;
  var prevWord = '';
  var i = 0;
  while (i < source.length) {
    final unit = source.codeUnitAt(i);
    if (_isWhitespace(unit)) {
      i++;
      continue;
    }
    if (unit == 0x27 || unit == 0x22) {
      i = _skipQuotedString(source, i, unit);
      prevSig = unit;
      prevWord = '';
      continue;
    }
    if (unit == 0x60) {
      i = _skipTemplateLiteral(source, i);
      prevSig = unit;
      prevWord = '';
      continue;
    }
    if (unit == 0x2F && i + 1 < source.length) {
      final next = source.codeUnitAt(i + 1);
      if (next == 0x2F) {
        i = _skipLineComment(source, i);
        continue;
      }
      if (next == 0x2A) {
        i = _skipBlockComment(source, i);
        continue;
      }
      if (_isRegexPrefixChar(prevSig) || _isRegexPrefixKeyword(prevWord)) {
        i = _skipRegexLiteral(source, i);
        prevSig = 0x2F;
        prevWord = '';
        continue;
      }
    }
    if (_isIdentStart(unit)) {
      final start = i;
      i++;
      while (i < source.length && _isIdentPart(source.codeUnitAt(i))) {
        i++;
      }
      final ident = source.substring(start, i);
      if (ident == _targetIdentifier && !_isPrecededByDot(source, start)) {
        final block = _tryParseBlockAt(source, start, i);
        if (block != null) {
          return block;
        }
      }
      prevWord = ident;
      prevSig = 0x61;
      continue;
    }
    prevSig = unit;
    prevWord = '';
    i++;
  }
  return null;
}

int _lineStart(String source, int offset) {
  if (offset <= 0) {
    return 0;
  }
  final newline = source.lastIndexOf('\n', offset - 1);
  return newline == -1 ? 0 : newline + 1;
}

int _findMainInsertOffset(String source) {
  var braceDepth = 0;
  var prevSig = 0x3B;
  var prevWord = '';
  var i = 0;
  while (i < source.length) {
    final unit = source.codeUnitAt(i);
    if (_isWhitespace(unit)) {
      i++;
      continue;
    }
    if (unit == 0x27 || unit == 0x22) {
      i = _skipQuotedString(source, i, unit);
      prevSig = unit;
      prevWord = '';
      continue;
    }
    if (unit == 0x60) {
      i = _skipTemplateLiteral(source, i);
      prevSig = unit;
      prevWord = '';
      continue;
    }
    if (unit == 0x2F && i + 1 < source.length) {
      final next = source.codeUnitAt(i + 1);
      if (next == 0x2F) {
        i = _skipLineComment(source, i);
        continue;
      }
      if (next == 0x2A) {
        i = _skipBlockComment(source, i);
        continue;
      }
      if (_isRegexPrefixChar(prevSig) || _isRegexPrefixKeyword(prevWord)) {
        i = _skipRegexLiteral(source, i);
        prevSig = 0x2F;
        prevWord = '';
        continue;
      }
    }
    if (unit == 0x7B) {
      braceDepth++;
      prevSig = unit;
      prevWord = '';
      i++;
      continue;
    }
    if (unit == 0x7D) {
      if (braceDepth > 0) {
        braceDepth--;
      }
      prevSig = unit;
      prevWord = '';
      i++;
      continue;
    }
    if (_isIdentStart(unit)) {
      final start = i;
      i++;
      while (i < source.length && _isIdentPart(source.codeUnitAt(i))) {
        i++;
      }
      final ident = source.substring(start, i);
      if (braceDepth == 0 &&
          (ident == 'function' ||
              ident == 'const' ||
              ident == 'let' ||
              ident == 'var')) {
        final nextStart = _skipTrivia(source, i);
        if (nextStart < source.length &&
            _isIdentStart(source.codeUnitAt(nextStart))) {
          var nextEnd = nextStart + 1;
          while (nextEnd < source.length &&
              _isIdentPart(source.codeUnitAt(nextEnd))) {
            nextEnd++;
          }
          if (source.substring(nextStart, nextEnd) == 'main') {
            return _lineStart(source, start);
          }
        }
      }
      prevWord = ident;
      prevSig = 0x61;
      continue;
    }
    prevSig = unit;
    prevWord = '';
    i++;
  }
  return _lineStart(source, _skipTrivia(source, 0));
}

CustomProxyConfigsMergeResult preserveCustomProxyConfigs({
  required String local,
  required String remote,
}) {
  final localBlock = findCustomProxyConfigsBlock(local);
  if (localBlock == null || localBlock.isEmptyLiteral) {
    return CustomProxyConfigsMergeResult(content: remote, preserved: false);
  }
  final remoteBlock = findCustomProxyConfigsBlock(remote);
  if (remoteBlock != null) {
    if (!remoteBlock.isEmptyLiteral) {
      return CustomProxyConfigsMergeResult(content: remote, preserved: false);
    }
    final merged =
        '${remote.substring(0, remoteBlock.valueStart)}'
        '${localBlock.rawValue}'
        '${remote.substring(remoteBlock.valueEnd)}';
    return CustomProxyConfigsMergeResult(content: merged, preserved: true);
  }
  final trimmed = localBlock.rawBlock.trimRight();
  final snippet = localBlock.kind == CustomProxyConfigsKind.declaration
      ? (trimmed.endsWith(';') ? trimmed : '$trimmed;')
      : 'const $_targetIdentifier = ${localBlock.rawValue};';
  final insertAt = _findMainInsertOffset(remote);
  final prefix = remote.substring(0, insertAt);
  final suffix = remote.substring(insertAt);
  final leadingBreak = prefix.isEmpty || prefix.endsWith('\n\n')
      ? ''
      : (prefix.endsWith('\n') ? '\n' : '\n\n');
  final trailingBreak = suffix.isEmpty
      ? '\n'
      : (suffix.startsWith('\n') ? '\n' : '\n\n');
  return CustomProxyConfigsMergeResult(
    content: '$prefix$leadingBreak$snippet$trailingBreak$suffix',
    preserved: true,
  );
}
