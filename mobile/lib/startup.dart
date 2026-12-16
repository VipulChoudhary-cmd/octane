import 'package:octane/core/theme/app_theme.dart';
import 'package:octane/core/theme/components.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:octane/core/config/env_config.dart';

enum Readiness { ready, offline, unavailable }

Future<Readiness> checkReadiness(Future<bool> Function() probe) async {
  for (int attempt = 0; attempt < 2; attempt++) {
    try {
      if (await probe()) return Readiness.ready;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionError) return Readiness.offline;
    } catch (_) {
      return Readiness.unavailable;
    }
  }
  return Readiness.unavailable;
}

class Startup extends StatefulWidget {
  const Startup({super.key, required this.child, this.probe});
  final Widget child;
  final Future<bool> Function()? probe;
  @override
  State<Startup> createState() => _StartupState();
}

class _StartupState extends State<Startup> {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 75),
    ),
  );
  late Future<Readiness> status = checkReadiness(widget.probe ?? ready);
  Future<bool> ready() async {
    final response = await dio.get<dynamic>(
      Uri.parse(EnvConfig.apiBaseUrl).resolve('/ready').toString(),
    );
    return response.data is Map && response.data['ready'] == true;
  }

  @override
  void dispose() {
    dio.close(force: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Readiness>(
    future: status,
    builder: (context, snapshot) {
      if (snapshot.data == Readiness.ready) return widget.child;
      final loading = snapshot.connectionState != ConnectionState.done;
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const OctaneBrand(),
                    const SizedBox(height: 24),
                    if (loading) const LinearProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(
                      loading
                          ? 'Connecting to Octane. The server may take a minute to start.'
                          : snapshot.data == Readiness.offline
                          ? 'Cannot connect. Check your internet connection.'
                          : 'Octane is temporarily unavailable.',
                    ),
                    const SizedBox(height: 16),
                    if (!loading)
                      FilledButton(
                        onPressed:
                            () => setState(() {
                              status = checkReadiness(widget.probe ?? ready);
                            }),
                        child: const Text('Retry'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
