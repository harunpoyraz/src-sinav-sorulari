# Protect Room generated database implementations (e.g. WorkManager's WorkDatabase_Impl)
# instantiated via reflection under R8 full mode (AGP 8+/9+).
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}
-keep class androidx.work.impl.WorkDatabase_Impl {
    <init>();
}
