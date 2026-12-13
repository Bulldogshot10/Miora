package com.bulldogshot10.miora

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.IOException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Encrypted per-widget draft storage, wire-compatible with the previous widget. */
internal object MioraWidgetDraftKeyStore {
    private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
    private const val KEY_ALIAS = "com.bulldogshot10.miora.widget-draft-v1"
    private const val FORMAT_VERSION: Byte = 1
    private const val IV_BYTES = 12
    private const val TAG_BITS = 128

    @Synchronized
    fun encryptWidgetDraft(widgetId: Int, plaintext: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val iv = cipher.iv
        check(iv.size == IV_BYTES) { "Unexpected widget draft IV length." }
        cipher.updateAAD(aad(widgetId))
        val plainBytes = plaintext.toByteArray(Charsets.UTF_8)
        val ciphertext = try { cipher.doFinal(plainBytes) } finally { plainBytes.fill(0) }
        val result = ByteArray(1 + iv.size + ciphertext.size)
        result[0] = FORMAT_VERSION
        System.arraycopy(iv, 0, result, 1, iv.size)
        System.arraycopy(ciphertext, 0, result, 1 + iv.size, ciphertext.size)
        iv.fill(0)
        ciphertext.fill(0)
        return try { Base64.encodeToString(result, Base64.NO_WRAP) } finally { result.fill(0) }
    }

    @Synchronized
    fun decryptWidgetDraft(widgetId: Int, encryptedValue: String): String {
        val encrypted = Base64.decode(encryptedValue, Base64.NO_WRAP)
        val minimumLength = 1 + IV_BYTES + TAG_BITS / 8
        if (encrypted.size < minimumLength || encrypted[0] != FORMAT_VERSION) {
            encrypted.fill(0)
            throw IOException("The encrypted widget draft is malformed.")
        }
        val iv = encrypted.copyOfRange(1, 1 + IV_BYTES)
        val ciphertext = encrypted.copyOfRange(1 + IV_BYTES, encrypted.size)
        encrypted.fill(0)
        try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(TAG_BITS, iv))
            cipher.updateAAD(aad(widgetId))
            val plaintext = cipher.doFinal(ciphertext)
            return try { String(plaintext, Charsets.UTF_8) } finally { plaintext.fill(0) }
        } finally {
            iv.fill(0)
            ciphertext.fill(0)
        }
    }

    private fun aad(widgetId: Int): ByteArray =
        "com.bulldogshot10.miora.widget-draft.v1:$widgetId".toByteArray(Charsets.UTF_8)

    private fun getOrCreateKey(): SecretKey {
        val store = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        val existing = store.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setKeySize(256)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .setUserAuthenticationRequired(false)
                .build(),
        )
        return generator.generateKey()
    }
}
