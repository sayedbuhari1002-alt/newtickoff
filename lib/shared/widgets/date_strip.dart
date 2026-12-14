import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/date_utils.dart';

/// Horizontal weekly date selector. Today sits at the right edge and the
/// strip scrolls back through [dayCount] days of history (no future days).
class DateStrip extends StatelessWidget {
  const DateStrip({
    super.key,
    required this.today,
    required this.selected,
    required this.onSelected,
    this.dayCount = 730,
  });

  final DateTime today;
  final DateTime selected;
  final ValueChanged<DateTime> onSelected;
  final int dayCount;

  static const double _height = 66;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _height+MediaQuery.textScalerOf(context).scale(13)-13,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double itemWidth = constraints.maxWidth / 7;
          return ListView.builder(
            scrollDirection: Axis.horizontal,
            reverse: true,
            itemExtent: itemWidth,
            itemCount: dayCount,
            itemBuilder: (BuildContext context, int index) {
              final DateTime day = addDays(today, -index);
              return _DayItem(
                day: day,
                selected: isSameDay(day, selected),
                onTap: () => onSelected(day),
              );
            },
          );
        },
      ),
    );
  }
}

class _DayItem extends StatelessWidget {
  const _DayItem({
    required this.day,
    required this.selected,
    required this.onTap,
  });

  final DateTime day;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${weekdayShort(day)} ${dayMonthLabel(day)}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin:const EdgeInsets.symmetric(horizontal:3,vertical:2),
          decoration:BoxDecoration(color:selected?AppColors.primaryAccent:null,borderRadius:BorderRadius.circular(AppColors.family==AppColors.command?6:22)),
          child:Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              weekdayShort(day),
              style: TextStyle(
                fontSize: 13,
                color: selected?AppColors.onAccent:AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 2),
            Container(
              height: 28,
              alignment: Alignment.center,
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? AppColors.onAccent : AppColors.textPrimary,
                ),
              ),
            ),
          ],
        )),
      ),
    );
  }
}
