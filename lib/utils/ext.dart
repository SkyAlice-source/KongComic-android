extension ListExt<T> on List<T> {
  /// Remove all blank value and return the list.
  List<T> getNoBlankList() {
    List<T> newList = [];
    for (var value in this) {
      if (value.toString() != "") {
        newList.add(value);
      }
    }
    return newList;
  }

  T? firstWhereOrNull(bool Function(T element) test) {
    for (var element in this) {
      if (test(element)) {
        return element;
      }
    }
    return null;
  }

  void addIfNotNull(T? value) {
    if (value != null) {
      add(value);
    }
  }

  /// Compare every element of this list with another list.
  /// Return true if all elements are equal.
  bool isEqualTo(List<T> list) {
    if (length != list.length) {
      return false;
    }
    for (int i = 0; i < length; i++) {
      if (this[i] != list[i]) {
        return false;
      }
    }
    return true;
  }
}

extension StringExt on String {
  ///Remove all value that would display blank on the screen.
  String get removeAllBlank =>
      replaceAll("\n", "").replaceAll(" ", "").replaceAll("\t", "");

  /// convert this to a one-element list.
  List<String> toList() => [this];

  String _nums() {
    String res = "";
    for (int i = 0; i < length; i++) {
      res += this[i].isNum ? this[i] : "";
    }
    return res;
  }

  String get nums => _nums();

  String setValueAt(String value, int index) {
    return replaceRange(index, index + 1, value);
  }

  String? subStringOrNull(int start, [int? end]) {
    if (start < 0 || (end != null && end > length)) {
      return null;
    }
    return substring(start, end);
  }

  String replaceLast(String from, String to) {
    if (isEmpty || from.isEmpty) {
      return this;
    }

    final lastIndex = lastIndexOf(from);
    if (lastIndex == -1) {
      return this;
    }

    final before = substring(0, lastIndex);
    final after = substring(lastIndex + from.length);
    return '$before$to$after';
  }

  bool _isURL() {
    final regex = RegExp(
      r'^((http|https|ftp)://)[\w-]+(\.[\w-]+)+([\w.,@?^=%&:/~+#-|]*[\w@?^=%&/~+#-])?$',
      caseSensitive: false,
    );
    return regex.hasMatch(this);
  }

  bool get isURL => _isURL();

  bool get isNum => double.tryParse(this) != null;

  bool get isInt => int.tryParse(this) != null;

  /// 尾部方/圆/全角括号的片段，如 `[禁漫汉化组]`、`（XX字幕组）`、`【XX制作】`。
  static final RegExp _trailingGroup = RegExp(
    r'\s*[\[\(（【][^\[\]\(\)（）【】]*[\]\)）】]\s*$',
  );

  /// 认定为「发布方噪音」的关键词：汉化 / 字幕 / 扫图 / 嵌字等制作与搬运
  /// 署名。只在这些词命中时剥括号，避免把 `[第2卷]`、`（新装版）` 这类
  /// 属于书名本身的括号误删。
  static const List<String> _titleNoiseKeywords = [
    '汉化',
    '漢化',
    '字幕',
    '製作',
    '制作',
    '扫图',
    '掃圖',
    '嵌字',
    '校对',
    '校對',
    '翻译',
    '翻譯',
    '修图',
    '修圖',
    '图源',
    '圖源',
    '出品',
    '发布',
    '發佈',
    '分享',
    '漫译',
    '漫譯',
  ];

  /// 展示用书名：剥掉尾部属于汉化组 / 字幕组 / 制作组的括号署名。
  /// 源站标题常把署名直接拼在书名后（`魔技科的剑士…[禁漫汉化组][孟伦/CHuN]`），
  /// 列表和首页轮播会被撑成三行噪音。完整原名仍在详情页与搜索/去重里使用。
  String get displayTitle {
    var t = trim();
    while (true) {
      final m = _trailingGroup.firstMatch(t);
      if (m == null) break;
      final seg = m.group(0)!;
      if (!_titleNoiseKeywords.any(seg.contains)) break;
      final rest = t.substring(0, m.start).trim();
      if (rest.isEmpty) break;
      t = rest;
    }
    return t;
  }
}

abstract class ListOrNull {
  static List<T>? from<T>(Iterable<dynamic>? i) {
    return i == null ? null : List.from(i);
  }
}

abstract class MapOrNull {
  static Map<K, V>? from<K, V>(Map<dynamic, dynamic>? i) {
    return i == null ? null : Map<K, V>.from(i);
  }
}

extension FutureExt<T> on Future<T> {
  /// Wrap the future to make sure it will return at least the duration.
  Future<T> minTime(Duration duration) async {
    var res = await Future.wait([this, Future.delayed(duration)]);
    return res[0];
  }
}
