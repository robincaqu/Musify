package com.gokadzev.musify

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.io.File
import java.io.FileNotFoundException

/**
 * Lets Android Auto (another app) show the artwork Musify downloaded with
 * offline songs: content://<package>.artwork/<absolute path>. Read-only, and
 * only image files inside Musify's own data folder.
 */
class ArtworkProvider : ContentProvider() {
  override fun onCreate(): Boolean = true

  override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
    if (mode != "r") throw SecurityException("Artwork is read-only")
    val context = context ?: throw FileNotFoundException(uri.toString())
    val path = uri.path ?: throw FileNotFoundException(uri.toString())

    val root = File(context.applicationInfo.dataDir, "app_flutter").canonicalFile
    val file = File(path).canonicalFile
    val insideRoot = file.path.startsWith(root.path + File.separator)
    val isImage = file.extension.lowercase() in IMAGE_EXTENSIONS
    if (!insideRoot || !isImage) throw SecurityException("Not an artwork file")
    if (!file.isFile) throw FileNotFoundException(file.path)

    return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
  }

  override fun getType(uri: Uri): String? =
    when (uri.path?.substringAfterLast('.')?.lowercase()) {
      "jpg", "jpeg" -> "image/jpeg"
      "png" -> "image/png"
      "webp" -> "image/webp"
      else -> null
    }

  override fun query(
    uri: Uri,
    projection: Array<out String>?,
    selection: String?,
    selectionArgs: Array<out String>?,
    sortOrder: String?,
  ): Cursor? = null

  override fun insert(uri: Uri, values: ContentValues?): Uri? = null

  override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

  override fun update(
    uri: Uri,
    values: ContentValues?,
    selection: String?,
    selectionArgs: Array<out String>?,
  ): Int = 0

  private companion object {
    val IMAGE_EXTENSIONS = setOf("jpg", "jpeg", "png", "webp")
  }
}
