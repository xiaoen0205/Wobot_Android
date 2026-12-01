import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The installed Android package supplies its version, including build overrides.
/// Other platforms keep their existing Settings page until they expose this data.
class BuildInformation extends StatefulWidget {
  const BuildInformation({super.key});

  @override
  State<BuildInformation> createState() => _BuildInformationState();
}

class _BuildInformationState extends State<BuildInformation> {
  static const _device = MethodChannel('wobot/device');
  late final _build = _read();

  Future<Map<String, dynamic>?> _read() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return await _device.invokeMapMethod<String, dynamic>('getAppBuild');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _build,
    builder: (context, snapshot) {
      final info = snapshot.data;
      if (info == null) return const SizedBox.shrink();
      final development = info['development'] == true;
      final version = '${info['version']} (${info['number']})';
      return ListTile(
        leading: const Icon(Icons.info_outline),
        title: const Text('App version'),
        subtitle: Text('$version${development ? ' · Development' : ''}'),
      );
    },
  );
}
