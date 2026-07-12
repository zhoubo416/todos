bool shouldAcceptRemote({
  required DateTime? localUpdatedAt,
  required DateTime remoteUpdatedAt,
}) {
  if (localUpdatedAt == null) return true;
  return remoteUpdatedAt.isAfter(localUpdatedAt);
}
