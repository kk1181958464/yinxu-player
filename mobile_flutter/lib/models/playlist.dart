import 'song.dart';

class PlaylistItem {
  final String listid;
  final String globalCollectionId;
  final String name;
  final String cover;
  final int count;
  final int type;
  final int updateTime;

  const PlaylistItem({
    required this.listid,
    required this.globalCollectionId,
    required this.name,
    required this.cover,
    required this.count,
    required this.type,
    required this.updateTime,
  });

  factory PlaylistItem.fromRaw(Map<String, dynamic> raw) {
    String pick(List<dynamic> list, [String fallback = '']) {
      for (final v in list) {
        if (v == null) continue;
        final s = v.toString().trim();
        if (s.isNotEmpty && s != 'null') return s;
      }
      return fallback;
    }

    int parseInt(dynamic v) {
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString() ?? '') ?? 0;
    }

    var cov = pick([
      raw['pic'],
      raw['pic_cover'],
      raw['cover'],
      raw['list_pic'],
      raw['flexible_cover'],
    ]);
    if (cov.contains('{size}')) cov = cov.replaceAll('{size}', '240');
    cov = secureImageUrl(cov);

    return PlaylistItem(
      listid: pick([raw['listid'], raw['list_id'], raw['create_listid']]),
      globalCollectionId: pick([
        raw['global_collection_id'],
        raw['globalCollectionId'],
        raw['gid'],
        raw['create_gid'],
      ]),
      name: pick([raw['name'], raw['list_name'], raw['listname']], '未命名歌单'),
      cover: cov,
      count: parseInt(raw['count'] ?? raw['count_total'] ?? raw['song_count'] ?? raw['total']),
      type: parseInt(raw['type'] ?? raw['list_type']),
      updateTime: parseInt(raw['update_time'] ?? raw['updateTime']),
    );
  }
}
