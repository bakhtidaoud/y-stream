import 'package:material_ui/material_ui.dart';

import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../services/search_service.dart';

Future<SearchFilterOptions?> showSearchFilterSheet(
  BuildContext context,
  SearchFilterOptions current,
) {
  return showModalBottomSheet<SearchFilterOptions>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => _SearchFilterSheet(current: current),
  );
}

class _SearchFilterSheet extends StatefulWidget {
  const _SearchFilterSheet({required this.current});

  final SearchFilterOptions current;

  @override
  State<_SearchFilterSheet> createState() => _SearchFilterSheetState();
}

class _SearchFilterSheetState extends State<_SearchFilterSheet> {
  late SearchFilterOptions _filters = widget.current;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.86;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                context.tr('filters'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                children: [
                  _group(
                    context.tr('sortBy'),
                    children: [
                      for (final sort in SearchSort.values)
                        _choice(
                          _sortLabel(context, sort),
                          _filters.sort == sort,
                          () => setState(
                            () => _filters = _filters.copyWith(sort: sort),
                          ),
                        ),
                    ],
                  ),
                  _group(
                    context.tr('type'),
                    children: [
                      for (final type in SearchTypeFilter.values)
                        _choice(
                          _typeLabel(context, type),
                          _filters.type == type,
                          () => setState(
                            () => _filters = _filters.copyWith(type: type),
                          ),
                        ),
                    ],
                  ),
                  _group(
                    context.tr('uploadDate'),
                    children: [
                      for (final date in SearchUploadDate.values)
                        if (date != SearchUploadDate.any)
                          _choice(
                            _dateLabel(context, date),
                            _filters.uploadDate == date,
                            () => setState(() {
                              _filters = _filters.copyWith(
                                uploadDate: _filters.uploadDate == date
                                    ? SearchUploadDate.any
                                    : date,
                              );
                            }),
                          ),
                    ],
                  ),
                  _group(
                    context.tr('duration'),
                    children: [
                      for (final duration in SearchDuration.values)
                        if (duration != SearchDuration.any)
                          _choice(
                            _durationLabel(context, duration),
                            _filters.duration == duration,
                            () => setState(() {
                              _filters = _filters.copyWith(
                                duration: _filters.duration == duration
                                    ? SearchDuration.any
                                    : duration,
                              );
                            }),
                          ),
                    ],
                  ),
                  _group(
                    context.tr('features'),
                    children: [
                      for (final feature in SearchFeature.values)
                        _choice(
                          _featureLabel(context, feature),
                          _filters.features.contains(feature),
                          () {
                            final next = {..._filters.features};
                            if (!next.add(feature)) next.remove(feature);
                            setState(
                              () =>
                                  _filters = _filters.copyWith(features: next),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () =>
                        setState(() => _filters = const SearchFilterOptions()),
                    child: Text(context.tr('reset')),
                  ),
                  const Spacer(),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () => Navigator.pop(context, _filters),
                    child: Text(
                      context.tr('apply'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _group(String title, {required List<Widget> children}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AppColors.cyan,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: children),
        ],
      ),
    );
  }

  Widget _choice(String label, bool selected, VoidCallback onTap) {
    return Material(
      color: selected ? Colors.white : const Color(0xFF272727),
      shape: const StadiumBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.black : Colors.white,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

String _sortLabel(BuildContext context, SearchSort sort) {
  return switch (sort) {
    SearchSort.relevance => context.tr('relevance'),
    SearchSort.uploadDate => context.tr('uploadDate'),
    SearchSort.viewCount => context.tr('viewCount'),
    SearchSort.rating => context.tr('rating'),
  };
}

String _typeLabel(BuildContext context, SearchTypeFilter type) {
  return switch (type) {
    SearchTypeFilter.all => context.tr('chipAll'),
    SearchTypeFilter.video => context.tr('video'),
    SearchTypeFilter.channel => context.tr('channel'),
    SearchTypeFilter.playlist => context.tr('playlist'),
    SearchTypeFilter.shorts => context.tr('shorts'),
  };
}

String _dateLabel(BuildContext context, SearchUploadDate date) {
  return switch (date) {
    SearchUploadDate.any => context.tr('anyTime'),
    SearchUploadDate.lastHour => context.tr('lastHour'),
    SearchUploadDate.today => context.tr('today'),
    SearchUploadDate.week => context.tr('thisWeek'),
    SearchUploadDate.month => context.tr('thisMonth'),
    SearchUploadDate.year => context.tr('thisYear'),
  };
}

String _durationLabel(BuildContext context, SearchDuration duration) {
  return switch (duration) {
    SearchDuration.any => context.tr('duration'),
    SearchDuration.underFour => context.tr('underFour'),
    SearchDuration.fourToTwenty => context.tr('fourToTwenty'),
    SearchDuration.overTwenty => context.tr('overTwenty'),
  };
}

String _featureLabel(BuildContext context, SearchFeature feature) {
  return switch (feature) {
    SearchFeature.fourK => '4K',
    SearchFeature.hd => 'HD',
    SearchFeature.subtitles => context.tr('subtitlesCc'),
    SearchFeature.live => context.tr('chipLive'),
  };
}
