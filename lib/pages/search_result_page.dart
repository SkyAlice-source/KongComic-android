import 'package:material_ui/material_ui.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/app.dart';
import 'package:kong_comic/foundation/appdata.dart';
import 'package:kong_comic/foundation/comic_source/comic_source.dart';
import 'package:kong_comic/foundation/global_state.dart';
import 'package:kong_comic/pages/search_page.dart';
import 'package:kong_comic/utils/ext.dart';
import 'package:kong_comic/utils/tags_translation.dart';
import 'package:kong_comic/utils/translations.dart';

/// 支持 `language:` 过滤的源（自动语言过滤仅对这些源生效）。
/// 上游约定，集中于此便于维护，避免散落硬编码字符串。
const List<String> _languageFilterEnabledSources = ['nhentai', 'ehentai'];

class SearchResultPage extends StatefulWidget {
  const SearchResultPage({
    super.key,
    required this.text,
    required this.sourceKey,
    this.options,
  });

  final String text;

  final String sourceKey;

  final List<String>? options;

  @override
  State<SearchResultPage> createState() => _SearchResultPageState();
}

class _SearchResultPageState extends State<SearchResultPage> {
  late SearchBarController controller;

  late String sourceKey;

  late List<String> options;

  late String text;

  OverlayEntry? get suggestionOverlay => suggestionsController.entry;

  late _SuggestionsController suggestionsController;

  void search([String? text]) {
    if (text != null) {
      // 清空输入框后按输入法搜索键会走到这里：空关键词会触发一次真实请求，
      // 还在历史里写一条空白记录（autoAddLanguageFilter 还会补成
      // " language:chinese"）。
      if (text.trim().isEmpty) return;
      if (suggestionsController.entry != null) {
        suggestionsController.remove();
      }
      text = checkAutoLanguage(text);
      setState(() {
        this.text = text!;
      });
      appdata.addSearchHistory(text);
      controller.currentText = text;
    }
  }

  void onChanged(String s) {
    if (!(ComicSource.find(sourceKey)?.enableTagsSuggestions ?? false)) {
      return;
    }
    suggestionsController.findSuggestions();
    if (suggestionOverlay != null) {
      if (suggestionsController.suggestions.isEmpty) {
        suggestionsController.remove();
      } else {
        suggestionsController.updateWidget();
      }
    } else if (suggestionsController.suggestions.isNotEmpty) {
      suggestionsController.entry = OverlayEntry(
        builder: (context) {
          return Positioned(
            top: context.padding.top + 56,
            left: 0,
            right: 0,
            bottom: 0,
            child: Material(
              child: _Suggestions(controller: suggestionsController),
            ),
          );
        },
      );
      Overlay.of(context).insert(suggestionOverlay!);
    }
  }

  @override
  void dispose() {
    Future.microtask(() {
      suggestionsController.remove();
    });
    super.dispose();
  }

  String checkAutoLanguage(String text) {
    var setting = appdata.settings["autoAddLanguageFilter"] ?? 'none';
    if (setting == 'none') {
      return text;
    }
    var searchSource = sourceKey;
    if (!_languageFilterEnabledSources.contains(searchSource)) {
      return text;
    }
    if (!text.contains('language:')) {
      return '$text language:$setting';
    }
    return text;
  }

  @override
  void initState() {
    sourceKey = widget.sourceKey;
    text = checkAutoLanguage(widget.text);
    controller = SearchBarController(currentText: text, onSearch: search);
    options = widget.options ?? const [];
    validateOptions();
    appdata.addSearchHistory(text);
    suggestionsController = _SuggestionsController(controller, sourceKey);
    super.initState();
  }

  void validateOptions() {
    var source = ComicSource.find(sourceKey);
    if (source == null) {
      return;
    }
    var searchOptions = source.searchPageData?.searchOptions;
    if (searchOptions == null) {
      return;
    }
    if (options.length != searchOptions.length) {
      options = searchOptions.map((e) => e.uiDefaultValue).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    var source = ComicSource.find(sourceKey);
    // 结果页不只从搜索页进来：源脚本可以用 PageJumpTarget("search") 跳到
    // 任意 sourceKey。源被卸载，或该源更新后不再带 search 段时，
    // 下面那串 `source!` / `searchPageData!` 会直接红屏。
    if (source == null || source.searchPageData == null) {
      return NetworkError(
        message: "This source no longer supports search".tl,
        retry: () => context.pop(),
      );
    }
    final searchPage = source.searchPageData!;
    return ThinProgressScope.enabledScope(
      child: ComicList(
        key: Key(text + options.toString() + sourceKey),
        errorLeading: AppSearchBar(controller: controller, action: buildAction()),
        leadingSliver: SliverSearchBar(
          controller: controller,
          onChanged: onChanged,
          action: buildAction(),
        ),
        loadPage: searchPage.loadPage == null
            ? null
            : (i) {
                return searchPage.loadPage!(text, i, options);
              },
        loadNext: searchPage.loadNext == null
            ? null
            : (i) {
                return searchPage.loadNext!(text, i, options);
              },
      ),
    );
  }

  Widget buildAction() {
    return Tooltip(
      message: "Settings".tl,
      child: IconButton(
        icon: KcIcon(Symbols.settings_rounded, size: 18),
        onPressed: () async {
          if (suggestionOverlay != null) {
            suggestionsController.remove();
          }

          var previousOptions = List<String>.from(options);
          var previousSourceKey = sourceKey;
          await showModalBottomSheet<void>(
            context: context,
            useRootNavigator: true,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            barrierColor: Colors.black54,
            builder: (context) {
              return _SearchSettingsDialog(state: this);
            },
          );
          if (!mounted) return;
          if (!previousOptions.isEqualTo(options) ||
              previousSourceKey != sourceKey) {
            text = checkAutoLanguage(controller.text);
            controller.currentText = text;
            setState(() {});
          }
        },
      ),
    );
  }
}

class _SuggestionsController {
  _SuggestionsState? _state;

  final SearchBarController controller;

  final String sourceKey;

  OverlayEntry? entry;

  void updateWidget() {
    _state?.update();
  }

  void remove() {
    entry?.remove();
    entry = null;
  }

  var suggestions = <Pair<String, TranslationType>>[];

  void findSuggestions() {
    var text = controller.text.split(" ").last;
    var suggestions = this.suggestions;

    suggestions.clear();

    bool check(String text, String key, String value) {
      if (text.removeAllBlank == "") {
        return false;
      }
      if (key.length >= text.length && key.substring(0, text.length) == text ||
          (key.contains(" ") &&
              key.split(" ").last.length >= text.length &&
              key.split(" ").last.substring(0, text.length) == text)) {
        return true;
      } else if (value.length >= text.length && value.contains(text)) {
        return true;
      }
      return false;
    }

    void find(Map<String, String> map, TranslationType type) {
      for (var element in map.entries) {
        if (suggestions.length > 200) {
          break;
        }
        if (check(text, element.key, element.value)) {
          suggestions.add(Pair(element.key, type));
        }
      }
    }

    find(TagsTranslation.femaleTags, TranslationType.female);
    find(TagsTranslation.maleTags, TranslationType.male);
    find(TagsTranslation.parodyTags, TranslationType.parody);
    find(TagsTranslation.characterTranslations, TranslationType.character);
    find(TagsTranslation.otherTags, TranslationType.other);
    find(TagsTranslation.mixedTags, TranslationType.mixed);
    find(TagsTranslation.languageTranslations, TranslationType.language);
    find(TagsTranslation.artistTags, TranslationType.artist);
    find(TagsTranslation.groupTags, TranslationType.group);
    find(TagsTranslation.cosplayerTags, TranslationType.cosplayer);
  }

  _SuggestionsController(this.controller, this.sourceKey);
}

class _Suggestions extends StatefulWidget {
  const _Suggestions({required this.controller});

  final _SuggestionsController controller;

  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  void update() {
    setState(() {});
  }

  @override
  void initState() {
    widget.controller._state = this;
    super.initState();
  }

  @override
  void didUpdateWidget(covariant _Suggestions oldWidget) {
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller._state = null;
      widget.controller._state = this;
    }
    super.didUpdateWidget(oldWidget);
  }

  @override
  Widget build(BuildContext context) {
    return buildSuggestions(context);
  }

  Widget buildSuggestions(BuildContext context) {
    bool showMethod = MediaQuery.of(context).size.width < 600;
    bool showTranslation = App.locale.languageCode == "zh";

    Widget buildItem(Pair<String, TranslationType> value) {
      var subTitle = TagsTranslation.translationTagWithNamespace(
        value.left,
        value.right.name,
      );
      return KcListTile(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(child: Text(value.left, maxLines: 2)),
            if (!showMethod) const SizedBox(width: 12),
            if (!showMethod && showTranslation)
              Text(
                subTitle,
                style: TextStyle(
                  fontSize: kcBody,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
          ],
        ),
        subtitle: (showMethod && showTranslation) ? Text(subTitle) : null,
        trailing: Text(
          value.right.name,
          style: const TextStyle(fontSize: kcBody),
        ),
        onTap: () => onSelected(value.left, value.right),
      );
    }

    return Column(
      children: [
        KcListTile(
          leading: KcIcon(Symbols.lan_rounded, size: 18),
          title: Text("Suggestions".tl),
          trailing: Tooltip(
            message: "Clear".tl,
            child: IconButton(
              icon: KcIcon(Symbols.close_rounded, size: 18),
              onPressed: () {
                widget.controller.suggestions.clear();
                widget.controller.remove();
              },
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
            itemCount: widget.controller.suggestions.length,
            itemBuilder: (context, index) =>
                buildItem(widget.controller.suggestions[index]),
          ),
        ),
      ],
    );
  }

  bool check(String text, String key, String value) {
    if (text.removeAllBlank == "") {
      return false;
    }
    if (key.length >= text.length && key.substring(0, text.length) == text ||
        (key.contains(" ") &&
            key.split(" ").last.length >= text.length &&
            key.split(" ").last.substring(0, text.length) == text)) {
      return true;
    } else if (value.length >= text.length && value.contains(text)) {
      return true;
    }
    return false;
  }

  void onSelected(String text, TranslationType? type) {
    var controller = widget.controller.controller;
    var words = controller.text.split(" ");
    if (words.length >= 2 &&
        check(
          "${words[words.length - 2]} ${words[words.length - 1]}",
          text,
          text.translateTagIfNeed,
        )) {
      controller.text = controller.text.replaceLast(
        "${words[words.length - 2]} ${words[words.length - 1]}",
        "",
      );
    } else {
      controller.text = controller.text.replaceLast(
        words[words.length - 1],
        "",
      );
    }
    final source = ComicSource.find(widget.controller.sourceKey);
    String insert;
    if (source?.onTagSuggestionSelected != null) {
      insert = source!.onTagSuggestionSelected!(type?.name ?? '', text);
    } else {
      var t = text;
      if (t.contains(' ')) t = "'$t'";
      insert = type != null ? "${type.name}:$t" : t;
    }
    controller.text += "$insert ";
    widget.controller.suggestions.clear();
    widget.controller.remove();
  }
}

class _SearchSettingsDialog extends StatefulWidget {
  const _SearchSettingsDialog({required this.state});

  final _SearchResultPageState state;

  @override
  State<_SearchSettingsDialog> createState() => _SearchSettingsDialogState();
}

class _SearchSettingsDialogState extends State<_SearchSettingsDialog> {
  late String searchTarget;

  late List<String> options;

  @override
  void initState() {
    searchTarget = widget.state.sourceKey;
    // 必须是副本：原来直接引用父页面的列表，且每次点选都立刻写回，
    // 于是点 Cancel 也照样换了源/选项 —— 取消形同虚设。
    options = List<String>.from(widget.state.options);
    super.initState();
  }

  /// 提交到父页面。只在 Confirm 时调用。
  void commit() {
    widget.state.sourceKey = searchTarget;
    widget.state.options = options;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    final sheetBg = isDark ? cs.surfaceContainerHigh : cs.surfaceContainerLow;
    var sources = ComicSource.all();
    var enabled = appdata.settings['searchSources'] as List;
    sources.removeWhere((e) {
      return !enabled.contains(e.key);
    });
    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(kcSurfaceRadius),
        ),
        border: Border(
          top: BorderSide(color: kcTonalBorder(context), width: kcHairline),
        ),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.78,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(
                    top: kcSpaceSm,
                    bottom: kcSpaceXs,
                  ),
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: cs.onSurfaceVariant.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(kcPillRadius),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  kcSpaceLg,
                  kcSpaceXs,
                  kcSpaceLg,
                  kcSpaceSm,
                ),
                child: Text(
                  "Settings".tl,
                  style: const TextStyle(
                    fontSize: kcSectionTitle,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: kcSpaceSm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          kcSpaceLg,
                          kcSpaceXs,
                          kcSpaceLg,
                          kcSpaceSm,
                        ),
                        child: Text(
                          "Search in".tl,
                          style: TextStyle(
                            fontSize: kcCaption,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: kcSpaceLg,
                        ),
                        child: Wrap(
                          spacing: kcSpaceSm,
                          runSpacing: kcSpaceSm,
                          children: sources.map((e) {
                            return OptionChip(
                              text: e.name.tl,
                              isSelected: searchTarget == e.key,
                              onTap: () {
                                setState(() {
                                  searchTarget = e.key;
                                  final searchOptions =
                                      ComicSource.find(
                                        searchTarget,
                                      )!.searchPageData!.searchOptions ??
                                      <SearchOptions>[];
                                  options = searchOptions
                                      .map((e) => e.uiDefaultValue)
                                      .toList();
                                });
                              },
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: kcSpaceSm),
                      buildSearchOptions(),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  kcSpaceLg,
                  kcSpaceSm,
                  kcSpaceLg,
                  kcSpaceLg,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: kcMinTapTarget,
                        child: Button.outlined(
                          onPressed: () => context.pop(),
                          child: Text("Cancel".tl),
                        ),
                      ),
                    ),
                    const SizedBox(width: kcSpaceMd),
                    Expanded(
                      child: SizedBox(
                        height: kcMinTapTarget,
                        child: Button.filled(
                          onPressed: () {
                            commit();
                            context.pop();
                          },
                          child: Text("Confirm".tl),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildSearchOptions() {
    var children = <Widget>[];

    final searchOptions =
        ComicSource.find(searchTarget)?.searchPageData?.searchOptions ??
        <SearchOptions>[];
    if (searchOptions.length != options.length) {
      options = searchOptions.map((e) => e.uiDefaultValue).toList();
    }
    if (searchOptions.isEmpty) {
      return const SizedBox();
    }
    for (int i = 0; i < searchOptions.length; i++) {
      final option = searchOptions[i];
      children.add(
        SearchOptionWidget(
          option: option,
          value: options[i],
          onChanged: (value) {
            setState(() {
              options[i] = value;
            });
          },
          sourceKey: searchTarget,
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}
