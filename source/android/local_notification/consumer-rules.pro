# Godot resolves the plugin class by name from the AndroidManifest meta-data, and the
# two receivers are named in the manifest too, so R8 must not rename or strip any of it.
-keep class dev.funkymuse.godot.localnotification.** { *; }
