import 'package:firebase_core/firebase_core.dart';

class AppConfig {
  static const _productBuild = bool.fromEnvironment('dart.vm.product');
  static const mode = String.fromEnvironment(
    'PATOGH_MODE',
    defaultValue: _productBuild ? 'production' : 'demo',
  );
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const paymentApiBaseUrl = String.fromEnvironment(
    'PAYMENT_API_BASE_URL',
  );
  // Enable only after the selected gateway's create/callback/verify flow has
  // passed end-to-end Staging tests. A configured URL alone is not proof.
  static const paymentFlowVerified = bool.fromEnvironment(
    'PATOGH_PAYMENT_FLOW_VERIFIED',
    defaultValue: false,
  );
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
  static const firebaseMessagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const firebaseProjectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
  );
  static const firebaseAuthDomain = String.fromEnvironment(
    'FIREBASE_AUTH_DOMAIN',
  );
  static const firebaseStorageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
  );
  static const fcmVapidKey = String.fromEnvironment('FCM_VAPID_KEY');
  // V14 service batches have independent fail-closed switches. A later
  // batch must not accidentally hide or unlock an unrelated earlier service.
  static const batch1ServicesEnabled = bool.fromEnvironment(
    'PATOGH_V14_BATCH1_SERVICES_ENABLED',
    defaultValue: false,
  );
  static const batch2ServicesEnabled = bool.fromEnvironment(
    'PATOGH_V14_BATCH2_SERVICES_ENABLED',
    defaultValue: false,
  );
  static const batch3ServicesEnabled = bool.fromEnvironment(
    'PATOGH_V14_BATCH3_SERVICES_ENABLED',
    defaultValue: false,
  );
  // Stage 7 discovery/assistant and Stage 8 chess/backgammon stay disabled
  // in connected builds until their migrations and acceptance tests pass.
  static const batch4ServicesEnabled = bool.fromEnvironment(
    'PATOGH_V14_BATCH4_SERVICES_ENABLED',
    defaultValue: false,
  );

  static bool get isDemo => mode == 'demo';
  static bool get isStaging => mode == 'staging';
  static bool get isProduction => mode == 'production';
  static bool get useSupabase =>
      (isStaging || isProduction) &&
      supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty;
  static bool get useStagingAnonymousAuth => isStaging && useSupabase;
  /// Payment intents are served by Supabase Edge Functions. Staging may exercise
  /// the full provider flow once server secrets are configured; Production stays
  /// fail-closed until the end-to-end gateway gate is explicitly approved.
  static bool get usePaymentApi =>
      isProduction && paymentFlowVerified && useSupabase;
  static bool get canStartPaymentApi =>
      useSupabase && (isStaging || usePaymentApi);
  static bool get useFirebase =>
      (isStaging || isProduction) &&
      firebaseApiKey.isNotEmpty &&
      firebaseAppId.isNotEmpty &&
      firebaseMessagingSenderId.isNotEmpty &&
      firebaseProjectId.isNotEmpty &&
      firebaseStorageBucket.isNotEmpty;

  /// Production must fail closed instead of silently falling back to demo data.
  static List<String> get productionConfigurationErrors {
    if (!isProduction) return const <String>[];
    final errors = <String>[];
    final parsedSupabaseUrl = Uri.tryParse(supabaseUrl);
    if (parsedSupabaseUrl == null ||
        parsedSupabaseUrl.scheme != 'https' ||
        parsedSupabaseUrl.host.isEmpty) {
      errors.add('SUPABASE_URL must be a valid HTTPS URL.');
    }
    if (supabaseAnonKey.trim().isEmpty) {
      errors.add('SUPABASE_ANON_KEY is required.');
    }
    return errors;
  }

  static void ensureProductionReady() {
    final errors = productionConfigurationErrors;
    if (errors.isNotEmpty) {
      throw StateError('PRODUCTION_CONFIGURATION_INVALID: ${errors.join(' ')}');
    }
  }

  static FirebaseOptions get firebaseOptions => FirebaseOptions(
    apiKey: firebaseApiKey,
    appId: firebaseAppId,
    messagingSenderId: firebaseMessagingSenderId,
    projectId: firebaseProjectId,
    authDomain: firebaseAuthDomain.isEmpty ? null : firebaseAuthDomain,
    storageBucket: firebaseStorageBucket.isEmpty ? null : firebaseStorageBucket,
  );
}
