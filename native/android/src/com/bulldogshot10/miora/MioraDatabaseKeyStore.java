package com.bulldogshot10.miora;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.security.KeyStore;
import java.security.SecureRandom;
import java.util.Arrays;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/**
 * Android Keystore adapter for the C++ SQLCipher repository.
 *
 * The wrapped database-key file is byte-for-byte compatible with the previous
 * Kotlin widget implementation: version byte, 12-byte GCM IV, and the
 * AES-256-GCM ciphertext plus 128-bit tag. No AAD is applied to this format.
 */
public final class MioraDatabaseKeyStore {
    private static final String KEYSTORE_PROVIDER = "AndroidKeyStore";
    private static final String WRAPPING_KEY_ALIAS =
            "com.bulldogshot10.miora.database-wrap-v1";
    private static final String WRAPPED_KEY_FILE = "miora-database-key-v1.bin";

    private static final byte FORMAT_VERSION = 1;
    private static final int AES_GCM_IV_BYTES = 12;
    private static final int DATABASE_KEY_BYTES = 32;
    private static final int GCM_TAG_BITS = 128;

    private MioraDatabaseKeyStore() {
    }

    public static synchronized byte[] getOrCreateDatabaseKey(Context context) throws Exception {
        Context appContext = context.getApplicationContext();
        File keyFile = new File(appContext.getNoBackupFilesDir(), WRAPPED_KEY_FILE);

        if (keyFile.isFile()) {
            return decryptExistingKey(keyFile, getOrCreateWrappingKey());
        }

        File databaseFile = new File(appContext.getDataDir(), "miora.sqlite3");
        if (databaseFile.exists() && !hasPlaintextSqliteHeader(databaseFile)) {
            throw new IOException(
                    "The encrypted database exists but its Android Keystore key file is missing. " +
                    "Refusing to create a replacement key.");
        }

        SecretKey wrappingKey = getOrCreateWrappingKey();
        byte[] databaseKey = new byte[DATABASE_KEY_BYTES];
        new SecureRandom().nextBytes(databaseKey);

        try {
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE, wrappingKey);
            byte[] iv = cipher.getIV();
            if (iv == null || iv.length != AES_GCM_IV_BYTES) {
                throw new IOException("Android Keystore returned an unexpected GCM IV length.");
            }

            byte[] ciphertext = cipher.doFinal(databaseKey);
            byte[] wrapped = new byte[1 + iv.length + ciphertext.length];
            wrapped[0] = FORMAT_VERSION;
            System.arraycopy(iv, 0, wrapped, 1, iv.length);
            System.arraycopy(ciphertext, 0, wrapped, 1 + iv.length, ciphertext.length);

            File temporaryFile = new File(keyFile.getParentFile(), WRAPPED_KEY_FILE + ".tmp");
            if (temporaryFile.exists() && !temporaryFile.delete()) {
                throw new IOException("Could not clear an incomplete wrapped-key file.");
            }

            try (FileOutputStream output = new FileOutputStream(temporaryFile)) {
                output.write(wrapped);
                output.getFD().sync();
            }

            try {
                Files.move(
                        temporaryFile.toPath(),
                        keyFile.toPath(),
                        StandardCopyOption.ATOMIC_MOVE);
            } catch (Exception error) {
                temporaryFile.delete();
                throw new IOException(
                        "Could not atomically store the wrapped database key.", error);
            } finally {
                Arrays.fill(ciphertext, (byte) 0);
                Arrays.fill(wrapped, (byte) 0);
            }

            return databaseKey;
        } catch (Exception error) {
            Arrays.fill(databaseKey, (byte) 0);
            throw error;
        }
    }

    private static SecretKey getOrCreateWrappingKey() throws Exception {
        KeyStore keyStore = KeyStore.getInstance(KEYSTORE_PROVIDER);
        keyStore.load(null);

        SecretKey existing = (SecretKey) keyStore.getKey(WRAPPING_KEY_ALIAS, null);
        if (existing != null) {
            return existing;
        }

        KeyGenerator generator = KeyGenerator.getInstance(
                KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER);
        generator.init(new KeyGenParameterSpec.Builder(
                WRAPPING_KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(256)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .setUserAuthenticationRequired(false)
                .build());
        return generator.generateKey();
    }

    private static byte[] decryptExistingKey(File file, SecretKey wrappingKey) throws Exception {
        byte[] wrapped = Files.readAllBytes(file.toPath());
        int expectedLength = 1 + AES_GCM_IV_BYTES + DATABASE_KEY_BYTES + (GCM_TAG_BITS / 8);
        if (wrapped.length != expectedLength || wrapped[0] != FORMAT_VERSION) {
            Arrays.fill(wrapped, (byte) 0);
            throw new IOException("The wrapped database key is malformed; refusing to replace it.");
        }

        byte[] iv = Arrays.copyOfRange(wrapped, 1, 1 + AES_GCM_IV_BYTES);
        byte[] ciphertext = Arrays.copyOfRange(wrapped, 1 + AES_GCM_IV_BYTES, wrapped.length);
        Arrays.fill(wrapped, (byte) 0);

        try {
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(
                    Cipher.DECRYPT_MODE,
                    wrappingKey,
                    new GCMParameterSpec(GCM_TAG_BITS, iv));
            byte[] databaseKey = cipher.doFinal(ciphertext);
            if (databaseKey.length != DATABASE_KEY_BYTES) {
                Arrays.fill(databaseKey, (byte) 0);
                throw new IOException("The unwrapped database key has an invalid length.");
            }
            return databaseKey;
        } finally {
            Arrays.fill(iv, (byte) 0);
            Arrays.fill(ciphertext, (byte) 0);
        }
    }

    private static boolean hasPlaintextSqliteHeader(File file) throws IOException {
        if (!file.isFile() || file.length() < 16L) {
            return false;
        }

        byte[] expected = new byte[] {
            0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66,
            0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00
        };
        byte[] actual = new byte[expected.length];

        try (FileInputStream input = new FileInputStream(file)) {
            int offset = 0;
            while (offset < actual.length) {
                int count = input.read(actual, offset, actual.length - offset);
                if (count < 0) {
                    return false;
                }
                offset += count;
            }
            return Arrays.equals(actual, expected);
        } finally {
            Arrays.fill(actual, (byte) 0);
            Arrays.fill(expected, (byte) 0);
        }
    }
}
