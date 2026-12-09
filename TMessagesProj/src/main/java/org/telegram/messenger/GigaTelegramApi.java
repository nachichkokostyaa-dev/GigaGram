package org.telegram.messenger;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.AtomicFile;

import org.telegram.tgnet.ConnectionsManager;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.util.Locale;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

public final class GigaTelegramApi {
    private static final String KEY_ALIAS = "gigagram.telegram_api";
    private static final int IV_BYTES = 12;
    private static final int HASH_BYTES = 32;
    private static final int TAG_BYTES = 16;
    private static final byte FILE_VERSION = 1;

    private static volatile boolean configured;

    private GigaTelegramApi() {
    }

    public static boolean isReady() {
        return !ApplicationLoader.applicationLoaderInstance.usesOwnTelegramApiCredentials() || configured;
    }

    public static boolean isValidId(String value) {
        try {
            int id = Integer.parseInt(value);
            return id > 0 && id != 4;
        } catch (NumberFormatException ignored) {
            return false;
        }
    }

    public static boolean isValidHash(String value) {
        return value.matches("[0-9a-fA-F]{32}");
    }

    public static void load(Context context) {
        try {
            byte[] data = credentialsFile(context).readFully();
            if (data.length != 1 + IV_BYTES + Integer.BYTES + HASH_BYTES + TAG_BYTES
                    || data[0] != FILE_VERSION) {
                return;
            }
            SecretKey key = getKey(false);
            if (key == null) {
                return;
            }
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(TAG_BYTES * 8, data, 1, IV_BYTES));
            ByteBuffer decoded = ByteBuffer.wrap(cipher.doFinal(data, 1 + IV_BYTES, data.length - 1 - IV_BYTES));
            int id = decoded.getInt();
            byte[] hashBytes = new byte[HASH_BYTES];
            decoded.get(hashBytes);
            String hash = new String(hashBytes, StandardCharsets.US_ASCII);
            if (isValidId(Integer.toString(id)) && isValidHash(hash)) {
                apply(id, hash);
            }
        } catch (GeneralSecurityException | IOException | java.security.ProviderException ignored) {
            // A missing or unreadable local configuration can be entered again at login.
        }
    }

    public static boolean save(Context context, String idValue, String hashValue) {
        if (!isValidId(idValue) || !isValidHash(hashValue)) {
            return false;
        }

        int id = Integer.parseInt(idValue);
        String hash = hashValue.toLowerCase(Locale.ROOT);
        AtomicFile file = credentialsFile(context);
        FileOutputStream output = null;
        try {
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE, getKey(true));
            byte[] iv = cipher.getIV();
            if (iv.length != IV_BYTES) {
                return false;
            }
            byte[] plaintext = ByteBuffer.allocate(Integer.BYTES + HASH_BYTES)
                    .putInt(id).put(hash.getBytes(StandardCharsets.US_ASCII)).array();
            byte[] ciphertext = cipher.doFinal(plaintext);
            output = file.startWrite();
            output.write(FILE_VERSION);
            output.write(iv);
            output.write(ciphertext);
            file.finishWrite(output);
        } catch (GeneralSecurityException | IOException | java.security.ProviderException ignored) {
            file.failWrite(output);
            return false;
        }

        ConnectionsManager.setApiId(id);
        apply(id, hash);
        return true;
    }

    private static void apply(int id, String hash) {
        BuildVars.APP_ID = id;
        BuildVars.APP_HASH = hash;
        configured = true;
    }

    private static AtomicFile credentialsFile(Context context) {
        return new AtomicFile(new File(context.getNoBackupFilesDir(), "telegram-api.bin"));
    }

    private static SecretKey getKey(boolean create) throws GeneralSecurityException, IOException {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        SecretKey existing = (SecretKey) store.getKey(KEY_ALIAS, null);
        if (existing != null || !create) {
            return existing;
        }
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        generator.init(new KeyGenParameterSpec.Builder(KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build());
        return generator.generateKey();
    }
}
