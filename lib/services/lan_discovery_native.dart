import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'lan_discovery.dart';

const String _probeMagic = 'QINGZHOU_DOCK_DISCOVER';

Future<List<DiscoveredServer>> discoverLanServersImpl({
  int discoveryPort = 8091,
  Duration timeout = const Duration(milliseconds: 1200),
}) async {
  RawDatagramSocket? socket;
  Timer? retryTimer;
  Timer? doneTimer;
  StreamSubscription<RawSocketEvent>? sub;

  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;

    final localSlash24 = <String>{};
    final targets = <InternetAddress>{InternetAddress('255.255.255.255')};

    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          final parts = addr.address.split('.');
          if (parts.length == 4) {
            localSlash24.add('${parts[0]}.${parts[1]}.${parts[2]}.');
            targets.add(
              InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'),
            );
          }
        }
      }
    } catch (_) {
      // Fall back to global broadcast 255.255.255.255 only.
    }

    final found = <String, DiscoveredServer>{};
    final probeBytes = utf8.encode(_probeMagic);

    void sendProbes() {
      final sock = socket;
      if (sock == null) return;
      for (final target in targets) {
        try {
          sock.send(probeBytes, target, discoveryPort);
        } catch (_) {}
      }
    }

    final completer = Completer<List<DiscoveredServer>>();

    sub = socket.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        while (true) {
          final dg = socket?.receive();
          if (dg == null) break;
          final server = _parseDatagram(dg, localSlash24);
          if (server != null) {
            found[server.url] = server;
          }
        }
      },
      onError: (_) {},
      cancelOnError: false,
    );

    sendProbes();
    retryTimer = Timer(const Duration(milliseconds: 260), sendProbes);
    doneTimer = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.complete(found.values.toList(growable: false));
      }
    });

    return await completer.future;
  } catch (_) {
    return const [];
  } finally {
    retryTimer?.cancel();
    doneTimer?.cancel();
    await sub?.cancel();
    socket?.close();
  }
}

DiscoveredServer? _parseDatagram(
  Datagram dg,
  Set<String> localSlash24,
) {
  try {
    final decoded = jsonDecode(utf8.decode(dg.data));
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['service'] != 'qingzhou-dock') return null;

    final httpPort = (decoded['http_port'] as num?)?.toInt() ?? 8090;
    final hostname = (decoded['hostname'] as String? ?? '').trim();
    final needsSetup = decoded['needs_setup'] == true;
    final rawAddrs = (decoded['addresses'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final rawUrls = (decoded['urls'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);

    String chosenUrl = '';
    for (final u in rawUrls) {
      if (localSlash24.any((prefix) => u.contains('://$prefix'))) {
        chosenUrl = u;
        break;
      }
    }
    if (chosenUrl.isEmpty) {
      final senderIp = dg.address.address;
      if (senderIp.isNotEmpty && senderIp != '0.0.0.0') {
        chosenUrl = 'http://$senderIp:$httpPort';
      } else if (rawUrls.isNotEmpty) {
        chosenUrl = rawUrls.first;
      }
    }
    if (chosenUrl.isEmpty) return null;

    return DiscoveredServer(
      hostname: hostname.isEmpty ? chosenUrl : hostname,
      url: chosenUrl,
      httpPort: httpPort,
      addresses: rawAddrs,
      needsSetup: needsSetup,
    );
  } catch (_) {
    return null;
  }
}
