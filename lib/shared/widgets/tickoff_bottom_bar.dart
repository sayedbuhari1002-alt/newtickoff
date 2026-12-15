import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';
import '../../core/router/routes.dart';
import '../../domain/models/models.dart' show TransactionType;
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_dimens.dart';

/// Preserve the original branch indices for legacy routes.
class TickoffBottomBar extends StatelessWidget {
  const TickoffBottomBar({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  /// 0 = Dashboard, 1 = Habits, 2 = Productivity, 3 = Tasks, 4 = Notes, 5 = Plan, 6 = Progress.
  final int currentIndex;
  final ValueChanged<int> onSelect;

  Future<void> _create(BuildContext context)async{
    final choices=[
      ('Add Habit',Icons.spa_outlined,AppRoutes.habitNew),
      ('Add Task',Icons.task_alt_rounded,AppRoutes.taskNew),
      ('Add Note',Icons.edit_note,AppRoutes.noteNewPath),
      ('Add Expense',Icons.receipt_long_outlined,AppRoutes.expenseNew()),
      ('Add Income',Icons.account_balance_wallet_outlined,AppRoutes.expenseNew(type:TransactionType.income)),
    ];
    final path=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(c)=>SafeArea(
      child:ListView(shrinkWrap:true,children:[
        for(final entry in choices)ListTile(leading:Icon(entry.$2),title:Text(entry.$1),onTap:()=>Navigator.pop(c,entry.$3)),
      ])));
    if(path==null||!context.mounted)return;
    context.push(path);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.background,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: AppDimens.bottomBarHeight + 8,
          child: Row(
            children: <Widget>[
              Expanded(child: _NavItem(icon: Icons.home_outlined, label: 'Today', selected: currentIndex == 0, onTap: () => onSelect(0))),
              Expanded(child: _NavItem(icon: Icons.calendar_today_outlined, label: 'Plan', selected: currentIndex == 5 || currentIndex == 3, onTap: () => onSelect(5))),
              Expanded(child:Center(child:IconButton.filled(tooltip:'Create',
                onPressed:()=>_create(context),icon:Icon(currentIndex==0?Icons.add_rounded:Icons.add,size:26),
                style:IconButton.styleFrom(minimumSize:const Size(48,48))))),
              Expanded(child: _NavItem(icon: Icons.spa_outlined, label: 'Habits', selected: currentIndex == 1, onTap: () => onSelect(1))),
              Expanded(child: _NavItem(icon: Icons.insights_rounded, label: 'Progress', selected: currentIndex == 6 || currentIndex == 2, onTap: () => onSelect(6))),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.selected, required this.onTap});
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: 32,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 22, color: selected ? AppColors.gold : AppColors.textHint),
              const SizedBox(height: 3),
              Text(label, maxLines: 1, style: TextStyle(fontSize: 10, fontWeight: selected ? FontWeight.w600 : FontWeight.w400, color: selected ? AppColors.gold : AppColors.textHint)),
            ],
          ),
        ),
      );
}
