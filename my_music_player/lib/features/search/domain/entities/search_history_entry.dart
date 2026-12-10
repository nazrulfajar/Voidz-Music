class SearchHistoryEntry {
  const SearchHistoryEntry({
    required this.id,
    required this.query,
    required this.timestamp,
  });

  final int id;
  final String query;
  final DateTime timestamp;

  @override
  bool operator ==(Object other) =>
      other is SearchHistoryEntry &&
      other.id == id &&
      other.query == query &&
      other.timestamp == timestamp;

  @override
  int get hashCode => Object.hash(id, query, timestamp);
}
