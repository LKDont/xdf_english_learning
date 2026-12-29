import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/animations/anim_constants.dart';
import '../article_models.dart';

/// 分类 Tab 栏（全部 / 科技 / 商业 / 文化 / 日常）。
///
/// 通过 `GlobalKey` 测量每个 Tab 文本真实位置与宽度，
/// 配合 `AnimatedPositioned` + `AnimatedContainer`（260ms, `Cubic(0.2, 0.9, 0.2, 1.0)`）
/// 实现 `2.5px` 深墨靛蓝底部指示条平滑滑动与宽度自适应。
class SlidingCategoryTabs extends StatefulWidget {
  const SlidingCategoryTabs({
    super.key,
    required this.selectedCategory,
    required this.onSelected,
  });

  final String selectedCategory;
  final ValueChanged<String> onSelected;

  @override
  State<SlidingCategoryTabs> createState() => _SlidingCategoryTabsState();
}

class _SlidingCategoryTabsState extends State<SlidingCategoryTabs> {
  final GlobalKey _rowKey = GlobalKey();
  late final List<GlobalKey> _labelKeys = List<GlobalKey>.generate(
    ArticleCategoryOption.options.length,
    (_) => GlobalKey(),
  );

  double _indicatorLeft = 0;
  double _indicatorWidth = 0;
  bool _hasMeasured = false;

  @override
  void initState() {
    super.initState();
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(covariant SlidingCategoryTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedCategory != widget.selectedCategory) {
      _scheduleMeasure();
    }
  }

  void _scheduleMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _measureSelectedTab();
    });
  }

  void _measureSelectedTab() {
    final selectedIndex = ArticleCategoryOption.options.indexWhere(
      (opt) => opt.code == widget.selectedCategory,
    );
    if (selectedIndex < 0) {
      return;
    }

    final rowBox = _rowKey.currentContext?.findRenderObject() as RenderBox?;
    final labelBox =
        _labelKeys[selectedIndex].currentContext?.findRenderObject()
            as RenderBox?;
    if (rowBox == null ||
        labelBox == null ||
        !rowBox.hasSize ||
        !labelBox.hasSize) {
      return;
    }

    final labelGlobal = labelBox.localToGlobal(Offset.zero);
    final labelLocal = rowBox.globalToLocal(labelGlobal);
    final nextLeft = labelLocal.dx;
    final nextWidth = labelBox.size.width;

    if (!_hasMeasured ||
        (nextLeft - _indicatorLeft).abs() > 0.5 ||
        (nextWidth - _indicatorWidth).abs() > 0.5) {
      setState(() {
        _indicatorLeft = nextLeft;
        _indicatorWidth = nextWidth;
        _hasMeasured = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _scheduleMeasure();
        return Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: colors.hairline, width: 1),
            ),
          ),
          child: SizedBox(
            height: 44,
            child: Stack(
              key: _rowKey,
              children: <Widget>[
                Row(
                  children: List<Widget>.generate(
                    ArticleCategoryOption.options.length,
                    (int index) {
                      final option = ArticleCategoryOption.options[index];
                      final isSelected = option.code == widget.selectedCategory;
                      return Expanded(
                        child: InkWell(
                          key: Key('category_tab_${option.code}'),
                          onTap: () => widget.onSelected(option.code),
                          borderRadius: ReadFlowRadius.controlBorderRadius,
                          child: Center(
                            child: Text(
                              option.label,
                              key: _labelKeys[index],
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isSelected
                                    ? colors.primary
                                    : colors.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (_hasMeasured)
                  AnimatedPositioned(
                    duration: AnimConstants.tabIndicatorDuration,
                    curve: AnimConstants.tabIndicatorCurve,
                    left: _indicatorLeft,
                    bottom: 0,
                    child: AnimatedContainer(
                      duration: AnimConstants.tabIndicatorDuration,
                      curve: AnimConstants.tabIndicatorCurve,
                      width: _indicatorWidth,
                      height: 2.5,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(2),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
