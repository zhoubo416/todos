import 'package:flutter_dotenv/flutter_dotenv.dart';

class Env {
  static String get supabaseUrl =>
      dotenv.env['NEXT_PUBLIC_TODOSSUPABASE_URL']!;
  static String get supabasePublishableKey =>
      dotenv.env['NEXT_PUBLIC_TODOSSUPABASE_PUBLISHABLE_KEY']!;
  static String get deepseekApiKey =>
      dotenv.env['DEEP_SEEK_API']!;
}
