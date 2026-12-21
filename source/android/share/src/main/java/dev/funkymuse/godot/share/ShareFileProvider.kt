package dev.funkymuse.godot.share

import androidx.core.content.FileProvider

/**
 * androidx's FileProvider under the kit's own class name. The manifest merge keys a
 * provider by its class name, so a plain FileProvider would collide with the game's
 * own or another library's; a subclass never does.
 */
class ShareFileProvider : FileProvider()
