import 'package:flutter_dotenv/flutter_dotenv.dart';

class Env {
  static String get supabaseUrl =>
      dotenv.env['NEXT_PUBLIC_TODOSSUPABASE_URL']!;
  static String get supabaseAnonKey =>
      dotenv.env['NEXT_PUBLIC_TODOSSUPABASE_ANON_KEY']!;
}
