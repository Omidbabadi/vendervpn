# Keep AndroidX Room & WorkManager generated database implementations (prevents R8 from stripping WorkDatabase_Impl)
-keep class * extends androidx.room.RoomDatabase { *; }
-keep @androidx.room.Database class * { *; }
-keep class androidx.work.** { *; }
-keep class androidx.startup.** { *; }

# Keep V2Ray / Go mobile native bindings & Serializable VPN config passed via Intent
-keep class libv2ray.** { *; }
-keep class go.** { *; }
-keep class dev.amirzr.flutter_v2ray_client.** { *; }

# Keep Google Mobile Ads & UMP Consent SDK entrypoints / adapters
-keep class com.google.android.gms.ads.** { *; }
-keep class com.google.android.ump.** { *; }
-keep class io.flutter.plugins.googlemobileads.** { *; }

# Keep Appwrite & flutter_web_auth_2 plugin classes
-keep class io.appwrite.** { *; }
-keep class com.linusu.flutter_web_auth_2.** { *; }

# Keep flutter_secure_storage & Tink crypto classes used for encrypted keystore storage
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class com.google.crypto.tink.shaded.protobuf.** { *; }
