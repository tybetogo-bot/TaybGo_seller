import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/i18n/i18n.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/dialogs/unsaved_changes_dialog.dart';
import '../../../restaurant/application/restaurant_state.dart';
import '../../../restaurant/data/models/restaurant_model.dart';
import '../../../tour/utils/tour_keys.dart';
import '../../application/menu_notifier.dart';
import '../../data/models/menu_item_model.dart';
import '../widgets/ingredient_chips.dart';
import '../widgets/image_picker_widget.dart';
import '../utils/menu_delete_error.dart';

/// Add/Edit menu item screen with full functionality
class AddMenuItemScreen extends ConsumerStatefulWidget {
  const AddMenuItemScreen({super.key, this.itemId});

  final String? itemId;

  @override
  ConsumerState<AddMenuItemScreen> createState() => _AddMenuItemScreenState();
}

class _AddMenuItemScreenState extends ConsumerState<AddMenuItemScreen>
    with UnsavedChangesMixin {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _prepTimeController = TextEditingController();
  final _stockController = TextEditingController();

  String? _selectedCategoryId;
  bool _isAvailable = true;
  bool _trackStock = false;
  bool _isLoading = false;
  bool _isUploadingImage = false;
  List<String> _ingredients = [];
  List<CustomizationOption> _customizations = [];
  String? _imageUrl;
  bool _initialDataLoaded = false;

  bool get _isEditing => widget.itemId != null;

  @override
  void initState() {
    super.initState();
    _setupChangeListeners();
    if (_isEditing) {
      _loadExistingItem();
    } else {
      _initialDataLoaded = true;
    }
  }

  void _setupChangeListeners() {
    void onChange() {
      if (_initialDataLoaded) markAsChanged();
    }

    _nameController.addListener(onChange);
    _descriptionController.addListener(onChange);
    _priceController.addListener(onChange);
    _prepTimeController.addListener(onChange);
    _stockController.addListener(onChange);
  }

  void _loadExistingItem() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final item = ref.read(menuProvider.notifier).getItemById(widget.itemId!);
      if (item != null) {
        setState(() {
          _nameController.text = item.name;
          _descriptionController.text = item.description ?? '';
          _priceController.text = item.price.toStringAsFixed(2);
          _prepTimeController.text = item.preparationTime.toString();
          _stockController.text = item.stockQuantity?.toString() ?? '';
          _trackStock = item.stockQuantity != null;
          _selectedCategoryId = item.categoryId;
          _isAvailable = item.isAvailable;
          _ingredients = List.from(item.ingredients);
          _customizations = List.from(item.customizations);
          _imageUrl = item.imageUrl;
          _initialDataLoaded = true;
        });
      } else {
        _initialDataLoaded = true;
      }
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _prepTimeController.dispose();
    _stockController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(translationsLoadedProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final menuState = ref.watch(menuProvider);
    final categories = menuState.categories;
    final isGeneralMarket =
        ref.watch(selectedRestaurantProvider)?.isGeneralMarket == true;

    // Set default category if not selected
    if (_selectedCategoryId == null && categories.isNotEmpty) {
      _selectedCategoryId = categories.first.id;
    }

    return buildWithUnsavedChangesGuard(
      child: Scaffold(
        backgroundColor: isDark
            ? DarkColors.background
            : LightColors.background,
        appBar: AppBar(
          title: Text(
            isGeneralMarket
                ? (_isEditing ? 'menu.editProduct'.tr : 'menu.addProduct'.tr)
                : (_isEditing ? 'menu.editItem'.tr : 'menu.addItem'.tr),
          ),
          backgroundColor: isDark
              ? DarkColors.background
              : LightColors.background,
          elevation: 0,
          actions: [
            if (_isEditing)
              IconButton(
                icon: Icon(Icons.delete_outline, color: AppColors.error),
                onPressed: _isLoading ? null : _showDeleteDialog,
              ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: Breakpoints.maxContentWidth,
            ),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: EdgeInsets.all(16.w),
                children: [
                  // Image picker section
                  ImagePickerWidget(
                    initialImageUrl: _imageUrl,
                    onImageUploaded: (url) {
                      setState(() => _imageUrl = url);
                      if (_initialDataLoaded) markAsChanged();
                    },
                    onImageRemoved: () {
                      setState(() => _imageUrl = null);
                      if (_initialDataLoaded) markAsChanged();
                    },
                    onUploadStateChanged: (isUploading) {
                      setState(() => _isUploadingImage = isUploading);
                    },
                  ),
                  SizedBox(height: 24.h),

                  // Basic info section
                  KeyedSubtree(
                    key: TourKeys.menuItemFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionTitle(
                          'menu.basicInfo'.tr,
                          Icons.info_outline,
                          isDark,
                        ),
                        SizedBox(height: 12.h),

                        // Name field
                        TextFormField(
                          controller: _nameController,
                          decoration: _inputDecoration(
                            'menu.itemName'.tr,
                            isDark,
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'validation.required'.tr;
                            }
                            return null;
                          },
                        ),
                        SizedBox(height: 16.h),

                        // Description field
                        TextFormField(
                          controller: _descriptionController,
                          maxLines: 3,
                          decoration: _inputDecoration(
                            'menu.description'.tr,
                            isDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // Price and Prep Time row
                  KeyedSubtree(
                    key: TourKeys.menuItemPricingKey,
                    child: Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _priceController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: _inputDecoration(
                              'menu.price'.tr,
                              isDark,
                              prefix: '€ ',
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'validation.required'.tr;
                              }
                              if (double.tryParse(value) == null) {
                                return 'validation.invalidPrice'.tr;
                              }
                              return null;
                            },
                          ),
                        ),
                        SizedBox(width: 16.w),
                        Expanded(
                          child: TextFormField(
                            controller: _prepTimeController,
                            keyboardType: TextInputType.number,
                            decoration: _inputDecoration(
                              isGeneralMarket
                                  ? 'menu.packingTimeOptional'.tr
                                  : 'menu.preparationTime'.tr,
                              isDark,
                              suffix: ' min',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 16.h),

                  // Category dropdown
                  DropdownButtonFormField<String>(
                    initialValue: _selectedCategoryId,
                    decoration: _inputDecoration('menu.category'.tr, isDark),
                    items: categories
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.name),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedCategoryId = value);
                        if (_initialDataLoaded) markAsChanged();
                      }
                    },
                  ),
                  if (isGeneralMarket || _trackStock) ...[
                    SizedBox(height: 16.h),
                    Container(
                      padding: EdgeInsets.all(14.w),
                      decoration: BoxDecoration(
                        color: isDark
                            ? DarkColors.surface
                            : LightColors.surface,
                        borderRadius: BorderRadius.circular(14.r),
                        border: Border.all(
                          color: isDark
                              ? DarkColors.border
                              : LightColors.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.inventory_2_outlined,
                                size: 20.w,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              SizedBox(width: 10.w),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'menu.trackStock'.tr,
                                      style: TextStyle(
                                        fontSize: 15.sp,
                                        fontWeight: FontWeight.w600,
                                        color: isDark
                                            ? DarkColors.textPrimary
                                            : LightColors.textPrimary,
                                      ),
                                    ),
                                    SizedBox(height: 2.h),
                                    Text(
                                      'menu.trackStockHelper'.tr,
                                      style: TextStyle(
                                        fontSize: 11.5.sp,
                                        color: isDark
                                            ? DarkColors.textSecondary
                                            : LightColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch.adaptive(
                                value: _trackStock,
                                activeThumbColor:
                                    Theme.of(context).colorScheme.primary,
                                onChanged: (value) {
                                  setState(() {
                                    _trackStock = value;
                                    if (!value) {
                                      _stockController.clear();
                                    }
                                  });
                                  if (_initialDataLoaded) markAsChanged();
                                },
                              ),
                            ],
                          ),
                          if (_trackStock) ...[
                            SizedBox(height: 14.h),
                            TextFormField(
                              controller: _stockController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: _inputDecoration(
                                'menu.stockQuantity'.tr,
                                isDark,
                              ),
                              validator: (value) {
                                if (!_trackStock) return null;
                                final text = (value ?? '').trim();
                                final parsed = int.tryParse(text);
                                if (parsed == null || parsed < 0) {
                                  return 'validation.invalidQuantity'.tr;
                                }
                                return null;
                              },
                            ),
                            SizedBox(height: 10.h),
                            Wrap(
                              spacing: 8.w,
                              runSpacing: 6.h,
                              children: [
                                for (final preset in const [0, 10, 25, 50, 100])
                                  ActionChip(
                                    label: Text('$preset'),
                                    onPressed: () {
                                      setState(() {
                                        _stockController.text = '$preset';
                                      });
                                      if (_initialDataLoaded) markAsChanged();
                                    },
                                  ),
                              ],
                            ),
                            if (_isAvailable &&
                                (int.tryParse(_stockController.text.trim()) ??
                                        -1) ==
                                    0) ...[
                              SizedBox(height: 12.h),
                              Container(
                                key: const ValueKey(
                                  'edit-item-zero-stock-available-warning',
                                ),
                                width: double.infinity,
                                padding: EdgeInsets.all(10.w),
                                decoration: BoxDecoration(
                                  color: AppColors.error.withValues(
                                    alpha: isDark ? 0.16 : 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(10.r),
                                  border: Border.all(
                                    color: AppColors.error.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'menu.zeroStockStillAvailableWarning'.tr,
                                      style: TextStyle(
                                        fontSize: 12.sp,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.error,
                                      ),
                                    ),
                                    SizedBox(height: 8.h),
                                    Wrap(
                                      spacing: 8.w,
                                      runSpacing: 6.h,
                                      children: [
                                        FilledButton.tonalIcon(
                                          onPressed: () {
                                            setState(() {
                                              _stockController.text = '10';
                                            });
                                            if (_initialDataLoaded) {
                                              markAsChanged();
                                            }
                                          },
                                          icon: Icon(
                                            Icons.add_rounded,
                                            size: 16.w,
                                          ),
                                          label: Text(
                                            'menu.quickRestockTen'.tr,
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () {
                                            setState(() {
                                              _isAvailable = false;
                                            });
                                            if (_initialDataLoaded) {
                                              markAsChanged();
                                            }
                                          },
                                          icon: Icon(
                                            Icons.visibility_off,
                                            size: 16.w,
                                          ),
                                          label: Text(
                                            'menuItem.markUnavailable'.tr,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ] else ...[
                            SizedBox(height: 10.h),
                            Text(
                              'menu.stockUntrackedNote'.tr,
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                color: isDark
                                    ? DarkColors.textSecondary
                                    : LightColors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: 24.h),

                  // Availability toggle
                  _buildAvailabilityToggle(isDark),
                  SizedBox(height: 24.h),

                  // Ingredients section
                  if (isGeneralMarket)
                    Theme(
                      data: Theme.of(context).copyWith(
                        dividerColor: Colors.transparent,
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: isDark
                              ? DarkColors.surface
                              : LightColors.surface,
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                        child: ExpansionTile(
                          initiallyExpanded: _ingredients.isNotEmpty,
                          tilePadding: EdgeInsets.symmetric(horizontal: 14.w),
                          childrenPadding: EdgeInsets.fromLTRB(
                            14.w,
                            0,
                            14.w,
                            14.h,
                          ),
                          title: Text(
                            'menu.ingredientsOptional'.tr,
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? DarkColors.textPrimary
                                  : LightColors.textPrimary,
                            ),
                          ),
                          children: [
                            IngredientChips(
                              ingredients: _ingredients,
                              onChanged: (ingredients) {
                                setState(() => _ingredients = ingredients);
                                if (_initialDataLoaded) markAsChanged();
                              },
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    IngredientChips(
                      ingredients: _ingredients,
                      onChanged: (ingredients) {
                        setState(() => _ingredients = ingredients);
                        if (_initialDataLoaded) markAsChanged();
                      },
                    ),
                  SizedBox(height: 32.h),

                  // TODO: Customizations section - hidden for now
                  // CustomizationEditor(
                  //   customizations: _customizations,
                  //   onChanged: (customizations) =>
                  //       setState(() => _customizations = customizations),
                  // ),

                  // Save button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: (_isLoading || _isUploadingImage)
                          ? null
                          : _saveItem,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        padding: EdgeInsets.symmetric(vertical: 16.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                      ),
                      child: _isLoading
                          ? SizedBox(
                              height: 20.h,
                              width: 20.h,
                              child: const CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : Text(
                              _isEditing
                                  ? 'common.save'.tr
                                  : (isGeneralMarket
                                        ? 'menu.addProduct'.tr
                                        : 'menu.addItem'.tr),
                              style: TextStyle(
                                fontSize: 16.sp,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                  SizedBox(height: 24.h),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, IconData icon, bool isDark) {
    return Row(
      children: [
        Icon(
          icon,
          size: 20.w,
          color: isDark ? DarkColors.textSecondary : LightColors.textSecondary,
        ),
        SizedBox(width: 8.w),
        Text(
          title,
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w600,
            color: isDark ? DarkColors.textPrimary : LightColors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildAvailabilityToggle(bool isDark) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
      decoration: BoxDecoration(
        color: isDark ? DarkColors.surface : LightColors.surface,
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(
                _isAvailable ? Icons.check_circle : Icons.cancel,
                color: _isAvailable ? AppColors.success : AppColors.error,
                size: 20.w,
              ),
              SizedBox(width: 12.w),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'menu.availability'.tr,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w500,
                      color: isDark
                          ? DarkColors.textPrimary
                          : LightColors.textPrimary,
                    ),
                  ),
                  Text(
                    _isAvailable
                        ? 'menu.availableForOrdering'.tr
                        : 'menu.hiddenFromCustomers'.tr,
                    style: TextStyle(
                      fontSize: 12.sp,
                      color: isDark
                          ? DarkColors.textTertiary
                          : LightColors.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Switch.adaptive(
            value: _isAvailable,
            activeThumbColor: AppColors.success,
            onChanged: (value) {
              setState(() => _isAvailable = value);
              if (_initialDataLoaded) markAsChanged();
            },
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(
    String label,
    bool isDark, {
    String? prefix,
    String? suffix,
  }) {
    return InputDecoration(
      labelText: label,
      prefixText: prefix,
      suffixText: suffix,
      filled: true,
      fillColor: isDark ? DarkColors.surface : LightColors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.r),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.r),
        borderSide: BorderSide(
          color: isDark ? DarkColors.border : LightColors.border,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12.r),
        borderSide: BorderSide(
          color: Theme.of(context).colorScheme.primary,
          width: 2,
        ),
      ),
    );
  }

  Future<void> _saveItem() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedCategoryId == null) return;

    setState(() => _isLoading = true);

    final item = MenuItemModel(
      id: widget.itemId ?? '',
      name: _nameController.text.trim(),
      description: _descriptionController.text.trim().isEmpty
          ? null
          : _descriptionController.text.trim(),
      price: double.parse(_priceController.text),
      categoryId: _selectedCategoryId!,
      ingredients: _ingredients,
      customizations: _customizations,
      isAvailable: _isAvailable,
      stockQuantity: _trackStock
          ? int.tryParse(_stockController.text.trim())
          : null,
      preparationTime: int.tryParse(_prepTimeController.text) ?? 0,
      imageUrl: _imageUrl,
    );

    try {
      if (_isEditing) {
        await ref.read(menuProvider.notifier).updateItem(item);
      } else {
        await ref.read(menuProvider.notifier).addItem(item);
      }

      // Check if the operation resulted in an error
      final menuState = ref.read(menuProvider);
      if (menuState.error != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${"common.error".tr}: ${menuState.error}'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      if (mounted) {
        markAsSaved();
        context.pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isEditing ? 'menu.itemUpdated'.tr : 'menu.itemAdded'.tr,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('${"common.error".tr}: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _showDeleteDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.warning_amber_rounded,
          color: AppColors.warning,
          size: 32.w,
        ),
        title: Text('menu.deleteItemTitle'.tr),
        content: Text('menu.deleteItemWarning'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('common.cancel'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'menu.deleteItemConfirm'.tr,
              style: TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isLoading = true);
    final failure = await ref
        .read(menuProvider.notifier)
        .deleteItem(widget.itemId!);

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (failure != null) {
      debugPrint(
        'Delete menu item failed (${failure.statusCode}): ${failure.message}',
      );
      await _showDeleteFailureDialog(failure);
      return;
    }

    markAsSaved();
    context.pop();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('menu.itemDeleted'.tr)));
  }

  Future<void> _showDeleteFailureDialog(Failure failure) async {
    final isWarning = isMenuDeleteWarning(failure);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          isWarning ? Icons.info_outline_rounded : Icons.error_outline_rounded,
          color: isWarning ? AppColors.warning : AppColors.error,
          size: 32.w,
        ),
        title: Text(menuDeleteFailureTitle(failure)),
        content: Text(menuDeleteFailureMessage(failure)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('common.ok'.tr),
          ),
        ],
      ),
    );
  }
}
