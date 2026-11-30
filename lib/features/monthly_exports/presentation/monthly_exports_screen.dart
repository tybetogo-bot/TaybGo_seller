import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/responsive/responsive.dart';
import '../../../core/theme/theme.dart';
import '../../../shared/widgets/widgets.dart';
import '../application/monthly_exports_notifier.dart';
import '../data/monthly_export_model.dart';

/// Seller Monthly Umsatzbericht PDF statements screen.
class MonthlyExportsScreen extends ConsumerWidget {
  const MonthlyExportsScreen({super.key});

  Future<void> _downloadPdf(
    BuildContext context,
    WidgetRef ref,
    SellerMonthlyExport export,
  ) async {
    final notifier = ref.read(monthlyExportsProvider.notifier);
    final url = await notifier.fetchFreshDownloadUrl(export);
    if (!context.mounted) return;
    if (url == null || url.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('monthlyExports.downloadFailed'.tr),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('monthlyExports.downloadFailed'.tr),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(translationsLoadedProvider);
    final state = ref.watch(monthlyExportsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final now = DateTime.now();
    final readyExports = state.exports.where((e) => e.isReady).toList();
    final totalOrders = readyExports.fold<int>(0, (sum, e) => sum + e.rowCount);
    final totalGross = readyExports.fold<double>(
      0.0,
      (sum, e) => sum + e.grossTotalEur,
    );
    final hasActiveFilter =
        state.selectedYear != null || state.selectedMonth != null;

    InputDecoration dropdownDecoration(String label) {
      return InputDecoration(
        labelText: label,
        filled: true,
        fillColor: isDark ? DarkColors.background : LightColors.background,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12.r),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12.r),
          borderSide: BorderSide(
            color: isDark ? DarkColors.border : LightColors.border,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12.r),
          borderSide: BorderSide(color: primary, width: 1.4),
        ),
      );
    }

    return Scaffold(
      backgroundColor: isDark ? DarkColors.background : LightColors.background,
      appBar: AppBar(
        title: Text('monthlyExports.title'.tr),
        backgroundColor: isDark ? DarkColors.background : LightColors.background,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'common.refresh'.tr,
            onPressed: state.isLoading
                ? null
                : () => ref.read(monthlyExportsProvider.notifier).loadExports(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Breakpoints.maxContentWidth,
          ),
          child: RefreshIndicator(
            onRefresh: () =>
                ref.read(monthlyExportsProvider.notifier).loadExports(),
            child: ListView(
              padding: EdgeInsets.all(16.w),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'monthlyExports.subtitle'.tr,
                        style: TextStyle(
                          fontSize: 13.sp,
                          color: isDark
                              ? DarkColors.textSecondary
                              : LightColors.textSecondary,
                        ),
                      ),
                      SizedBox(height: 12.h),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<int?>(
                              key: ValueKey(
                                'monthly-export-year-${state.selectedYear}',
                              ),
                              isExpanded: true,
                              initialValue: state.selectedYear,
                              decoration:
                                  dropdownDecoration('monthlyExports.year'.tr),
                              items: [
                                DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('common.all'.tr),
                                ),
                                for (var i = 0; i < 4; i++)
                                  DropdownMenuItem<int?>(
                                    value: now.year - i,
                                    child: Text('${now.year - i}'),
                                  ),
                              ],
                              onChanged: (value) {
                                ref
                                    .read(monthlyExportsProvider.notifier)
                                    .loadExports(
                                      year: value,
                                      clearYear: value == null,
                                    );
                              },
                            ),
                          ),
                          SizedBox(width: 12.w),
                          Expanded(
                            child: DropdownButtonFormField<int?>(
                              key: ValueKey(
                                'monthly-export-month-${state.selectedMonth}',
                              ),
                              isExpanded: true,
                              initialValue: state.selectedMonth,
                              decoration:
                                  dropdownDecoration('monthlyExports.month'.tr),
                              items: [
                                DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('common.all'.tr),
                                ),
                                for (var m = 1; m <= 12; m++)
                                  DropdownMenuItem<int?>(
                                    value: m,
                                    child: Text(m.toString().padLeft(2, '0')),
                                  ),
                              ],
                              onChanged: (value) {
                                ref
                                    .read(monthlyExportsProvider.notifier)
                                    .loadExports(
                                      month: value,
                                      clearMonth: value == null,
                                    );
                              },
                            ),
                          ),
                        ],
                      ),
                      if (hasActiveFilter) ...[
                        SizedBox(height: 10.h),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: ActionChip(
                            avatar: const Icon(Icons.clear_rounded, size: 15),
                            label: Text('monthlyExports.clearFilters'.tr),
                            onPressed: () => ref
                                .read(monthlyExportsProvider.notifier)
                                .loadExports(
                                  clearYear: true,
                                  clearMonth: true,
                                ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (readyExports.length > 1) ...[
                  SizedBox(height: 12.h),
                  Row(
                    children: [
                      _SummaryKpiTile(
                        label: 'monthlyExports.statements'.tr,
                        value: '${readyExports.length}',
                        color: primary,
                        isDark: isDark,
                      ),
                      SizedBox(width: 8.w),
                      _SummaryKpiTile(
                        label: 'monthlyExports.orders'.tr,
                        value: '$totalOrders',
                        color: AppColors.info,
                        isDark: isDark,
                      ),
                      SizedBox(width: 8.w),
                      _SummaryKpiTile(
                        label: 'monthlyExports.grossTotal'.tr,
                        value: '€${totalGross.toStringAsFixed(2)}',
                        color: AppColors.success,
                        isDark: isDark,
                      ),
                    ],
                  ),
                ],
                SizedBox(height: 16.h),
                if (state.isLoading && state.exports.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (state.error != null && state.exports.isEmpty)
                  AppCard(
                    child: Column(
                      children: [
                        Text(
                          state.error!,
                          style: TextStyle(color: AppColors.error),
                        ),
                        SizedBox(height: 12.h),
                        OutlinedButton(
                          onPressed: () => ref
                              .read(monthlyExportsProvider.notifier)
                              .loadExports(),
                          child: Text('common.retry'.tr),
                        ),
                      ],
                    ),
                  )
                else if (state.exports.isEmpty)
                  AppCard(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 28.h),
                      child: Column(
                        children: [
                          Icon(
                            Icons.picture_as_pdf_outlined,
                            size: 40.w,
                            color: isDark
                                ? DarkColors.textTertiary
                                : LightColors.textTertiary,
                          ),
                          SizedBox(height: 10.h),
                          Text(
                            'monthlyExports.empty'.tr,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14.sp,
                              color: isDark
                                  ? DarkColors.textSecondary
                                  : LightColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ...state.exports.map(
                    (export) => Padding(
                      padding: EdgeInsets.only(bottom: 12.h),
                      child: _MonthlyExportCard(
                        export: export,
                        isDark: isDark,
                        isDownloading: state.downloadingExportId == export.id,
                        onDownload: export.isReady
                            ? () => _downloadPdf(context, ref, export)
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthlyExportCard extends StatelessWidget {
  const _MonthlyExportCard({
    required this.export,
    required this.isDark,
    required this.isDownloading,
    this.onDownload,
  });

  final SellerMonthlyExport export;
  final bool isDark;
  final bool isDownloading;
  final VoidCallback? onDownload;

  String _localizedStatus(String status) {
    return switch (status.toUpperCase()) {
      'COMPLETED' || 'READY' => 'monthlyExports.statusCompleted'.tr,
      'FAILED' => 'monthlyExports.statusFailed'.tr,
      'PENDING' => 'monthlyExports.statusPending'.tr,
      _ => status,
    };
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final statusColor = export.isReady
        ? AppColors.success
        : (export.isFailed ? AppColors.error : AppColors.warning);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(8.w),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8.r),
                ),
                child: Icon(
                  Icons.picture_as_pdf_rounded,
                  color: primary,
                  size: 20.w,
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      export.periodLabel,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? DarkColors.textPrimary
                            : LightColors.textPrimary,
                      ),
                    ),
                    if (export.restaurantName.isNotEmpty) ...[
                      SizedBox(height: 4.h),
                      Wrap(
                        spacing: 6.w,
                        runSpacing: 4.h,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            export.restaurantName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.sp,
                              color: isDark
                                  ? DarkColors.textSecondary
                                  : LightColors.textSecondary,
                            ),
                          ),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6.w,
                              vertical: 2.h,
                            ),
                            decoration: BoxDecoration(
                              color: export.isGeneralMarket
                                  ? primary.withValues(alpha: 0.1)
                                  : (isDark
                                        ? DarkColors.backgroundTertiary
                                        : LightColors.background),
                              borderRadius: BorderRadius.circular(6.r),
                            ),
                            child: Text(
                              export.isGeneralMarket
                                  ? 'store.typeGeneralMarket'.tr
                                  : 'store.typeRestaurant'.tr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.sp,
                                fontWeight: FontWeight.w600,
                                color: export.isGeneralMarket
                                    ? primary
                                    : (isDark
                                          ? DarkColors.textSecondary
                                          : LightColors.textSecondary),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6.r),
                ),
                child: Text(
                  _localizedStatus(export.status),
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          Wrap(
            spacing: 8.w,
            runSpacing: 6.h,
            children: [
              _ExportMetricChip(
                text: '${export.rowCount} ${'monthlyExports.orders'.tr}',
                color: isDark
                    ? DarkColors.textSecondary
                    : LightColors.textSecondary,
                isDark: isDark,
              ),
              if (export.deliveryCount > 0 || export.pickupCount > 0) ...[
                _ExportMetricChip(
                  text: 'monthlyExports.deliveryOrders'.trParams({
                    'count': '${export.deliveryCount}',
                  }),
                  color: AppColors.info,
                  isDark: isDark,
                ),
                _ExportMetricChip(
                  text: 'monthlyExports.pickupOrders'.trParams({
                    'count': '${export.pickupCount}',
                  }),
                  color: AppColors.info,
                  isDark: isDark,
                ),
              ],
              _ExportMetricChip(
                text: '€${export.grossTotalEur.toStringAsFixed(2)}',
                color: primary,
                highlighted: true,
                isDark: isDark,
              ),
            ],
          ),
          if (export.errorMessage != null &&
              export.errorMessage!.trim().isNotEmpty) ...[
            SizedBox(height: 8.h),
            Text(
              export.errorMessage!,
              style: TextStyle(fontSize: 12.sp, color: AppColors.error),
            ),
          ],
          if (onDownload != null) ...[
            SizedBox(height: 12.h),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: ValueKey('download-monthly-pdf-${export.id}'),
                onPressed: isDownloading ? null : onDownload,
                style: FilledButton.styleFrom(
                  backgroundColor: primary,
                  padding: EdgeInsets.symmetric(vertical: 12.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                ),
                icon: isDownloading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.download_rounded, size: 18),
                label: Text('monthlyExports.downloadPdf'.tr),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryKpiTile extends StatelessWidget {
  const _SummaryKpiTile({
    required this.label,
    required this.value,
    required this.color,
    required this.isDark,
  });

  final String label;
  final String value;
  final Color color;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 10.h),
        decoration: BoxDecoration(
          color: isDark ? DarkColors.surface : LightColors.surface,
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(
            color: (isDark ? DarkColors.border : LightColors.border).withValues(
              alpha: 0.7,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5.sp,
                color: isDark
                    ? DarkColors.textSecondary
                    : LightColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportMetricChip extends StatelessWidget {
  const _ExportMetricChip({
    required this.text,
    required this.color,
    required this.isDark,
    this.highlighted = false,
  });

  final String text;
  final Color color;
  final bool isDark;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 9.w, vertical: 5.h),
      decoration: BoxDecoration(
        color: highlighted
            ? color.withValues(alpha: isDark ? 0.16 : 0.1)
            : (isDark ? DarkColors.background : LightColors.background),
        borderRadius: BorderRadius.circular(8.r),
        border: Border.all(
          color: highlighted
              ? color.withValues(alpha: 0.3)
              : (isDark ? DarkColors.border : LightColors.border).withValues(
                  alpha: 0.6,
                ),
          width: 0.7,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5.sp,
          fontWeight: highlighted ? FontWeight.w700 : FontWeight.w500,
          color: color,
        ),
      ),
    );
  }
}
