/// Route paths and names
class Routes {
  Routes._();

  // ============ Splash ============
  static const String splash = '/splash';
  static const String splashName = 'splash';

  // ============ Auth ============
  static const String login = '/login';
  static const String loginName = 'login';

  static const String register = '/register';
  static const String registerName = 'register';

  static const String forgotPassword = '/forgot-password';
  static const String forgotPasswordName = 'forgotPassword';

  static const String otp = '/otp';
  static const String otpName = 'otp';

  // ============ Restaurant Selection ============
  static const String restaurantSelection = '/restaurant-selection';
  static const String restaurantSelectionName = 'restaurantSelection';

  // ============ Main Tabs ============
  static const String home = '/home';
  static const String homeName = 'home';

  static const String orders = '/orders';
  static const String ordersName = 'orders';

  static const String menu = '/menu';
  static const String menuName = 'menu';

  static const String profile = '/profile';
  static const String profileName = 'profile';

  // ============ Orders ============
  static const String orderDetails = '/orders/details/:orderId';
  static const String orderDetailsName = 'orderDetails';

  static const String createOrder = '/orders/create';
  static const String createOrderName = 'createOrder';

  static const String editOrder = '/orders/edit/:orderId';
  static const String editOrderName = 'editOrder';

  static const String scanOrder = '/orders/scan';
  static const String scanOrderName = 'scanOrder';

  // ============ Menu ============
  static const String menuItem = '/menu/item/:itemId';
  static const String menuItemName = 'menuItem';

  static const String addMenuItem = '/menu/add';
  static const String addMenuItemName = 'addMenuItem';

  static const String categories = '/menu/categories';
  static const String categoriesName = 'categories';

  // ============ Profile ============
  static const String settings = '/profile/settings';
  static const String settingsName = 'settings';

  static const String editProfile = '/profile/edit';
  static const String editProfileName = 'editProfile';

  static const String restaurantSettings = '/profile/restaurant';
  static const String restaurantSettingsName = 'restaurantSettings';

  static const String promotions = '/profile/promotions';
  static const String promotionsName = 'promotions';
  static const String addPromotion = '/promotions/new';
  static const String editPromotion = '/promotions/:promoId/edit';
  static String editPromotionPath(String id) => '/promotions/$id/edit';

  static const String rescueDeals = '/profile/rescue-deals';
  static const String addRescueDeal = '/rescue-deals/new';
  static const String rescueDealDetails = '/rescue-deals/:dealId';
  static const String editRescueDeal = '/rescue-deals/:dealId/edit';
  static String rescueDealPath(String id) => '/rescue-deals/$id';
  static String editRescueDealPath(String id) => '/rescue-deals/$id/edit';

  static const String coupons = '/profile/coupons';
  static const String couponsName = 'coupons';

  static const String monthlyExports = '/profile/monthly-exports';
  static const String monthlyExportsName = 'monthlyExports';

  // ============ Coupons ============
  static const String addCoupon = '/coupons/add';
  static const String addCouponName = 'addCoupon';

  static const String editCoupon = '/coupons/edit/:couponId';
  static const String editCouponName = 'editCoupon';

  /// Get edit coupon path with id
  static String editCouponPath(String couponId) => '/coupons/edit/$couponId';

  static const String earnings = '/profile/earnings';
  static const String earningsName = 'earnings';

  static const String statistics = '/profile/statistics';
  static const String statisticsName = 'statistics';

  static const String notifications = '/profile/notifications';
  static const String notificationsName = 'notifications';
  static const String notificationsCenter = '/notifications';
  static const String notificationsCenterName = 'notificationsCenter';

  static const String notificationSettings = '/profile/notification-settings';
  static const String notificationSettingsName = 'notificationSettings';

  static const String language = '/profile/language';
  static const String languageName = 'language';

  static const String currency = '/profile/currency';
  static const String currencyName = 'currency';

  static const String knowledgeBase = '/profile/knowledge-base';
  static const String knowledgeBaseName = 'knowledgeBase';

  static const String support = '/profile/support';
  static const String supportName = 'support';

  static const String createSupportTicket = '/profile/support/create';
  static const String createSupportTicketName = 'createSupportTicket';

  static const String supportTicketDetail = '/profile/support/:ticketId';
  static const String supportTicketDetailName = 'supportTicketDetail';
  static const String supportTicketsCenter = '/support/tickets';
  static const String supportTicketsCenterName = 'supportTicketsCenter';
  static const String supportTicketDetailNotificationName =
      'supportTicketDetailNotification';

  static const String help = '/profile/help';
  static const String helpName = 'help';

  static const String changelog = '/profile/changelog';
  static const String changelogName = 'changelog';

  static const String about = '/profile/about';
  static const String aboutName = 'about';

  static const String deleteAccount = '/profile/delete-account';
  static const String deleteAccountName = 'deleteAccount';

  // ============ Onboarding ============
  static const String onboarding = '/onboarding';
  static const String onboardingName = 'onboarding';

  static const String pendingReview = '/pending-review';
  static const String pendingReviewName = 'pendingReview';

  // Standalone knowledge base (outside shell, for pending review)
  static const String standaloneKnowledgeBase = '/knowledge-base';
  static const String standaloneKnowledgeBaseName = 'standaloneKnowledgeBase';

  // ============ Public Menu ============
  static const String publicMenu = '/public-menu/:restaurantId';
  static const String publicMenuName = 'publicMenu';

  // ============ Helper Methods ============

  /// Get order details path with id
  static String orderDetailsPath(String orderId) => '/orders/details/$orderId';

  /// Get edit order path with id
  static String editOrderPath(String orderId) => '/orders/edit/$orderId';

  /// Get orders path with optional tab and filter query parameters.
  static String ordersPath({String? tab, String? filter}) {
    final params = <String, String>{};
    if (tab != null && tab.isNotEmpty) params['tab'] = tab;
    if (filter != null && filter.isNotEmpty) params['filter'] = filter;
    if (params.isEmpty) return orders;
    return Uri(path: orders, queryParameters: params).toString();
  }

  /// Get menu item path with id
  static String menuItemPath(String itemId) => '/menu/item/$itemId';

  /// Get support ticket detail path with id
  static String supportTicketDetailPath(String ticketId, {int? messageId}) {
    final path = '/profile/support/$ticketId';
    if (messageId == null) return path;
    return '$path?message_id=$messageId';
  }

  /// Get the canonical support ticket detail path used by push payloads.
  static String supportTicketDetailNotificationPath(
    String ticketId, {
    int? messageId,
  }) {
    final path = '/support/tickets/$ticketId';
    if (messageId == null) return path;
    return '$path?message_id=$messageId';
  }

  /// Get public menu path with restaurant id
  static String publicMenuPath(String restaurantId) =>
      '/public-menu/$restaurantId';
}
