# Godot resolves the plugin class by name from the AndroidManifest meta-data, so R8 must not
# rename or strip it. Crashlytics stack traces stay readable with file names and line numbers.
-keep class dev.funkymuse.godot.firebase.** { *; }
-keepattributes SourceFile,LineNumberTable
