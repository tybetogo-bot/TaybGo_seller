import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/constants.dart';
import '../../core/i18n/i18n.dart';
import '../../core/responsive/responsive.dart';
import '../../core/services/location_permission_service.dart';
import '../../core/services/push_notification_service.dart';
import '../../core/services/session_lifecycle.dart';
import '../../core/theme/theme.dart';
import '../../features/auth/application/auth_state.dart';
import '../../features/notifications/application/notifications_notifier.dart';
import '../../features/orders/application/orders_notifier.dart';
import '../../features/orders/presentation/widgets/incoming_order_alert.dart';
import '../../features/profile/application/user_profile_notifier.dart';
import '../../features/restaurant/application/restaurant_state.dart';
import '../../features/restaurant/data/models/restaurant_model.dart';
import '../../features/tour/utils/tour_keys.dart';
import '../../shared/widgets/location_warning_banner.dart';
import '../router/routes.dart';

/// Main shell.
///
/// Layout reorganizes by form factor:
/// - **Phone**: bottom navigation bar (the original layout)
/// - **Tablet**: compact icon-only [NavigationRail] on the leading edge
/// - **Desktop**: extended [NavigationRail] with labels
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell>
    with WidgetsBindingObserver {
  bool _locationRequestScheduled = false;
  late final int _generation;
  bool get _current =>
      mounted && SessionLifecycle.instance.isAuthenticated(_generation);
  late final void Function(RemoteMessage message) _foregroundMessageHandler;
  late final NotificationsPollingNotifier _notificationsPollingNotifier;

  @override
  void initState() {
    super.initState();
    _generation = SessionLifecycle.instance.generation;
    _notificationsPollingNotifier = ref.read(
      notificationsPollingProvider.notifier,
    );
    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _startNotificationsPolling();
    });

    // Refresh in-app notifications when a push arrives in the foreground.
    _foregroundMessageHandler = (message) {
      if (!_current) return;
      ref.read(notificationsProvider.notifier).refresh();

      final notificationType = message.data['type']
          ?.toString()
          .trim()
          .toLowerCase();
      if (notificationType == 'support_message_from_staff' ||
          notificationType == 'support_ticket_updated') {
        _showSupportNotificationBanner(message);
      }

      const orderRefreshPushTypes = <String>{
        'new_order',
        'new-order',
        'order_created',
        'order-created',
        'order_change_applied',
        'order_change_cancelled_order',
        'order_change_declined',
        'order_change_expired',
        'order_change_payment_required',
        'order_change_updated',
      };
      if (notificationType != null &&
          orderRefreshPushTypes.contains(notificationType)) {
        // The alert host compares the refreshed snapshot with its baseline, so
        // only a genuinely new pending order opens the full-screen experience.
        unawaited(ref.read(ordersProvider.notifier).refreshOrders());
      }
    };
    PushNotificationService.instance.onForegroundMessage =
        _foregroundMessageHandler;
  }

  void _startNotificationsPolling() {
    if (!_current) return;
    ref.read(notificationsPollingProvider.notifier).start();
    unawaited(ref.read(notificationsProvider.notifier).refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startNotificationsPolling();
      return;
    }

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ref.read(notificationsPollingProvider.notifier).stop();
    }
  }

  void _showSupportNotificationBanner(RemoteMessage message) {
    if (!mounted) return;

    final title = message.notification?.title?.trim();
    final body = message.notification?.body?.trim();
    final displayTitle = title == null || title.isEmpty
        ? 'notifications.title'.tr
        : title;
    final displayBody = body == null || body.isEmpty ? null : body;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (displayBody != null)
                Text(displayBody, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ),
          action: SnackBarAction(
            label: 'common.open'.tr,
            onPressed: () => _openNotificationTarget(message.data),
          ),
          duration: const Duration(seconds: 8),
        ),
      );
  }

  void _openNotificationTarget(Map<String, dynamic> data) {
    if (!_current) return;
    final notificationType = data['type']?.toString().trim().toLowerCase();
    final ticketId = _asInt(data['ticket_id'] ?? data['ticketId']);
    final messageId = _asInt(data['message_id'] ?? data['messageId']);

    if ((notificationType == 'support_message_from_staff' ||
            notificationType == 'support_ticket_updated') &&
        ticketId != null) {
      context.go(
        Routes.supportTicketDetailNotificationPath(
          ticketId.toString(),
          messageId: messageId,
        ),
      );
      unawaited(
        ref.read(notificationsProvider.notifier).markPushTargetAsRead(data),
      );
      return;
    }

    context.go(Routes.notifications);
  }

  Future<void> _requestLocationPermissionAfterLogin() async {
    final autoRequestNotifier = ref.read(
      locationPermissionAutoRequestProvider.notifier,
    );

    if (ref.read(locationPermissionAutoRequestProvider) !=
        LocationPermissionAutoRequestState.pending) {
      _locationRequestScheduled = false;
      return;
    }

    autoRequestNotifier.markRequesting();

    try {
      await ref
          .read(locationPermissionProvider.notifier)
          .requestPermissionIfNeeded();
    } finally {
      if (_current) autoRequestNotifier.clear();
      _locationRequestScheduled = false;
    }
  }

  @override
  void dispose() {
    if (PushNotificationService.instance.onForegroundMessage ==
        _foregroundMessageHandler) {
      PushNotificationService.instance.onForegroundMessage = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    _notificationsPollingNotifier.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watch the FCM token provider to trigger token retrieval & backend
    // registration whenever the main shell is active.
    final fcmState = ref.watch(fcmTokenProvider);
    final autoRequestState = ref.watch(locationPermissionAutoRequestProvider);

    debugPrint('[MainShell] FCM ready: ${fcmState.hasValue}');

    if (autoRequestState == LocationPermissionAutoRequestState.pending &&
        !_locationRequestScheduled) {
      _locationRequestScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _requestLocationPermissionAfterLogin();
        }
      });
    }

    final formFactor = context.formFactor;
    final useRail = formFactor != FormFactor.phone;
    final extended = formFactor == FormFactor.desktop;

    final shell = useRail
        ? Scaffold(
            body: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  _AppNavigationRail(extended: extended),
                  const VerticalDivider(thickness: 1, width: 1),
                  Expanded(
                    child: Column(
                      children: [
                        const LocationWarningBanner(),
                        Expanded(child: widget.child),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          )
        : Scaffold(
            // Phone layout: keep the original bottom-navigation shell.
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  const LocationWarningBanner(),
                  Expanded(child: widget.child),
                ],
              ),
            ),
            bottomNavigationBar: const AppBottomNavBar(),
          );

    return IncomingOrderAlertHost(
      child: MandatoryEmailGateWrapper(child: shell),
    );
  }
}

/// Enforces the mandatory email capture overlay across authenticated routes.
class MandatoryEmailGateWrapper extends ConsumerWidget {
  const MandatoryEmailGateWrapper({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final needsEmail = ref.watch(
      userProfileProvider.select((state) => state.profile?.needsEmail == true),
    );

    return Stack(
      children: [child, if (needsEmail) const MandatoryEmailGateOverlay()],
    );
  }
}

@visibleForTesting
class MandatoryEmailGateOverlay extends ConsumerStatefulWidget {
  const MandatoryEmailGateOverlay({super.key});

  @override
  ConsumerState<MandatoryEmailGateOverlay> createState() =>
      _MandatoryEmailGateOverlayState();
}

class _MandatoryEmailGateOverlayState
    extends ConsumerState<MandatoryEmailGateOverlay> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _submitting = false;
  bool _loggingOut = false;
  String? _errorText;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    if (_submitting || _loggingOut) return;
    setState(() => _loggingOut = true);
    try {
      await ref.read(authProvider.notifier).logout();
      if (mounted) {
        GoRouter.maybeOf(context)?.go(Routes.login);
      }
    } finally {
      if (mounted) {
        setState(() => _loggingOut = false);
      }
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!_formKey.currentState!.validate()) return;
    final normalized = ValidationPatterns.normalizeEmail(_emailController.text);
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    final ok = await ref
        .read(userProfileProvider.notifier)
        .updateProfile(email: normalized);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _submitting = false;
        _errorText =
            ref.read(userProfileProvider).error ?? 'validation.invalidEmail'.tr;
      });
      return;
    }
    setState(() => _submitting = false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return PopScope(
      canPop: false,
      child: Material(
        color: Colors.black.withValues(alpha: 0.6),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                top: 16.h,
                bottom: 16.h + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 420.w),
                child: Card(
                  margin: EdgeInsets.symmetric(horizontal: 20.w),
                  color: isDark ? DarkColors.surface : LightColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18.r),
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(20.w),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Icon(
                            Icons.mark_email_unread_outlined,
                            size: 36.w,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          SizedBox(height: 12.h),
                          Text(
                            'auth.emailGateTitle'.tr,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? DarkColors.textPrimary
                                  : LightColors.textPrimary,
                            ),
                          ),
                          SizedBox(height: 6.h),
                          Text(
                            'auth.emailGateSubtitle'.tr,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.sp,
                              color: isDark
                                  ? DarkColors.textSecondary
                                  : LightColors.textSecondary,
                            ),
                          ),
                          SizedBox(height: 16.h),
                          TextFormField(
                            key: const Key('seller-email-gate-input'),
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            decoration: InputDecoration(
                              labelText: 'auth.email'.tr,
                              border: const OutlineInputBorder(),
                              prefixIcon: const Icon(Icons.email_outlined),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'validation.required'.tr;
                              }
                              final normalized =
                                  ValidationPatterns.normalizeEmail(value);
                              if (!ValidationPatterns.email.hasMatch(
                                normalized,
                              )) {
                                return 'validation.invalidEmail'.tr;
                              }
                              return null;
                            },
                          ),
                          if (_errorText != null) ...[
                            SizedBox(height: 8.h),
                            Text(
                              _errorText!,
                              style: TextStyle(
                                fontSize: 12.sp,
                                color: AppColors.error,
                              ),
                            ),
                          ],
                          SizedBox(height: 16.h),
                          FilledButton(
                            key: const Key('seller-email-gate-submit'),
                            onPressed: (_submitting || _loggingOut)
                                ? null
                                : _submit,
                            child: _submitting
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text('common.save'.tr),
                          ),
                          SizedBox(height: 8.h),
                          TextButton(
                            key: const Key('seller-email-gate-logout'),
                            onPressed: (_submitting || _loggingOut)
                                ? null
                                : _logout,
                            child: _loggingOut
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text('pendingReview.logout'.tr),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

/// Top-level destinations shown in both the bottom nav and side rail.
class _Destination {
  _Destination({
    required this.iconData,
    required this.activeIconData,
    required this.labelKey,
    required this.route,
    this.tourKey,
  });

  final IconData iconData;
  final IconData activeIconData;
  final String labelKey;
  final String route;
  final Key? tourKey;
}

final List<_Destination> _destinations = [
  _Destination(
    iconData: Icons.home_outlined,
    activeIconData: Icons.home_rounded,
    labelKey: 'navigation.home',
    route: Routes.home,
    tourKey: TourKeys.homeBottomNavKey,
  ),
  _Destination(
    iconData: Icons.receipt_long_outlined,
    activeIconData: Icons.receipt_long_rounded,
    labelKey: 'navigation.orders',
    route: Routes.orders,
    tourKey: TourKeys.ordersBottomNavKey,
  ),
  _Destination(
    iconData: Icons.restaurant_menu_outlined,
    activeIconData: Icons.restaurant_menu_rounded,
    labelKey: 'navigation.menu',
    route: Routes.menu,
    tourKey: TourKeys.menuBottomNavKey,
  ),
  _Destination(
    iconData: Icons.person_outline_rounded,
    activeIconData: Icons.person_rounded,
    labelKey: 'navigation.profile',
    route: Routes.profile,
    tourKey: TourKeys.profileBottomNavKey,
  ),
];

int _selectedDestinationIndex(String location) {
  for (var i = 0; i < _destinations.length; i++) {
    if (location.startsWith(_destinations[i].route)) return i;
  }
  return 0;
}

/// Bottom navigation bar (phone layout).
class AppBottomNavBar extends ConsumerWidget {
  const AppBottomNavBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final location = GoRouterState.of(context).uri.toString();

    // Watch translations and store type to rebuild when locale or store changes
    ref.watch(translationsLoadedProvider);
    final isGeneralMarket =
        ref.watch(selectedRestaurantProvider)?.isGeneralMarket == true;

    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? DarkColors.bottomNavBackground
            : LightColors.bottomNavBackground,
        boxShadow: AppShadows.bottomNav,
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 8.h),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (final d in _destinations)
                _NavItem(
                  key: d.tourKey,
                  icon: (d.route == Routes.menu && isGeneralMarket)
                      ? Icons.inventory_2_outlined
                      : d.iconData,
                  activeIcon: (d.route == Routes.menu && isGeneralMarket)
                      ? Icons.inventory_2_rounded
                      : d.activeIconData,
                  label: (d.route == Routes.menu && isGeneralMarket)
                      ? 'navigation.catalog'.tr
                      : d.labelKey.tr,
                  isSelected: location.startsWith(d.route),
                  onTap: () => context.go(d.route),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Side navigation rail (tablet + desktop layouts).
///
/// Uses Material 3 [NavigationRail]. The rail is extended (icon + label
/// inline) on desktop and compact (icon only with tooltips) on tablet.
class _AppNavigationRail extends ConsumerWidget {
  const _AppNavigationRail({required this.extended});

  final bool extended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final location = GoRouterState.of(context).uri.toString();
    final selectedIndex = _selectedDestinationIndex(location);

    // Watch translations and store type to rebuild when locale or store changes
    ref.watch(translationsLoadedProvider);
    final isGeneralMarket =
        ref.watch(selectedRestaurantProvider)?.isGeneralMarket == true;

    final background = isDark
        ? DarkColors.bottomNavBackground
        : LightColors.bottomNavBackground;
    final primary = theme.colorScheme.primary;
    final unselected = isDark
        ? DarkColors.bottomNavInactive
        : LightColors.bottomNavInactive;

    return Material(
      color: background,
      child: SafeArea(
        right: false,
        child: NavigationRail(
          extended: extended,
          minWidth: 72,
          minExtendedWidth: 220,
          backgroundColor: background,
          selectedIndex: selectedIndex,
          onDestinationSelected: (i) => context.go(_destinations[i].route),
          labelType: extended
              ? NavigationRailLabelType.none
              : NavigationRailLabelType.all,
          // Subtle green-tinted indicator pill instead of the dark Material
          // default (which renders as a near-black blob on light backgrounds).
          indicatorColor: primary.withValues(alpha: isDark ? 0.20 : 0.12),
          indicatorShape: const StadiumBorder(),
          selectedIconTheme: IconThemeData(color: primary, size: 26),
          unselectedIconTheme: IconThemeData(color: unselected, size: 24),
          selectedLabelTextStyle: TextStyle(
            color: primary,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
          unselectedLabelTextStyle: TextStyle(
            color: unselected,
            fontWeight: FontWeight.w500,
            fontSize: 13,
          ),
          destinations: [
            for (final d in _destinations)
              NavigationRailDestination(
                icon: Icon(
                  (d.route == Routes.menu && isGeneralMarket)
                      ? Icons.inventory_2_outlined
                      : d.iconData,
                  key: d.tourKey,
                ),
                selectedIcon: Icon(
                  (d.route == Routes.menu && isGeneralMarket)
                      ? Icons.inventory_2_rounded
                      : d.activeIconData,
                ),
                label: Text(
                  (d.route == Routes.menu && isGeneralMarket)
                      ? 'navigation.catalog'.tr
                      : d.labelKey.tr,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    super.key,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final color = isSelected
        ? theme.colorScheme.primary
        : (isDark
              ? DarkColors.bottomNavInactive
              : LightColors.bottomNavInactive);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12.r),
      child: Container(
        constraints: BoxConstraints(maxWidth: 80.w),
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 8.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(isSelected ? activeIcon : icon, color: color, size: 24.w),
            SizedBox(height: 4.h),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.sp,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
