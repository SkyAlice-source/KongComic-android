import "package:material_ui/material_ui.dart";
import "package:kong_comic/components/components.dart";
import "package:kong_comic/foundation/app.dart";
import "package:kong_comic/foundation/comic_source/comic_source.dart";
import "package:kong_comic/foundation/res.dart";
import "package:kong_comic/utils/translations.dart";

class CategoryComicsPage extends StatefulWidget {
  const CategoryComicsPage({
    required this.category,
    this.param,
    required this.categoryKey,
    this.options,
    super.key,
  });

  final String category;

  final String? param;

  final String categoryKey;

  final List<String>? options;

  @override
  State<CategoryComicsPage> createState() => _CategoryComicsPageState();
}

class _CategoryComicsPageState extends State<CategoryComicsPage> {
  late final CategoryComicsData data;
  late List<CategoryComicsOptions>? options;
  late final CategoryOptionsLoader? optionsLoader;
  late List<String> optionsValue;
  late String sourceKey;
  String? error;

  void findData() {
    for (final source in ComicSource.enabled()) {
      if (source.categoryData?.key == widget.categoryKey) {
        if (source.categoryComicsData == null) {
          throw "The comic source @source does not support category comics"
              .tlParams({'source': source.name});
        }
        data = source.categoryComicsData!;
        if (data.options != null) {
          options = data.options!.where((element) {
            if (element.notShowWhen.contains(widget.category)) {
              return false;
            } else if (element.showWhen != null) {
              return element.showWhen!.contains(widget.category);
            }
            return true;
          }).toList();
        } else {
          options = null;
        }
        if (data.optionsLoader != null) {
          optionsLoader = data.optionsLoader;
          loadOptions();
        }
        resetOptionsValue();
        sourceKey = source.key;
        return;
      }
    }
    throw "@c Not found".tlParams({'c': widget.categoryKey});
  }

  void resetOptionsValue() {
    if (options == null) return;
    var defaultOptionsValue = options!
        .map((e) => e.options.keys.first)
        .toList();
    if (optionsValue.length != options!.length) {
      var newOptionsValue = List<String>.filled(options!.length, "");
      for (var i = 0; i < options!.length; i++) {
        newOptionsValue[i] =
            optionsValue.elementAtOrNull(i) ?? defaultOptionsValue[i];
      }
      optionsValue = newOptionsValue;
    }
  }

  void loadOptions() async {
    // optionsLoader 抛异常时，以前 options 永远为 null 且 error 为 null
    // → build 里 `options == null && optionsLoader != null` 分支一直转圈。
    Res<List<CategoryComicsOptions>> res;
    try {
      res = await optionsLoader!(widget.category, widget.param);
    } catch (e) {
      res = Res<List<CategoryComicsOptions>>.error(friendlyError(e));
    }
    if (!mounted) return;
    if (res.error) {
      setState(() {
        error = rawSourceError(res.errorMessage);
      });
    } else {
      setState(() {
        options = res.data;
        resetOptionsValue();
        error = null;
      });
    }
  }

  @override
  void initState() {
    if (widget.options != null) {
      optionsValue = widget.options!;
    } else {
      optionsValue = [];
    }
    findData();
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    var topPadding = context.padding.top + 56.0;

    Widget body;

    if (options == null && optionsLoader != null) {
      body = const KcPageLoading();
    } else if (error != null) {
      body = NetworkError(
        message: error!,
        // 外层 Scaffold 已经有一根带分类名的 Appbar（并且
        // extendBodyBehindAppBar），这里再让 NetworkError 画一根，就会在顶栏
        // 底下叠一根空标题的第二根栏，把错误内容整体往下推 56+状态栏。
        withAppbar: false,
        retry: () {
          setState(() {
            error = null;
          });
          loadOptions();
        },
      );
    } else {
      body = ThinProgressScope.enabledScope(
        child: ComicList(
          key: Key(widget.category + optionsValue.toString()),
          errorLeading: buildOptions().paddingTop(topPadding),
          leadingSliver: buildOptions().paddingTop(topPadding).toSliver(),
          loadPage: (i) =>
              data.load(widget.category, widget.param, optionsValue, i),
        ),
      );
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: Appbar(title: Text(widget.category.tl)),
      body: body,
    );
  }

  Widget buildOptionItem(
    String text,
    String value,
    int group,
    BuildContext context,
  ) {
    return OptionChip(
      text: text.ts(sourceKey),
      isSelected: value == optionsValue[group],
      onTap: () {
        if (value == optionsValue[group]) return;
        setState(() {
          optionsValue[group] = value;
        });
      },
    );
  }

  Widget buildOptions() {
    // 源没有声明 options（也没给 optionsLoader）时，`options` 是 null；以前这里
    // 直接 `options!` 解包 → build 期抛 null check，整个分类页红屏。筛选条只是
    // 附属 UI，没有就返回空，主体列表照常渲染。
    if (options == null || options!.isEmpty) {
      return const SizedBox.shrink();
    }
    List<Widget> children = [];
    var group = 0;
    for (var optionList in options!) {
      if (optionList.label.isNotEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 8.0, left: 4.0),
            child: Text(
              optionList.label.ts(sourceKey),
              style: TextStyle(fontSize: kcBody, fontWeight: FontWeight.bold),
            ),
          ),
        );
      }
      if (optionList.options.length <= 8) {
        children.add(
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var option in optionList.options.entries)
                buildOptionItem(option.value.tl, option.key, group, context),
            ],
          ),
        );
      } else {
        var g = group;
        children.add(
          Select(
            current: optionList.options[optionsValue[g]],
            values: optionList.options.values.toList(),
            onTap: (i) {
              var key = optionList.options.keys.elementAt(i);
              if (key == optionsValue[g]) return;
              setState(() {
                optionsValue[g] = key;
              });
            },
          ),
        );
      }
      if (options!.last != optionList) {
        children.add(const SizedBox(height: 8));
      }
      group++;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceLg, kcSpaceSm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}
