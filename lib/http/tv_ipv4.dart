import 'dart:io';

/// A custom connectionFactory replaces HttpClient's direct TLS setup.
/// For an HTTP proxy, HttpClient still handles CONNECT and the TLS tunnel.
void configureTvIPv4(HttpClient client, {SecurityContext? context}) {
  client.connectionFactory = (uri, proxyHost, proxyPort) async {
    final addresses = await InternetAddress.lookup(
      proxyHost ?? uri.host,
      type: InternetAddressType.IPv4,
    );
    final address = addresses
        .where((a) => a.type == InternetAddressType.IPv4)
        .firstOrNull;
    if (address == null) throw const SocketException('IPv4 lookup failed');
    if (proxyHost == null && uri.isScheme('https')) {
      // Keep the lookup result (including the hostname for SNI and certificate
      // validation). Passing address.address would discard it.
      return SecureSocket.startConnect(address, uri.port, context: context);
    }
    return Socket.startConnect(address, proxyPort ?? uri.port);
  };
}
