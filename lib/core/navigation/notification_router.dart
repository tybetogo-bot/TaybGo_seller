import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router/routes.dart';
import '../../features/menu/application/menu_notifier.dart';
import '../../features/notifications/data/models/notification_model.dart';
import '../../features/orders/application/orders_notifier.dart';

class SellerNotificationTarget {
  const SellerNotificationTarget({
    required this.route,
    this.orderId,
    this.itemId,
    this.ticketId,
    this.messageId,
    this.isOrderEvent = false,
    this.isItemEvent = false,
    this.isSupportEvent = false,
  });

  final String route;
  final String? orderId;
  final String? itemId;
  final String? ticketId;
  final int? messageId;
  final bool isOrderEvent;
  final bool isItemEvent;
  final bool isSupportEvent;
}

String? _normalizeType(dynamic raw) {
  final text = raw?.toString().trim().toLowerCase();
  if (text == null || text.isEmpty) return null;
  return text.replaceAll('-', '_');
}

String? _cleanId(dynamic raw) {
  final text = raw?.toString().trim();
  if (text == null || text.isEmpty) return null;
  return text;
}

int? _cleanInt(dynamic raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString().trim() ?? '');
}

bool shouldRefreshOrdersForNotificationType(String? rawType) {
  final type = _normalizeType(rawType);
  if (type == null) return false;
  return type == 'new_order' ||
      type.startsWith('order_') ||
      type.startsWith('order_change');
}

bool shouldRefreshMenuForNotificationType(String? rawType) {
  final type = _normalizeType(rawType);
  return type == 'item_out_of_stock';
}

SellerNotificationTarget resolveSellerNotificationTarget(
  Map<String, dynamic>? rawData, {
  String? fallbackType,
  bool preferNotificationSupportRoute = true,
}) {
  final data = rawData ?? const <String, dynamic>{};
  final type = _normalizeType(data['type'] ?? fallbackType);
  final orderId = _cleanId(data['order_id'] ?? data['orderId']);
  final itemId = _cleanId(data['item_id'] ?? data['itemId']);
  final ticketId = _cleanId(data['ticket_id'] ?? data['ticketId']);
  final messageId = _cleanInt(data['message_id'] ?? data['messageId']);

  if ((type == 'support_message_from_staff' ||
          type == 'support_ticket_updated' ||
          (type?.startsWith('support') ?? false)) &&
      ticketId != null) {
    return SellerNotificationTarget(
      route: preferNotificationSupportRoute
          ? Routes.supportTicketDetailNotificationPath(
              ticketId,
              messageId: messageId,
            )
          : Routes.supportTicketDetailPath(ticketId, messageId: messageId),
      ticketId: ticketId,
      messageId: messageId,
      isSupportEvent: true,
    );
  }

  if (type == 'item_out_of_stock' && itemId != null) {
    return SellerNotificationTarget(
      route: Routes.menuItemPath(itemId),
      itemId: itemId,
      isItemEvent: true,
    );
  }

  if (type != null && type.startsWith('monthly_export')) {
    return const SellerNotificationTarget(route: Routes.monthlyExports);
  }

  if (shouldRefreshOrdersForNotificationType(type) || orderId != null) {
    return SellerNotificationTarget(
      route: orderId != null
          ? Routes.orderDetailsPath(orderId)
          : Routes.orders,
      orderId: orderId,
      isOrderEvent: true,
    );
  }

  if (itemId != null) {
    return SellerNotificationTarget(
      route: Routes.menuItemPath(itemId),
      itemId: itemId,
      isItemEvent: true,
    );
  }

  return const SellerNotificationTarget(route: Routes.notifications);
}

SellerNotificationTarget resolveNotificationModelTarget(
  NotificationModel notification, {
  bool preferNotificationSupportRoute = false,
}) {
  return resolveSellerNotificationTarget(
    notification.data,
    fallbackType: notification.notificationType,
    preferNotificationSupportRoute: preferNotificationSupportRoute,
  );
}

void navigateFromSellerNotification(
  BuildContext context,
  WidgetRef ref,
  Map<String, dynamic>? data, {
  bool push = false,
  bool preferNotificationSupportRoute = true,
}) {
  final target = resolveSellerNotificationTarget(
    data,
    preferNotificationSupportRoute: preferNotificationSupportRoute,
  );
  if (target.isOrderEvent && target.orderId != null) {
    ref.read(ordersProvider.notifier).fetchOrderById(target.orderId!);
  } else if (target.isItemEvent) {
    ref.read(menuProvider.notifier).refresh();
  }
  if (push) {
    context.push(target.route);
  } else {
    context.go(target.route);
  }
}
