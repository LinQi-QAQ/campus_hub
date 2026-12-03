# Keep Flutter engine wrapper & custom Android components referenced by manifest/plugins
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.linqi.campus_hub.MainActivity { *; }
-keep class com.linqi.campus_hub.ParcelNotificationListenerService { *; }
-keep class com.linqi.campus_hub.ParcelCapturePlugin { *; }
-keep class com.linqi.campus_hub.ParcelIdentityNavigationPlugin { *; }
-keep class com.linqi.campus_hub.HomeWidgetPlugin { *; }
-keep class com.linqi.campus_hub.CampusNextLessonWidgetProvider { *; }
-keep class com.linqi.campus_hub.CampusTodayScheduleWidgetProvider { *; }
-keep class com.linqi.campus_hub.CampusWidgetRefreshReceiver { *; }

# Flutter's optional Play Store deferred components are unused in standalone APKs
-dontwarn com.google.android.play.core.**
