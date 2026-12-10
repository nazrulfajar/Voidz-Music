// Temporary forwarding: the device-scan provider identities are owned by
// shared/providers. Production Library code imports the shared seam
// directly; this re-export keeps the identities available to the remaining
// test fixtures until they migrate in separate waves.
export '../../../../shared/providers/device_songs_provider.dart';
