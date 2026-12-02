import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/routes.dart';
import '../../../../core/i18n/i18n.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/theme/theme.dart';
import '../../../notifications/application/notification_settings_notifier.dart';
import '../../../tour/application/tour_notifier.dart';
import '../../../tour/application/tour_state.dart';

/// Settings screen
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(translationsLoadedProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final themeMode = ref.watch(themeProvider);
    final accentColor = ref.watch(accentColorProvider);
    final notificationSettings = ref.watch(notificationSettingsProvider);

    return Scaffold(
      backgroundColor: isDark ? DarkColors.background : LightColors.background,
      appBar: AppBar(
        title: Text('settings.title'.tr),
        backgroundColor: isDark
            ? DarkColors.background
            : LightColors.background,
        elevation: 0,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Breakpoints.maxContentWidth,
          ),
          child: ListView(
        children: [
          _SettingsTile(
            icon: Icons.palette_outlined,
            title: 'settings.appearance'.tr,
            subtitle: themeMode == AppThemeMode.dark
                ? 'settings.darkMode'.tr
                : (themeMode == AppThemeMode.light
                      ? 'settings.lightMode'.tr
                      : 'settings.systemMode'.tr),
            onTap: () => _showThemeDialog(context, ref, themeMode),
            isDark: isDark,
          ),
          _AccentColorTile(
            title: 'settings.accentColor'.tr,
            currentColor: accentColor,
            onTap: () => _showAccentColorDialog(context, ref, accentColor),
            isDark: isDark,
          ),
          _SettingsTile(
            icon: Icons.language_outlined,
            title: 'settings.language'.tr,
            subtitle: ref.watch(localeProvider).languageCode.toUpperCase(),
            onTap: () => context.push(Routes.language),
            isDark: isDark,
          ),
          _SettingsTile(
            icon: Icons.notifications_outlined,
            title: 'settings.notifications'.tr,
            subtitle: 'notifications.repeatCountValue'.trParams({
              'count': notificationSettings.orderAlertRepeatCount.toString(),
            }),
            onTap: () => context.push(Routes.notificationSettings),
            isDark: isDark,
          ),
          const Divider(height: 32),
          _SettingsTile(
            icon: Icons.tour_outlined,
            title: 'settings.appTour'.tr,
            subtitle: 'settings.appTourSubtitle'.tr,
            onTap: () => _showTourSelectionDialog(context, ref),
            isDark: isDark,
          ),
          _SettingsTile(
            icon: Icons.help_center_outlined,
            title: 'settings.howTo'.tr,
            subtitle: 'settings.howToSubtitle'.tr,
            onTap: () {
              // TODO: Navigate to documentation when implemented
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('settings.documentationComingSoon'.tr)),
              );
            },
            isDark: isDark,
          ),
          const Divider(height: 32),
          _SettingsTile(
            icon: Icons.help_outline,
            title: 'settings.helpSupport'.tr,
            onTap: () => context.push(Routes.help),
            isDark: isDark,
          ),
          _SettingsTile(
            icon: Icons.info_outline,
            title: 'settings.about'.tr,
            onTap: () => context.push(Routes.about),
            isDark: isDark,
          ),
        ],
      ),
        ),
      ),
    );
  }

  void _showThemeDialog(
    BuildContext context,
    WidgetRef ref,
    AppThemeMode current,
  ) {
    showDialog(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('settings.theme'.tr),
        children: [
          SimpleDialogOption(
            onPressed: () {
              ref.read(themeProvider.notifier).setTheme(AppThemeMode.light);
              Navigator.pop(context);
            },
            child: Row(
              children: [
                Icon(
                  current == AppThemeMode.light
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Text('settings.lightMode'.tr),
              ],
            ),
          ),
          SimpleDialogOption(
            onPressed: () {
              ref.read(themeProvider.notifier).setTheme(AppThemeMode.dark);
              Navigator.pop(context);
            },
            child: Row(
              children: [
                Icon(
                  current == AppThemeMode.dark
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Text('settings.darkMode'.tr),
              ],
            ),
          ),
          SimpleDialogOption(
            onPressed: () {
              ref.read(themeProvider.notifier).setTheme(AppThemeMode.system);
              Navigator.pop(context);
            },
            child: Row(
              children: [
                Icon(
                  current == AppThemeMode.system
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Text('settings.systemMode'.tr),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showAccentColorDialog(
    BuildContext context,
    WidgetRef ref,
    AccentColor current,
  ) {
    showDialog(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('settings.accentColor'.tr),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: AppColors.presetAccentColors.map((accent) {
                final isSelected = accent.name == current.name;
                return GestureDetector(
                  onTap: () {
                    ref.read(accentColorProvider.notifier).setAccentColor(accent);
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: accent.color,
                      shape: BoxShape.circle,
                      border: isSelected
                          ? Border.all(
                              color: Theme.of(context).brightness == Brightness.dark
                                  ? Colors.white
                                  : Colors.black,
                              width: 3,
                            )
                          : null,
                      boxShadow: [
                        BoxShadow(
                          color: accent.color.withValues(alpha: 0.4),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: isSelected
                        ? const Icon(Icons.check, color: Colors.white, size: 24)
                        : null,
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

void _showTourSelectionDialog(BuildContext context, WidgetRef ref) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  showDialog(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text('settings.selectTour'.tr),
      children: [
        SimpleDialogOption(
          onPressed: () {
            Navigator.pop(context);
            final router = GoRouter.of(context);
            ref.read(tourProvider.notifier).setRouter(router);
            ref.read(tourProvider.notifier).startTour(TourType.fullApp);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'settings.fullAppTour'.tr,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'settings.fullAppTourDesc'.tr,
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        SimpleDialogOption(
          onPressed: () {
            Navigator.pop(context);
            final router = GoRouter.of(context);
            ref.read(tourProvider.notifier).setRouter(router);
            ref.read(tourProvider.notifier).startTour(TourType.ordersQuick);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'settings.ordersQuickTour'.tr,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'settings.ordersQuickTourDesc'.tr,
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        SimpleDialogOption(
          onPressed: () {
            Navigator.pop(context);
            final router = GoRouter.of(context);
            ref.read(tourProvider.notifier).setRouter(router);
            ref.read(tourProvider.notifier).startTour(TourType.menuQuick);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'settings.menuQuickTour'.tr,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'settings.menuQuickTourDesc'.tr,
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _AccentColorTile extends StatelessWidget {
  const _AccentColorTile({
    required this.title,
    required this.currentColor,
    required this.onTap,
    required this.isDark,
  });

  final String title;
  final AccentColor currentColor;
  final VoidCallback onTap;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: currentColor.color,
          shape: BoxShape.circle,
        ),
      ),
      title: Text(title),
      subtitle: Text('settings.accentColor_${currentColor.name}'.tr),
      trailing: Icon(
        Icons.chevron_right,
        color: isDark ? DarkColors.textTertiary : LightColors.textTertiary,
      ),
      onTap: onTap,
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    required this.isDark,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(
        icon,
        color: isDark ? DarkColors.textSecondary : LightColors.textSecondary,
      ),
      title: Text(title),
      subtitle: subtitle != null ? Text(subtitle!) : null,
      trailing: Icon(
        Icons.chevron_right,
        color: isDark ? DarkColors.textTertiary : LightColors.textTertiary,
      ),
      onTap: onTap,
    );
  }
}
