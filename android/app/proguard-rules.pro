# Protect Room generated database implementations (e.g. WorkManager's WorkDatabase_Impl)
# instantiated via reflection under R8 full mode (AGP 8+/9+).
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}
-keep class androidx.work.impl.WorkDatabase_Impl {
    <init>();
}

# Keep flutter_local_notifications & Google Play In-App Review reflection targets under R8.
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class com.google.android.play.core.review.** { *; }

# Keep future AdMob Mediation adapter classes (currently inactive — zero size impact)
-keep class com.google.ads.mediation.** { *; }
