import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_dimens.dart';

/// Keep the five router branches stable. More opens Productivity and Notes.
class TickoffBottomBar extends StatelessWidget {
  const TickoffBottomBar({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  /// 0 = Dashboard, 1 = Habits, 2 = Productivity, 3 = Tasks, 4 = Notes.
  final int currentIndex;
  final ValueChanged<int> onSelect;

  Future<void> _menu(BuildContext context,bool create)async{
    final choices=create?[
      ('Add Habit',Icons.spa_outlined,AppRoutes.habitNew),
      ('Add Task',Icons.task_alt_rounded,AppRoutes.taskNew),
      ('Add Note',Icons.edit_note,AppRoutes.noteNewPath),
      ('Add Expense',Icons.receipt_long_outlined,AppRoutes.expenseNew()),
    ]:[
      ('Productivity',Icons.insights_rounded,AppRoutes.productivity),
      ('Notes and expenses',Icons.sticky_note_2_outlined,AppRoutes.notes),
      ('Goals',Icons.flag_outlined,'/goals'),
      ('Focus and insights',Icons.timer_outlined,'/execution'),
      ('Analytics',Icons.analytics_outlined,AppRoutes.analytics),
      ('Themes',Icons.palette_outlined,AppRoutes.theme),
      ('Settings',Icons.settings_outlined,AppRoutes.settings),
    ];
    final path=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(c)=>SafeArea(
      child:ListView(shrinkWrap:true,children:[
        for(final entry in choices)ListTile(leading:Icon(entry.$2),title:Text(entry.$1),onTap:()=>Navigator.pop(c,entry.$3)),
      ])));
    if(path==null||!context.mounted)return;
    if(path==AppRoutes.productivity){onSelect(2);}
    else if(path==AppRoutes.notes){onSelect(4);}
    else {context.push(path);}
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
              Expanded(child: _NavItem(icon: Icons.checklist_rounded, label: 'Tasks', selected: currentIndex == 3, onTap: () => onSelect(3))),
              Expanded(child:Center(child:IconButton.filled(tooltip:'Create',
                onPressed:()=>_menu(context,true),icon:Icon(currentIndex==0?Icons.add_rounded:Icons.add,size:26),
                style:IconButton.styleFrom(minimumSize:const Size(48,48))))),
              Expanded(child: _NavItem(icon: Icons.spa_outlined, label: 'Habits', selected: currentIndex == 1, onTap: () => onSelect(1))),
              Expanded(child: _NavItem(icon: Icons.more_horiz_rounded, label: 'More', selected: currentIndex == 2||currentIndex==4, onTap: () => _menu(context,false))),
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
