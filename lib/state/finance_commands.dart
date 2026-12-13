part of 'app_state.dart';

extension _FinanceCommands on _Change {
  Future<void> saveExpense(Expense expense) async {
    final String? issue = expense.validate();
    if (issue != null) throw ArgumentError(issue);
    await _repo.upsertExpense(expense);
    final AppData data = _current;
    final List<Expense> expenses = List<Expense>.of(data.expenses);
    final int index = expenses.indexWhere((Expense e) => e.id == expense.id);
    if (index < 0) {
      expenses.add(expense);
    } else {
      expenses[index] = expense;
    }
    _current = (data.copyWith(expenses: expenses));
  }

  Future<void> deleteExpense(String expenseId) async {
    await _repo.deleteExpense(expenseId);
    final AppData data = _current;
    _current = (data.copyWith(
      expenses: data.expenses.where((Expense e) => e.id != expenseId).toList(),
    ));
  }

  Future<void> saveExpenseCategory(ExpenseCategory category) async {
    final String name = category.name.trim();
    if (name.isEmpty) throw ArgumentError('Enter a category name.');
    final bool duplicate = _current.expenseCategories.any((ExpenseCategory c) =>
        c.id != category.id && c.name.toLowerCase() == name.toLowerCase());
    if (duplicate) throw ArgumentError('That expense category already exists.');
    final ExpenseCategory saved = category.copyWith(name: name);
    await _repo.upsertExpenseCategory(saved);
    final AppData data = _current;
    final List<ExpenseCategory> categories = List<ExpenseCategory>.of(data.expenseCategories);
    final int index = categories.indexWhere((ExpenseCategory c) => c.id == saved.id);
    if (index < 0) {
      categories.add(saved);
    } else {
      categories[index] = saved;
    }
    _current = (data.copyWith(expenseCategories: categories));
  }

  Future<void> deleteExpenseCategory(String categoryId) async {
    final ExpenseCategory? category = _current.expenseCategoryById(categoryId);
    if (category == null || category.isBuiltIn) return;
    await _repo.deleteExpenseCategory(categoryId);
    final AppData data = _current;
    final List<Expense> expenses = data.expenses.map((Expense e) =>
      e.categoryId == categoryId ? e.copyWith(clearCategory: true) : e).toList();
    _current = (data.copyWith(
      expenseCategories: data.expenseCategories.where((ExpenseCategory c) => c.id != categoryId).toList(),
      expenses: expenses,
    ));
  }
}
