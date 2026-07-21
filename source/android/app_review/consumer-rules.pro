# Godot resolves the plugin class by name from the AndroidManifest meta-data,
# so R8 must not rename or strip it.
-keep class dev.funkymuse.godot.appreview.** { *; }
