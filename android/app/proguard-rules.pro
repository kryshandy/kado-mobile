# Les rappels déjà programmés sont relus par leur nom de champ, même après une mise à jour de l'application.
-keep class com.dexterous.flutterlocalnotifications.models.** { *; }

# WorkManager réveille Kado près d'une boutique. Il crée ces classes par leur nom : sans ces règles, la version publiée ne démarre pas.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.InputMerger { <init>(); }
-keep class * extends androidx.work.ListenableWorker { <init>(android.content.Context, androidx.work.WorkerParameters); }
