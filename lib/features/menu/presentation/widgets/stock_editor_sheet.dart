import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/i18n/i18n.dart';
import '../../../../core/theme/theme.dart';
import '../../application/menu_notifier.dart';
import '../../data/models/menu_item_model.dart';

/// Shared visual presentation metadata for an item's stock level.
class StockBadgeStyle {
  const StockBadgeStyle({
    required this.icon,
    required this.label,
    required this.color,
    required this.backgroundColor,
    required this.borderColor,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color backgroundColor;
  final Color borderColor;
}

/// Resolves consistent badge colors, icon, and label for stock cards and sheets.
StockBadgeStyle resolveStockBadgeStyle(
  MenuItemModel item, {
  required bool isDark,
  required Color primaryColor,
  int lowStockThreshold = MenuState.defaultLowStockThreshold,
}) {
  final qty = item.stockQuantity;
  if (qty == null) {
    final neutral =
        isDark ? DarkColors.textSecondary : LightColors.textSecondary;
    return StockBadgeStyle(
      icon: Icons.all_inclusive_rounded,
      label: 'menu.stockUnlimited'.tr,
      color: neutral,
      backgroundColor:
          isDark ? DarkColors.backgroundTertiary : LightColors.background,
      borderColor: (isDark ? DarkColors.border : LightColors.border)
          .withValues(alpha: 0.7),
    );
  }
  if (item.isOutOfStock || qty <= 0) {
    return StockBadgeStyle(
      icon: Icons.error_outline_rounded,
      label: 'menu.stockOutOfStockShort'.tr,
      color: AppColors.error,
      backgroundColor: AppColors.error.withValues(alpha: isDark ? 0.16 : 0.1),
      borderColor: AppColors.error.withValues(alpha: 0.35),
    );
  }
  if (qty <= lowStockThreshold) {
    return StockBadgeStyle(
      icon: Icons.warning_amber_rounded,
      label: 'menu.stockLeft'.trParams({'count': '$qty'}),
      color: AppColors.warningDark,
      backgroundColor: AppColors.warning.withValues(alpha: isDark ? 0.16 : 0.12),
      borderColor: AppColors.warning.withValues(alpha: 0.35),
    );
  }
  return StockBadgeStyle(
    icon: Icons.inventory_2_outlined,
    label: 'menu.stockInStock'.tr,
    color: AppColors.success,
    backgroundColor: AppColors.success.withValues(alpha: isDark ? 0.16 : 0.1),
    borderColor: AppColors.success.withValues(alpha: 0.35),
  );
}

/// Opens a quick bottom sheet to type exact stock, apply presets, or set unlimited.
Future<void> showStockEditorSheet(
  BuildContext context,
  WidgetRef ref,
  MenuItemModel item,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).brightness == Brightness.dark
        ? DarkColors.surface
        : LightColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
    ),
    builder: (sheetContext) => _StockEditorSheet(item: item),
  );
}

class _StockEditorSheet extends ConsumerStatefulWidget {
  const _StockEditorSheet({required this.item});

  final MenuItemModel item;

  @override
  ConsumerState<_StockEditorSheet> createState() => _StockEditorSheetState();
}

class _StockEditorSheetState extends ConsumerState<_StockEditorSheet> {
  late final TextEditingController _controller;
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: (widget.item.stockQuantity ?? 0).toString(),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int _currentValue() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null || parsed < 0) return 0;
    return parsed;
  }

  void _setValue(int next) {
    final clamped = next < 0 ? 0 : next;
    setState(() {
      _errorText = null;
      _controller.text = '$clamped';
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
    });
  }

  Future<void> _saveTracked() async {
    if (_isSaving) return;
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null || parsed < 0) {
      setState(() => _errorText = 'validation.invalidQuantity'.tr);
      return;
    }
    await _submitStock(parsed);
  }

  Future<void> _submitStock(int? nextQuantity) async {
    setState(() {
      _isSaving = true;
      _errorText = null;
    });
    final ok = await ref
        .read(menuProvider.notifier)
        .adjustItemStock(widget.item.id, nextQuantity);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _isSaving = false);
    final err = ref.read(menuProvider).error ?? 'errors.server'.tr;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(err), backgroundColor: AppColors.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final lowStockThreshold = ref.watch(
      menuProvider.select((s) => s.lowStockThreshold),
    );
    final badge = resolveStockBadgeStyle(
      widget.item,
      isDark: isDark,
      primaryColor: primaryColor,
      lowStockThreshold: lowStockThreshold,
    );
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 20.h + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40.w,
                  height: 4.h,
                  decoration: BoxDecoration(
                    color: isDark ? DarkColors.border : LightColors.border,
                    borderRadius: BorderRadius.circular(999.r),
                  ),
                ),
              ),
              SizedBox(height: 16.h),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'menu.editStockTitle'.tr,
                          style: TextStyle(
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? DarkColors.textPrimary
                                : LightColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 4.h),
                        Text(
                          widget.item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.sp,
                            color: isDark
                                ? DarkColors.textSecondary
                                : LightColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 10.w,
                      vertical: 5.h,
                    ),
                    decoration: BoxDecoration(
                      color: badge.backgroundColor,
                      borderRadius: BorderRadius.circular(999.r),
                      border: Border.all(color: badge.borderColor),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(badge.icon, size: 13.w, color: badge.color),
                        SizedBox(width: 4.w),
                        Text(
                          badge.label,
                          style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w600,
                            color: badge.color,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: 18.h),
              Row(
                children: [
                  IconButton.filledTonal(
                    onPressed: _isSaving
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            _setValue(_currentValue() - 1);
                          },
                    icon: const Icon(Icons.remove_rounded),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      enabled: !_isSaving,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: TextStyle(
                        fontSize: 20.sp,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? DarkColors.textPrimary
                            : LightColors.textPrimary,
                      ),
                      onChanged: (_) {
                        if (_errorText != null) {
                          setState(() => _errorText = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'menu.stockQuantity'.tr,
                        errorText: _errorText,
                        filled: true,
                        fillColor: isDark
                            ? DarkColors.background
                            : LightColors.background,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 12.w),
                  IconButton.filledTonal(
                    onPressed: _isSaving
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            _setValue(_currentValue() + 1);
                          },
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
              SizedBox(height: 14.h),
              Wrap(
                spacing: 8.w,
                runSpacing: 8.h,
                children: [
                  ActionChip(
                    label: Text(
                      'menu.markOutOfStock'.tr,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                        color: AppColors.error,
                      ),
                    ),
                    onPressed: _isSaving ? null : () => _setValue(0),
                  ),
                  for (final delta in const [5, 10, 25, 50])
                    ActionChip(
                      label: Text(
                        '+$delta',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: _isSaving
                          ? null
                          : () => _setValue(_currentValue() + delta),
                    ),
                ],
              ),
              SizedBox(height: 20.h),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _isSaving ? null : () => _submitStock(null),
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.symmetric(vertical: 13.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                      ),
                      child: Text('menu.setUnlimited'.tr),
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: FilledButton(
                      onPressed: _isSaving ? null : _saveTracked,
                      style: FilledButton.styleFrom(
                        backgroundColor: primaryColor,
                        padding: EdgeInsets.symmetric(vertical: 13.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text('menu.updateStock'.tr),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
