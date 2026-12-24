package com.solusikoding.in_app_update_all;

import androidx.core.content.FileProvider;

/** Own subclass so the manifest entry never merges with another plugin's FileProvider. */
public class UpdateFileProvider extends FileProvider {}
