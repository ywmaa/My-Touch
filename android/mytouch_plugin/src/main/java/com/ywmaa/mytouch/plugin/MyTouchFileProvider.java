package com.ywmaa.mytouch.plugin;

import androidx.core.content.FileProvider;

/**
 * The share sheet's access to the files My Touch shares. Its own class: Godot's library already
 * declares androidx's FileProvider (for its own paths), and one class can only be declared once.
 */
public class MyTouchFileProvider extends FileProvider {
}
