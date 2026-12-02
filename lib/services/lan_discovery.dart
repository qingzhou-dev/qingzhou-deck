import 'lan_discovery_stub.dart'
    if (dart.library.io) 'lan_discovery_native.dart' as impl;

class DiscoveredServer {
  const DiscoveredServer({
    required this.hostname,
    required this.url,
    required this.httpPort,
    required this.addresses,
    required this.needsSetup,
  });

  final String hostname;
  final String url;
  final int httpPort;
  final List<String> addresses;
  final bool needsSetup;
}

Future<List<DiscoveredServer>> discoverLanServers({
  int discoveryPort = 8091,
  Duration timeout = const Duration(milliseconds: 1200),
}) {
  return impl.discoverLanServersImpl(
    discoveryPort: discoveryPort,
    timeout: timeout,
  );
}
