import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:patogh/config/app_config.dart';
import 'package:patogh/pages/auth/login_page.dart';
import 'package:patogh/pages/auth/interests_page.dart';
import 'package:patogh/pages/my_circle_page.dart';
import 'package:patogh/pages/notifications_page.dart';
import 'package:patogh/pages/private_events_page.dart';
import 'package:patogh/pages/surprise_page.dart';
import 'package:patogh/pages/golrizon_page.dart';
import 'package:patogh/pages/payment_return_page.dart';
import 'package:patogh/pages/root_shell.dart';
import 'package:patogh/pages/startup_diagnostic_page.dart';
import 'package:patogh/pages/time_occasion_hub_page.dart';
import 'package:patogh/state/app_state.dart';
import 'package:patogh/state/startup_state.dart';
import 'package:patogh/theme/patogh_theme.dart';
import 'package:patogh/widgets/page_help_button.dart';

final GlobalKey<NavigatorState> patoghNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> patoghScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

class PatoghApp extends StatefulWidget {
  const PatoghApp({super.key});

  @override
  State<PatoghApp> createState() => _PatoghAppState();
}

class _PatoghAppState extends State<PatoghApp> {
  StreamSubscription<RemoteMessage>? _foregroundMessages;
  StreamSubscription<RemoteMessage>? _openedMessages;
  bool _messagingConfigured = false;

  @override
  void initState() {
    super.initState();
    startupState.addListener(_onStartupChanged);
    if (startupState.isReady) _configureMessaging();
  }

  void _onStartupChanged() {
    if (startupState.isReady) _configureMessaging();
  }

  void _configureMessaging() {
    if (_messagingConfigured || !AppConfig.useFirebase) return;
    _messagingConfigured = true;
    _foregroundMessages = FirebaseMessaging.onMessage.listen(
      _showForegroundNotification,
      onError: (Object error) => debugPrint('FCM_FOREGROUND_STREAM_ERROR: $error'),
    );
    _openedMessages = FirebaseMessaging.onMessageOpenedApp.listen(
      _openNotificationDestination,
      onError: (Object error) => debugPrint('FCM_OPEN_STREAM_ERROR: $error'),
    );
    _consumeInitialMessage();
  }

  Future<void> _consumeInitialMessage() async {
    try {
      final message = await FirebaseMessaging.instance.getInitialMessage();
      if (message != null) _openNotificationDestination(message);
    } catch (error) {
      debugPrint('FCM_INITIAL_MESSAGE_ERROR: $error');
    }
  }

  void _showForegroundNotification(RemoteMessage message) {
    final title = message.notification?.title ??
        message.data['title']?.toString() ?? 'اعلان تازه پاتوق';
    final body = message.notification?.body ??
        message.data['body']?.toString() ?? '';
    patoghScaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(body.isEmpty ? title : '$title\n$body'),
        duration: const Duration(seconds: 7),
        action: SnackBarAction(
          label: 'مشاهده',
          onPressed: () => _openNotificationDestination(message),
        ),
      ),
    );
  }

  void _openNotificationDestination(RemoteMessage message) {
    if (!appState.loggedIn) return;
    final type = message.data['type']?.toString() ?? '';
    final destinationEnabled = switch (type) {
      'circle_invite' || 'circle_invitation_response' ||
      'personal_occasion_reminder' || 'private_event_invitation' ||
      'private_event_rsvp' => !AppConfig.useSupabase || AppConfig.batch1ServicesEnabled,
      'surprise_invitation' || 'surprise_invite_response' ||
      'surprise_revealed' || 'surprise_member_removed' ||
      'golrizon_campaign' || 'golrizon_contribution' =>
        !AppConfig.useSupabase || AppConfig.batch2ServicesEnabled,
      _ => true,
    };
    if (!destinationEnabled) {
      patoghNavigatorKey.currentState?.push(
        MaterialPageRoute<void>(builder: (_) => const NotificationsPage()),
      );
      return;
    }
    final Widget destination = switch (type) {
      'circle_invite' || 'circle_invitation_response' => const MyCirclePage(),
      'personal_occasion_reminder' => const TimeOccasionHubPage(),
      'private_event_invitation' || 'private_event_rsvp' =>
        const PrivateEventsPage(),
      'surprise_invitation' || 'surprise_invite_response' || 'surprise_revealed' || 'surprise_member_removed' =>
        const SurprisePage(),
      'golrizon_campaign' || 'golrizon_contribution' => const GolrizonPage(),
      _ => Scaffold(
          appBar: AppBar(
            title: const Text('اعلان‌ها'),
            leading: IconButton(
              onPressed: () => patoghNavigatorKey.currentState?.maybePop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ),
          body: const NotificationsPage(),
        ),
    };
    patoghNavigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => destination),
    );
  }

  @override
  void dispose() {
    startupState.removeListener(_onStartupChanged);
    _foregroundMessages?.cancel();
    _openedMessages?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: patoghNavigatorKey,
      scaffoldMessengerKey: patoghScaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      title: 'پاتوق',
      theme: PatoghTheme.dark,
      builder: (context, child) {
        return AnimatedBuilder(
          animation: startupState,
          builder: (context, _) => Directionality(
            textDirection: TextDirection.rtl,
            child: Stack(
              fit: StackFit.expand,
              children: [
                child ?? const SizedBox.shrink(),
                if (startupState.isReady)
                  const Positioned(
                    left: 12,
                    bottom: 84,
                    child: SafeArea(child: PageHelpButton()),
                  ),
              ],
            ),
          ),
        );
      },
      home: AnimatedBuilder(
        animation: startupState,
        builder: (context, _) {
          if (!startupState.isReady) {
            return StartupDiagnosticPage(
              key: ValueKey(
                '${startupState.status.name}|${startupState.stage}|${startupState.errorTitle ?? ''}',
              ),
            );
          }

          return AnimatedBuilder(
            animation: appState,
            builder: (context, _) {
              if (!appState.loggedIn) return const LoginPage();
              if (appState.profile == null) return const InterestsPage();
              final paymentIntentId = Uri.base.queryParameters['intent_id'];
              if (paymentIntentId != null && paymentIntentId.isNotEmpty) {
                return PaymentReturnPage(intentId: paymentIntentId);
              }
              return const RootShell();
            },
          );
        },
      ),
    );
  }
}
