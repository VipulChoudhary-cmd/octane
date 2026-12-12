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
    return dio.get<T>(
      _relativePath(path),
      queryParameters: queryParameters,
      options: options,
    );
  }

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
