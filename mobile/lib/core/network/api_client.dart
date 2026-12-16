import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:octane/features/auth/auth_controller.dart';

/// Preconfigured Dio HTTP Client instance for backend communication.
class ApiClient {
  final Dio dio;

  ApiClient({Dio? customDio, this.auth})
    : dio =
          customDio ??
          Dio(
            BaseOptions(
              baseUrl:
                  '${EnvConfig.apiBaseUrl.replaceFirst(RegExp(r'/+$'), '')}/',
              connectTimeout: const Duration(seconds: 10),
              sendTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(seconds: 75),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
            ),
          );

  final AuthController? auth;

  Future<Response<T>> _authenticated<T>(
    String userId,
    Future<Response<T>> Function(Options) send,
    Options? options,
  ) async {
    final controller = auth;
    if (controller == null) throw const SessionRequired();
    final token = await controller.accessToken(userId);
    final authenticated = (options ?? Options()).copyWith(
      headers: {...?options?.headers, 'Authorization': 'Bearer $token'},
    );
    try {
      return await send(authenticated);
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await controller.rejectToken(token);
      }
      // Never replay contributions or consumed multipart bodies automatically.
      rethrow;
    }
  }

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    String? userId,
  }) async {
    if (userId != null) {
      return _authenticated(
        userId,
        (authenticated) => dio.get<T>(
          _relativePath(path),
          queryParameters: queryParameters,
          options: authenticated,
        ),
        options,
      );
    }
    return readPublic<T>(
      path,
      options: options,
      queryParameters: queryParameters,
    );
  }

  Future<Response<T>> readPublic<T>(
    String path, {
    CancelToken? cancelToken,
    Options? options,
    Map<String, dynamic>? queryParameters,
  }) async {
    for (int attempt = 0; ; attempt++) {
      try {
        return await dio.get<T>(
          _relativePath(path),
          cancelToken: cancelToken,
          queryParameters: queryParameters,
          options: options,
        );
      } on DioException catch (e) {
        if (attempt >= 2 || !temporary(e) || cancelToken?.isCancelled == true) {
          rethrow;
        }
        final retry = e.response?.headers.value('retry-after');
        var delay = Duration(
          milliseconds: (350 << attempt) + Random().nextInt(250),
        );
        if (retry != null) {
          final seconds = int.tryParse(retry);
          Duration wait;
          try {
            wait =
                seconds != null
                    ? Duration(seconds: seconds)
                    : HttpDate.parse(retry).difference(DateTime.now());
          } on FormatException {
            throw e;
          } on HttpException {
            throw e;
          }
          if (wait.inMilliseconds > 5000) rethrow;
          if (wait > delay) delay = wait;
        }
        if (e.type == DioExceptionType.connectionError && attempt > 0) rethrow;
        await Future.any([
          Future<void>.delayed(delay),
          if (cancelToken != null) cancelToken.whenCancel,
        ]);
        if (cancelToken?.isCancelled == true) rethrow;
      }
    }
  }

  static bool temporary(DioException e) =>
      [502, 503, 504, 429, 408].contains(e.response?.statusCode) ||
      [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.sendTimeout,
      ].contains(e.type);
  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    ProgressCallback? onSendProgress,
    required String userId,
  }) async {
    return _authenticated(
      userId,
      (authenticated) => dio.post<T>(
        _relativePath(path),
        data: data,
        queryParameters: queryParameters,
        options: authenticated,
        onSendProgress: onSendProgress,
      ),
      options,
    );
  }

  Future<Response<T>> patch<T>(
    String path, {
    required String userId,
    dynamic data,
  }) => _authenticated(
    userId,
    (options) =>
        dio.patch<T>(_relativePath(path), data: data, options: options),
    null,
  );

  String _relativePath(String path) =>
      path.startsWith('/') ? path.substring(1) : path;
}
