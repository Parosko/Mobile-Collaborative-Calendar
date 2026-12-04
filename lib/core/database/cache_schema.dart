/// Nama tabel, versi schema, dan DDL SQLite untuk cache lokal aplikasi.
///
/// Seluruh nama tabel dan kolom domain disamakan 1:1 dengan skema PostgreSQL
/// di `supabase/schema.sql`.
///
/// Catatan desain cache:
/// - SQLite berperan sebagai cache lokal online-first (Supabase adalah sumber utama).
/// - Constraint FOREIGN KEY antar-tabel sengaja tidak dikunci di SQLite agar tiap
///   halaman dapat menyimpan cache secara independen tanpa gagal saat tabel induk
///   belum ikut di-fetch.
/// - Tipe PostgreSQL dipetakan ke SQLite:
///   - uuid / text / date / time / timestamptz / enum -> TEXT
///   - integer / smallint / bigint / boolean (0/1)    -> INTEGER
///   - smallint[]                                     -> TEXT (JSON)
class CacheSchema {
  CacheSchema._();

  static const String databaseName = 'kalender_akademis_cache.db';
  static const int databaseVersion = 8;

  // Tabel infrastruktur cache
  static const String tableCacheMeta = 'cache_meta';
  static const String tableCacheEntries = 'cache_entries';

  // 14 tabel domain (mirror dari Supabase public.*)
  static const String tableProfiles = 'profiles';
  static const String tableSemesterFolders = 'semester_folders';
  static const String tableGroups = 'groups';
  static const String tableGroupMembers = 'group_members';
  static const String tableFolderGroups = 'folder_groups';
  static const String tableGroupInvites = 'group_invites';
  static const String tableSchedules = 'schedules';
  static const String tableScheduleChanges = 'schedule_changes';
  static const String tableScheduleRevisions = 'schedule_revisions';
  static const String tableTasks = 'tasks';
  static const String tableTaskProgress = 'task_progress';
  static const String tableCourseSettings = 'course_settings';
  static const String tableAttendance = 'attendance';
  static const String tableReminders = 'reminders';

  static const List<String> infraStatements = [
    '''
    CREATE TABLE IF NOT EXISTS $tableCacheMeta (
      cache_key TEXT PRIMARY KEY,
      user_id TEXT,
      last_synced_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableCacheEntries (
      cache_key TEXT PRIMARY KEY,
      payload TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    ''',
  ];

  static const List<String> domainTableStatements = [
    '''
    CREATE TABLE IF NOT EXISTS $tableProfiles (
      id TEXT PRIMARY KEY,
      display_name TEXT NOT NULL DEFAULT '',
      avatar_url TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableSemesterFolders (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      name TEXT NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableGroups (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      description TEXT,
      created_by TEXT NOT NULL,
      deleted_at TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableGroupMembers (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      role TEXT NOT NULL DEFAULT 'member',
      joined_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableFolderGroups (
      id TEXT PRIMARY KEY,
      folder_id TEXT NOT NULL,
      group_id TEXT NOT NULL,
      created_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableGroupInvites (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      code TEXT NOT NULL UNIQUE,
      created_by TEXT NOT NULL,
      expires_at TEXT NOT NULL,
      max_uses INTEGER,
      uses_count INTEGER NOT NULL DEFAULT 0,
      revoked_at TEXT,
      created_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableSchedules (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      title TEXT NOT NULL,
      description TEXT,
      location TEXT,
      day_of_week INTEGER NOT NULL,
      days_of_week TEXT NOT NULL DEFAULT '[]',
      day_times TEXT NOT NULL DEFAULT '[]',
      is_recurring INTEGER NOT NULL DEFAULT 1,
      start_time TEXT NOT NULL,
      end_time TEXT NOT NULL,
      starts_on TEXT NOT NULL,
      ends_on TEXT,
      is_private INTEGER NOT NULL DEFAULT 0,
      created_by TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      version INTEGER NOT NULL DEFAULT 1
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableScheduleChanges (
      id TEXT PRIMARY KEY,
      schedule_id TEXT NOT NULL,
      original_date TEXT NOT NULL,
      change_type TEXT NOT NULL,
      new_date TEXT,
      new_start_time TEXT,
      new_end_time TEXT,
      new_location TEXT,
      new_title TEXT,
      new_description TEXT,
      is_private INTEGER NOT NULL DEFAULT 0,
      note TEXT,
      created_by TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      version INTEGER NOT NULL DEFAULT 1
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableScheduleRevisions (
      id TEXT PRIMARY KEY,
      schedule_id TEXT NOT NULL,
      effective_from TEXT NOT NULL,
      title TEXT NOT NULL,
      description TEXT,
      location TEXT,
      days_of_week TEXT NOT NULL DEFAULT '[]',
      day_times TEXT NOT NULL DEFAULT '[]',
      is_recurring INTEGER NOT NULL DEFAULT 1,
      start_time TEXT NOT NULL,
      end_time TEXT NOT NULL,
      ends_on TEXT,
      is_private INTEGER NOT NULL DEFAULT 0,
      created_by TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      version INTEGER NOT NULL DEFAULT 1
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableTasks (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      title TEXT NOT NULL,
      description TEXT,
      assigned_at TEXT NOT NULL,
      deadline TEXT,
      is_private INTEGER NOT NULL DEFAULT 0,
      created_by TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      version INTEGER NOT NULL DEFAULT 1
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableTaskProgress (
      id TEXT PRIMARY KEY,
      task_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'not_started',
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableCourseSettings (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      schedule_id TEXT,
      course_name TEXT NOT NULL,
      max_absences INTEGER NOT NULL DEFAULT 3,
      count_permission_as_absence INTEGER NOT NULL DEFAULT 0,
      count_sick_as_absence INTEGER NOT NULL DEFAULT 0,
      attendance_enabled INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableAttendance (
      id TEXT PRIMARY KEY,
      course_setting_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      class_date TEXT NOT NULL,
      status TEXT NOT NULL,
      note TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS $tableReminders (
      id TEXT PRIMARY KEY,
      user_id TEXT NOT NULL,
      task_id TEXT,
      schedule_id TEXT,
      minutes_before INTEGER NOT NULL DEFAULT 30,
      is_enabled INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    ''',
  ];

  static const List<String> indexStatements = [
    'CREATE INDEX IF NOT EXISTS idx_semester_folders_user ON $tableSemesterFolders (user_id, sort_order)',
    'CREATE INDEX IF NOT EXISTS idx_group_members_group ON $tableGroupMembers (group_id)',
    'CREATE INDEX IF NOT EXISTS idx_group_members_user ON $tableGroupMembers (user_id)',
    'CREATE INDEX IF NOT EXISTS idx_folder_groups_folder ON $tableFolderGroups (folder_id)',
    'CREATE INDEX IF NOT EXISTS idx_folder_groups_group ON $tableFolderGroups (group_id)',
    'CREATE INDEX IF NOT EXISTS idx_group_invites_group ON $tableGroupInvites (group_id)',
    'CREATE INDEX IF NOT EXISTS idx_schedules_group_day ON $tableSchedules (group_id, day_of_week)',
    'CREATE INDEX IF NOT EXISTS idx_schedule_changes_schedule ON $tableScheduleChanges (schedule_id, original_date)',
    'CREATE INDEX IF NOT EXISTS idx_schedule_revisions_schedule ON $tableScheduleRevisions (schedule_id, effective_from)',
    'CREATE INDEX IF NOT EXISTS idx_tasks_group_deadline ON $tableTasks (group_id, deadline)',
    'CREATE INDEX IF NOT EXISTS idx_task_progress_user_task ON $tableTaskProgress (user_id, task_id)',
    'CREATE INDEX IF NOT EXISTS idx_course_settings_user ON $tableCourseSettings (user_id)',
    'CREATE UNIQUE INDEX IF NOT EXISTS idx_course_settings_user_schedule ON $tableCourseSettings (user_id, schedule_id)',
    'CREATE INDEX IF NOT EXISTS idx_attendance_user_course_date ON $tableAttendance (user_id, course_setting_id, class_date)',
    'CREATE UNIQUE INDEX IF NOT EXISTS idx_attendance_setting_date ON $tableAttendance (course_setting_id, class_date)',
    'CREATE INDEX IF NOT EXISTS idx_reminders_user_enabled ON $tableReminders (user_id, is_enabled)',
  ];

  static const List<String> allCreateStatements = [
    ...infraStatements,
    ...domainTableStatements,
    ...indexStatements,
  ];
}
