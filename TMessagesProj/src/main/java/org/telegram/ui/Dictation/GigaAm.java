package org.telegram.ui.Dictation;

import com.k2fsa.sherpa.onnx.FeatureConfig;
import com.k2fsa.sherpa.onnx.OfflineModelConfig;
import com.k2fsa.sherpa.onnx.OfflineNemoEncDecCtcModelConfig;
import com.k2fsa.sherpa.onnx.OfflineRecognizer;
import com.k2fsa.sherpa.onnx.OfflineRecognizerConfig;
import com.k2fsa.sherpa.onnx.OfflineStream;

import org.telegram.messenger.AndroidUtilities;
import org.telegram.messenger.ApplicationLoader;
import org.telegram.messenger.FileLog;
import org.telegram.utils.settings.SharedSettings;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.URL;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;

import javax.net.ssl.HttpsURLConnection;

/** Offline GigaAM v4 CTC transcription for voice and round-video messages. */
public final class GigaAm {
    public enum Engine { TELEGRAM, GIGAAM }

    public static final int MAX_DURATION_SECONDS = 300;
    private static final int SAMPLE_RATE = 16_000;
    private static final int CHUNK_SAMPLES = 28 * SAMPLE_RATE;
    private static final String MODEL_URL = "https://huggingface.co/ai-babai/gigaam-v4-onnx/resolve/"
            + "d39e2a200f596315acef7003d246b65a73e9a327/ctc-e2e/";
    private static final String MODEL = "model.int8.onnx";
    private static final String TOKENS = "tokens.txt";
    private static final long MODEL_SIZE = 242_080_937;
    private static final long TOKEN_SIZE = 843;
    private static final ExecutorService worker = Executors.newSingleThreadExecutor();
    private static final ArrayList<Runnable> listeners = new ArrayList<>();
    private static boolean downloading;
    private static boolean downloadFailed;

    private GigaAm() {}

    public static boolean selected() {
        return SharedSettings.gigaTranscriptionEngine.get() == Engine.GIGAAM;
    }

    private static File modelFile(String filename) {
        File dir = new File(ApplicationLoader.applicationContext.getNoBackupFilesDir(), "gigaam-v4-ctc");
        return new File(dir, filename);
    }

    public static boolean isReady() {
        return hasFile(MODEL, MODEL_SIZE) && hasFile(TOKENS, TOKEN_SIZE);
    }

    private static boolean hasFile(String name, long size) {
        File file = modelFile(name);
        return file.isFile() && file.length() == size;
    }

    public static boolean isDownloading() {
        return downloading;
    }

    public static boolean didDownloadFail() {
        return downloadFailed;
    }

    public static void addListener(Runnable listener) {
        listeners.add(listener);
    }

    public static void removeListener(Runnable listener) {
        listeners.remove(listener);
    }

    private static void notifyListeners() {
        for (Runnable listener : new ArrayList<>(listeners)) listener.run();
    }

    public static void download() {
        if (downloading || isReady()) return;
        downloadFailed = false;
        downloading = true;
        notifyListeners();
        worker.execute(() -> {
            boolean success = false;
            try {
                downloadFile(TOKENS, TOKEN_SIZE, "c6a37fab667d53c37e66835c90083808daa116c3993c5e93ce518b5a3896de6e");
                downloadFile(MODEL, MODEL_SIZE, "0f61ec8ca69517cb68e24531c5000053b80ab84cf7071cc294571edfae493462");
                success = isReady();
            } catch (Exception e) {
                FileLog.e("GigaAM model download failed", e);
            }
            final boolean complete = success;
            AndroidUtilities.runOnUIThread(() -> {
                downloading = false;
                downloadFailed = !complete;
                notifyListeners();
            });
        });
    }

    private static void downloadFile(String name, long size, String expectedHash) throws Exception {
        if (hasFile(name, size)) return;
        File target = modelFile(name);
        File folder = target.getParentFile();
        if (!folder.isDirectory() && !folder.mkdirs()) {
            throw new IOException("Unable to create the GigaAM model directory");
        }
        File partial = new File(folder, name + ".part");
        HttpsURLConnection connection = (HttpsURLConnection) new URL(MODEL_URL + name).openConnection();
        connection.setConnectTimeout(20_000);
        connection.setReadTimeout(35_000);
        MessageDigest sha256 = MessageDigest.getInstance("SHA-256");
        try {
            if (connection.getResponseCode() != HttpsURLConnection.HTTP_OK) {
                throw new IOException("GigaAM download returned HTTP " + connection.getResponseCode());
            }
            long downloaded = 0;
            try (InputStream input = connection.getInputStream(); FileOutputStream output = new FileOutputStream(partial)) {
                byte[] buffer = new byte[64 * 1024];
                int count;
                while ((count = input.read(buffer)) != -1) {
                    downloaded += count;
                    if (downloaded > size) throw new IOException("Unexpected GigaAM file size");
                    sha256.update(buffer, 0, count);
                    output.write(buffer, 0, count);
                }
            }
            StringBuilder hash = new StringBuilder(64);
            for (byte value : sha256.digest()) {
                hash.append(Character.forDigit((value & 0xff) >>> 4, 16));
                hash.append(Character.forDigit(value & 0xf, 16));
            }
            if (downloaded != size || !expectedHash.contentEquals(hash) || !partial.renameTo(target)) {
                throw new IOException("Unable to validate or store the GigaAM model");
            }
        } finally {
            connection.disconnect();
            partial.delete();
        }
    }

    public static Runnable transcribeFile(String path, DictationAsr.FileListener listener) {
        AtomicBoolean cancelled = new AtomicBoolean();
        worker.execute(() -> {
            if (cancelled.get()) return;
            String text = null;
            try {
                if (isReady()) {
                    float[] pcm = DictationAsr.decodeSafely(path);
                    if (pcm != null && !cancelled.get() && pcm.length <= MAX_DURATION_SECONDS * SAMPLE_RATE) {
                        text = recognize(pcm, cancelled);
                    }
                }
            } catch (RuntimeException | LinkageError | OutOfMemoryError e) {
                FileLog.e("GigaAM transcription failed", e);
            }
            final String result = text;
            AndroidUtilities.runOnUIThread(() -> {
                if (!cancelled.get()) listener.onText(result, null, true);
            });
        });
        return () -> cancelled.set(true);
    }

    private static String recognize(float[] pcm, AtomicBoolean cancelled) {
        FeatureConfig features = new FeatureConfig();
        features.setSampleRate(SAMPLE_RATE);
        features.setFeatureDim(64);
        OfflineNemoEncDecCtcModelConfig ctc = new OfflineNemoEncDecCtcModelConfig();
        ctc.setModel(modelFile(MODEL).getAbsolutePath());
        OfflineModelConfig model = new OfflineModelConfig();
        model.setNemo(ctc);
        model.setTokens(modelFile(TOKENS).getAbsolutePath());
        model.setNumThreads(2);
        model.setProvider("cpu");
        OfflineRecognizerConfig config = new OfflineRecognizerConfig();
        config.setFeatConfig(features);
        config.setModelConfig(model);
        OfflineRecognizer recognizer = new OfflineRecognizer(null, config);
        StringBuilder text = new StringBuilder();
        try {
            for (int start = 0; start + SAMPLE_RATE / 50 <= pcm.length && !cancelled.get();) {
                int end = Math.min(start + CHUNK_SAMPLES, pcm.length);
                if (end < pcm.length) end = findQuietCut(pcm, end);
                OfflineStream stream = recognizer.createStream();
                try {
                    stream.acceptWaveform(Arrays.copyOfRange(pcm, start, end), SAMPLE_RATE);
                    recognizer.decode(stream);
                    String part = recognizer.getResult(stream).getText().trim();
                    if (!part.isEmpty()) {
                        if (text.length() > 0) text.append(' ');
                        text.append(part);
                    }
                } finally {
                    stream.release();
                }
                start = end;
            }
            return text.toString();
        } finally {
            recognizer.release();
        }
    }

    private static int findQuietCut(float[] pcm, int maxEnd) {
        int window = SAMPLE_RATE / 50;
        int best = maxEnd;
        float lowestEnergy = Float.MAX_VALUE;
        for (int end = maxEnd; end > maxEnd - SAMPLE_RATE * 2; end -= window) {
            float energy = 0;
            for (int i = end - window; i < end; i++) energy += pcm[i] * pcm[i];
            if (energy < lowestEnergy) {
                lowestEnergy = energy;
                best = end;
            }
        }
        return best;
    }
}
