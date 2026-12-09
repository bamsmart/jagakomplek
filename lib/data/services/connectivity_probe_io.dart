import 'dart:io';

/// Probes real DNS reachability on Android/Desktop IO with a short timeout.
Future<bool> probeNetworkReachability(String host) async {
  final target = host.trim().isEmpty ? 'dns.google' : host.trim();
  try {
    final res = await InternetAddress.lookup(
      target,
    ).timeout(const Duration(seconds: 3));
    return res.isNotEmpty && res.first.rawAddress.isNotEmpty;
  } catch (_) {
    return false;
  }
}

void Function()? listenBrowserConnectivity(
  void Function(bool isOnline) onChanged,
) => null;
