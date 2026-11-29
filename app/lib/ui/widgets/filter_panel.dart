/// The filter drop-down (screen 5 of the MVP).
///
/// It opens from the button on the right of the search bar (a drop-down, **not**
/// a bottom sheet) and every change is applied immediately: the same
/// [FilterState] drives the map and the list.
///
/// The panel is a floating card of the design system: a white ground, a 20px
/// radius, a hairline border, the soft float shadow and pills for every
/// choice (contract §4 / §7).  Every focusable element carries the 3px
/// vermilion focus ring of the contract (§6).
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/filter/filter_state.dart';
import '../../domain/scoring/light_level.dart';
import '../app_scope.dart';
import '../theme.dart';
import 'cta_button.dart';

/// The drop-down panel with the filter conditions.
class FilterPanel extends StatefulWidget {
  /// Called when the panel is closed.
  final VoidCallback onClose;

  /// Creates a [FilterPanel].
  const FilterPanel({super.key, required this.onClose});

  @override
  State<FilterPanel> createState() => _FilterPanelState();
}

class _FilterPanelState extends State<FilterPanel> {
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final filter = state.filter;
    final labels = state.genreLabels;

    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: DsColors.surface,
          borderRadius: BorderRadius.circular(DsRadii.md),
          border: Border.all(color: DsColors.border),
          boxShadow: DsShadows.float,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320, maxHeight: 700),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      '篩選',
                      style: DsType.cardTitle.copyWith(color: DsColors.fg),
                    ),
                    const Spacer(),
                    DsFocusRing(
                      radius: DsRadii.pill,
                      child: IconButton(
                        tooltip: '收起',
                        icon: const Icon(Icons.close, size: 18, color: DsColors.fg),
                        onPressed: widget.onClose,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 12),
                const _Label('距離'),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: DsFocusRing(
                        radius: DsRadii.pill,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            // The black track keeps the vermilion of the
                            // screen for the accent and the focus ring only.
                            activeTrackColor: DsColors.fg,
                            inactiveTrackColor: DsColors.borderStrong,
                            thumbColor: DsColors.fg,
                            overlayColor:
                                DsColors.accent.withValues(alpha: 0.12),
                            trackHeight: 6,
                          ),
                          child: Slider(
                            value: DistanceRange.values
                                .indexOf(filter.distance)
                                .toDouble(),
                            min: 0,
                            max: (DistanceRange.values.length - 1).toDouble(),
                            divisions: DistanceRange.values.length - 1,
                            label: filter.distance.labelZh,
                            onChanged: (value) {
                              final range =
                                  DistanceRange.values[value.round()];
                              state.updateFilter(
                                filter.copyWith(distance: range),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 62,
                      child: Text(
                        filter.distance.labelZh,
                        style: DsType.body.copyWith(
                          color: DsColors.fg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const _Label('價位（1–5 級，可複選）'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (var tier = 1; tier <= 5; tier++)
                      _ChoiceChip(
                        label: '$tier',
                        selected: filter.priceTiers.contains(tier),
                        onSelected: (selected) {
                          final next = Set<int>.of(filter.priceTiers);
                          if (selected) {
                            next.add(tier);
                          } else {
                            next.remove(tier);
                          }
                          if (next.isEmpty) return; // 至少選一種
                          state.updateFilter(
                            filter.copyWith(priceTiers: next),
                          );
                        },
                      ),
                  ],
                ),
                const _Label('種類（多選，至少選一種）'),
                Wrap(
                  spacing: 4,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final genre in state.genres)
                      _ChoiceChip(
                        label: labels[genre] ?? genre,
                        selected: filter.genres.contains(genre),
                        onSelected: (selected) {
                          final next = Set<String>.of(filter.genres);
                          if (selected) {
                            next.add(genre);
                          } else {
                            next.remove(genre);
                          }
                          if (next.isEmpty) return; // 至少選一種
                          state.updateFilter(
                            filter.copyWith(genres: next),
                          );
                        },
                      ),
                  ],
                ),
                const _Label('燈號（篩的是餐廳整體燈號）'),
                Wrap(
                  spacing: 4,
                  runSpacing: 6,
                  children: <Widget>[
                    _LightChip(
                      label: LightLevel.suitable.labelZh,
                      light: LightLevel.suitable,
                      selected:
                          filter.lightLevels.contains(LightLevelKind.suitable),
                      onToggle: (selected) {
                        final next = Set<LightLevelKind>.of(filter.lightLevels);
                        selected
                            ? next.add(LightLevelKind.suitable)
                            : next.remove(LightLevelKind.suitable);
                        if (next.isEmpty) return; // 至少選一個
                        state.updateFilter(
                          filter.copyWith(lightLevels: next),
                        );
                      },
                    ),
                    _LightChip(
                      label: LightLevel.caution.labelZh,
                      light: LightLevel.caution,
                      selected:
                          filter.lightLevels.contains(LightLevelKind.caution),
                      onToggle: (selected) {
                        final next = Set<LightLevelKind>.of(filter.lightLevels);
                        selected
                            ? next.add(LightLevelKind.caution)
                            : next.remove(LightLevelKind.caution);
                        if (next.isEmpty) return;
                        state.updateFilter(
                          filter.copyWith(lightLevels: next),
                        );
                      },
                    ),
                    _LightChip(
                      label: LightLevel.eatLess.labelZh,
                      light: LightLevel.eatLess,
                      selected:
                          filter.lightLevels.contains(LightLevelKind.eatLess),
                      onToggle: (selected) {
                        final next = Set<LightLevelKind>.of(filter.lightLevels);
                        selected
                            ? next.add(LightLevelKind.eatLess)
                            : next.remove(LightLevelKind.eatLess);
                        if (next.isEmpty) return;
                        state.updateFilter(
                          filter.copyWith(lightLevels: next),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '篩選結果即時反映在地圖與列表；篩選是硬條件，與排序分數無關。',
                  style: DsType.fineprint.copyWith(color: DsColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The label of a group of choices.
class _Label extends StatelessWidget {
  final String text;

  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Text(
        text,
        style: DsType.trust.copyWith(color: DsColors.fg),
      ),
    );
  }
}

/// A pill of the panel: a 999px capsule with a hairline border and the
/// 3px vermilion focus ring of the contract.
class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  const _ChoiceChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return DsFocusRing(
      radius: DsRadii.pill,
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: onSelected,
        showCheckmark: true,
        checkmarkColor: DsColors.fg,
        backgroundColor: DsColors.surface,
        selectedColor: DsColors.surfaceSunk,
        side: BorderSide(
          color: selected ? DsColors.borderStrong : DsColors.border,
        ),
        shape: const StadiumBorder(),
        labelStyle: DsType.note.copyWith(
          color: selected ? DsColors.fg : DsColors.inkSoft,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

/// A pill of the traffic lights: the semantic light colour, its icon and its
/// text are always shown together (contract §2.2 + the colour-blind rule of
/// the app).
class _LightChip extends StatelessWidget {
  final String label;
  final LightLevel light;
  final bool selected;
  final ValueChanged<bool> onToggle;

  const _LightChip({
    required this.label,
    required this.light,
    required this.selected,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final Color color = DsLight.of(light);
    return DsFocusRing(
      radius: DsRadii.pill,
      child: FilterChip(
        label: Text(label),
        avatar: Icon(DsLight.iconOf(light), size: 14, color: color),
        // The avatar carries the light, so the check mark of Material would
        // land on top of the icon: the "on" state is the tinted ground and the
        // border of the pill.
        showCheckmark: false,
        selected: selected,
        onSelected: onToggle,
        backgroundColor: DsColors.surface,
        selectedColor: color.withValues(alpha: 0.12),
        side: BorderSide(
          color: selected ? color.withValues(alpha: 0.6) : DsColors.border,
        ),
        shape: const StadiumBorder(),
        labelStyle: DsType.note.copyWith(
          color: selected ? DsColors.fg : DsColors.inkSoft,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}
