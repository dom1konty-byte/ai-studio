import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/pc.dart';
import 'protocol.dart';

abstract class Discovery {
  /// Рассылает поиск и отдаёт найденные ПК (без повторов), пока подписка жива.
  Stream<DiscoveredPc> discover();
}

class UdpDiscovery implements Discovery {
  @override
  Stream<DiscoveredPc> discover() {
    late StreamController<DiscoveredPc> controller;
    RawDatagramSocket? socket;
    Timer? timer;
    final seen = <String>{};

    Future<void> start() async {
      try {
        final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        socket = s;
        s.broadcastEnabled = true;
        s.listen((event) {
          if (event != RawSocketEvent.read) return;
          final d = s.receive();
          if (d == null) return;
          final pc = DiscoveredPc.fromReply(
            utf8.decode(d.data, allowMalformed: true),
            d.address.address,
          );
          if (pc != null && seen.add(pc.agentId)) controller.add(pc);
        });
        void ping() => s.send(
          utf8.encode(discoverRequest),
          InternetAddress('255.255.255.255'),
          discoverPort,
        );
        ping();
        timer = Timer.periodic(const Duration(seconds: 2), (_) => ping());
      } on SocketException catch (e) {
        controller.addError(e);
      }
    }

    controller = StreamController<DiscoveredPc>(
      onListen: start,
      onCancel: () {
        timer?.cancel();
        socket?.close();
      },
    );
    return controller.stream;
  }
}
