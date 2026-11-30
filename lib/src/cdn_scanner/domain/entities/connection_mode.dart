/// How aggressively the CDN Clean IP Scanner probes candidate IPs before
/// picking a winner for a CDN-capable [Config].
///
/// - [normal]: a quick scan suitable for routine connects.
/// - [aggressive]: a slower 3-stage deep scan that also rejects
///   ISP-throttled IPs via a short download burst.
enum ConnectionMode { normal, aggressive }
