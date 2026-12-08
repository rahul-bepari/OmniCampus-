import 'dart:async';
import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';

/// User-presentable failure. Never carries tokens or row contents.
class AppException implements Exception {
  AppException(this.message, {this.retryable = true, this.code});
  final String message;
  final bool retryable;
  final String? code;

  factory AppException.from(Object error) {
    if (error is AppException) return error;
    if (error is AuthException) {
      return AppException(error.message, retryable: false, code: error.statusCode);
    }
    if (error is PostgrestException) {
      if (error.code == '42501' || error.code == 'PGRST301') {
        return AppException('You do not have permission to do that.', retryable: false, code: error.code);
      }
      if (error.code == '23505') {
        return AppException('That already exists.', retryable: false, code: error.code);
      }
      return AppException(error.message, retryable: error.code == null, code: error.code);
    }
    if (error is SocketException || error is TimeoutException) {
      return AppException('No connection. Check your network and try again.');
    }
    return AppException('Something went wrong. Please try again.');
  }

  @override
  String toString() => message;
}
