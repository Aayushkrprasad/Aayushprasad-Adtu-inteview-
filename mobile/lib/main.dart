import 'package:flutter/material.dart';

import 'config/api_config.dart';
import 'models/carebook_models.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'services/carebook_api.dart';
import 'theme/carebook_theme.dart';

void main() {
  runApp(const CareBookApp());
}

class CareBookApp extends StatefulWidget {
  final CareBookRepository? repository;

  const CareBookApp({super.key, this.repository});

  @override
  State<CareBookApp> createState() => _CareBookAppState();
}

class _CareBookAppState extends State<CareBookApp> {
  late final ApiConfig _config;
  late final CareBookRepository _api;
  UserSession? _session;

  @override
  void initState() {
    super.initState();
    _config = widget.repository?.config ?? ApiConfig();
    _api = widget.repository ?? CareBookRepository(config: _config);
  }

  Future<void> _openServerConfigDialog() async {
    final urlCtrl = TextEditingController(
      text: _config.apiBaseUrl.isEmpty ? 'http://10.0.2.2:3001' : _config.apiBaseUrl,
    );
    bool demo = _config.useDemoMode;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Backend Mode & API URL'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use Local Demo Mode'),
                subtitle: const Text('Turn off to connect to AWS API Gateway or local Node server'),
                value: demo,
                onChanged: (v) => setModalState(() => demo = v),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: urlCtrl,
                enabled: !demo,
                decoration: const InputDecoration(
                  labelText: 'API Base URL',
                  hintText: 'https://xxxx.execute-api.region.amazonaws.com/Prod',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                setState(() {
                  _config.useDemoMode = demo;
                  _config.apiBaseUrl = urlCtrl.text.trim();
                  _session = null;
                });
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CareBook',
      debugShowCheckedModeBanner: false,
      theme: buildCareBookTheme(),
      home: _session == null
          ? LoginScreen(
              api: _api,
              onLoggedIn: (s) => setState(() => _session = s),
              onOpenServerConfig: _openServerConfigDialog,
            )
          : HomeShell(
              api: _api,
              session: _session!,
              onSessionUpdated: (updated) => setState(() => _session = updated),
              onLogout: () => setState(() => _session = null),
              onOpenServerConfig: _openServerConfigDialog,
            ),
    );
  }
}
