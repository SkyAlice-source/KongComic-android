import "package:material_ui/material_ui.dart";
import "package:kong_comic/components/components.dart";
import "package:kong_comic/foundation/app.dart";
import "package:kong_comic/foundation/comic_source/comic_source.dart";
import "package:kong_comic/utils/translations.dart";

class RankingPage extends StatefulWidget {
  const RankingPage({required this.categoryKey, super.key});

  final String categoryKey;

  @override
  State<RankingPage> createState() => _RankingPageState();
}

class _RankingPageState extends State<RankingPage> {
  late final CategoryComicsData data;
  late final Map<String, String> options;
  late String optionValue;

  void findData() {
    for (final source in ComicSource.enabled()) {
      if (source.categoryData?.key == widget.categoryKey &&
          source.categoryComicsData?.rankingData != null) {
        data = source.categoryComicsData!;
        options = data.rankingData!.options;
        optionValue = options.keys.first;
        return;
      }
    }
    throw "@c Not found".tlParams({'c': widget.categoryKey});
  }

  @override
  void initState() {
    findData();
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    var topPadding = context.padding.top + 56;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: Appbar(title: Text("Ranking".tl)),
      body: ThinProgressScope.enabledScope(
        child: ComicList(
          key: Key(optionValue),
          errorLeading: SizedBox(height: topPadding),
          leadingSliver: buildOptions().sliverPadding(
            EdgeInsets.only(top: topPadding),
          ),
          loadPage: data.rankingData!.load == null
              ? null
              : (i) => data.rankingData!.load!(optionValue, i),
          loadNext: data.rankingData!.loadWithNext == null
              ? null
              : (i) => data.rankingData!.loadWithNext!(optionValue, i),
        ),
      ),
    );
  }

  Widget buildOptionItem(String text, String value, BuildContext context) {
    return OptionChip(
      text: text,
      isSelected: value == optionValue,
      onTap: () {
        if (value == optionValue) return;
        setState(() {
          optionValue = value;
        });
      },
    );
  }

  Widget buildOptions() {
    List<Widget> children = [];
    children.add(
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var option in options.entries)
            buildOptionItem(option.value.tl, option.key, context),
        ],
      ),
    );
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(kcSpaceLg, kcSpaceSm, kcSpaceLg, kcSpaceSm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}
