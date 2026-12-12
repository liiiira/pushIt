package app.pushit.pushit

import androidx.core.content.FileProvider

/**
 * Lets the platform apps read the videos kept for assisted posting
 * (res/xml/assisted_paths.xml). Its own class, so it never clashes with a
 * plugin's FileProvider in the merged manifest.
 */
class AssistedVideoProvider : FileProvider()
