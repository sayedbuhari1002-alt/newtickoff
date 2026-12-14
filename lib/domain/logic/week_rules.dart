import '../../core/utils/date_utils.dart';

/// Blank inherits the dated default, zero suspends the target.
double? weekdayTarget(Map<String,String> settings,DateTime day){
  final end='execution.week.${dateKey(day)}';
  String? found;
  for(final k in settings.keys){
    if(k.startsWith('execution.week.')&&k.compareTo(end)<=0&&(found==null||k.compareTo(found)>0))found=k;
  }
  if(found==null)return null;
  final values=settings[found]!.split(',');
  if(values.length!=7)return null;
  return double.tryParse(values[day.weekday-1]);
}
