import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/supabase_service.dart';
import '../models/group_activity_log.dart';

class GroupActivityService {
  GroupActivityService._();

  static final GroupActivityService instance = GroupActivityService._();
  static const pageSize = 50;

  SupabaseClient get _client => SupabaseService.client;

  Future<List<GroupActivityLog>> fetchGroupActivity({
    required String groupId,
    required int offset,
  }) async {
    final rows = List<Map<String, dynamic>>.from(
      await _client
          .from('group_activity_logs')
          .select(
            'id, group_id, actor_id, actor_name, entity_type, entity_id, '
            'action, item_title, before_data, after_data, created_at',
          )
          .eq('group_id', groupId)
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(offset, offset + pageSize - 1),
    );
    return rows.map(GroupActivityLog.fromMap).toList();
  }
}
