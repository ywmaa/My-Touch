package com.ywmaa.mytouch.plugin;

import android.app.Activity;
import android.content.ClipData;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Intent;
import android.media.Image;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.media.MediaFormat;
import android.media.MediaMuxer;
import android.net.Uri;
import android.os.Build;
import android.provider.MediaStore;

import androidx.annotation.NonNull;
import androidx.core.content.FileProvider;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.ByteBuffer;

/**
 * My Touch's Android side (Engine.get_singleton("MyTouchAndroid") in GDScript):
 * MP4 (H.264) encoding with MediaCodec and MediaMuxer, saving videos to the gallery, and the system
 * share sheet. Methods return "" when they worked, else the error (booleans for yes / no answers).
 * Video calls come from the export's worker thread, one export at a time.
 */
public class MyTouchAndroid extends GodotPlugin {
    private static final String MIME_AVC = "video/avc";
    /** Microseconds to wait for the encoder's buffers. */
    private static final long TIMEOUT_US = 10000;

    private MediaCodec codec;
    private MediaMuxer muxer;
    private int track = -1;
    private boolean muxerStarted = false;
    private int width, height, fps;
    private long frameIndex = 0;
    private final MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
    /** The last frame converted to YUV 4:2:0 (held frames are queued again without converting). */
    private byte[] y, u, v;

    public MyTouchAndroid(Godot godot) {
        super(godot);
    }

    @NonNull
    @Override
    public String getPluginName() {
        return "MyTouchAndroid";
    }

    // ---------------------------------------------------------------------------------------
    //   MP4 encoding

    /** Whether the device has an H.264 encoder. */
    @UsedByGodot
    public boolean canEncodeVideo() {
        for (MediaCodecInfo codecInfo : new MediaCodecList(MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
            if (!codecInfo.isEncoder()) continue;
            for (String type : codecInfo.getSupportedTypes()) {
                if (type.equalsIgnoreCase(MIME_AVC)) return true;
            }
        }
        return false;
    }

    /** Starts an MP4 at [path] (a file path): [w] x [h] (even), [fps], [bitrate] bits per second. */
    @UsedByGodot
    public String videoBegin(String path, int w, int h, int frameRate, int bitrate) {
        videoRelease();
        try {
            width = w;
            height = h;
            fps = frameRate;
            frameIndex = 0;
            MediaFormat format = MediaFormat.createVideoFormat(MIME_AVC, w, h);
            format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);
            format.setInteger(MediaFormat.KEY_BIT_RATE, bitrate);
            format.setInteger(MediaFormat.KEY_FRAME_RATE, frameRate);
            format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1);
            codec = MediaCodec.createEncoderByType(MIME_AVC);
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
            codec.start();
            muxer = new MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
            return "";
        } catch (Exception e) {
            videoRelease();
            return "Could not start the video encoder: " + e;
        }
    }

    /** Adds a frame ([rgb]: width * height * 3 bytes, rows from the top), [repeat] times. */
    @UsedByGodot
    public String videoAddFrame(byte[] rgb, int repeat) {
        if (codec == null) return "No video started";
        if (rgb.length < width * height * 3) return "The frame is smaller than the video";
        try {
            toYuv(rgb);
            for (int r = 0; r < repeat; r++) {
                int index;
                while ((index = codec.dequeueInputBuffer(TIMEOUT_US)) < 0) {
                    drain(false);
                }
                Image image = codec.getInputImage(index);
                if (image == null) return "The encoder gave no input image";
                fill(image);
                codec.queueInputBuffer(index, 0, width * height * 3 / 2, frameIndex * 1000000L / fps, 0);
                frameIndex++;
                drain(false);
            }
            return "";
        } catch (Exception e) {
            videoRelease();
            return "Encoding failed: " + e;
        }
    }

    /** Ends the video and writes the file. */
    @UsedByGodot
    public String videoFinish() {
        if (codec == null) return "No video started";
        try {
            int index;
            while ((index = codec.dequeueInputBuffer(TIMEOUT_US)) < 0) {
                drain(false);
            }
            codec.queueInputBuffer(index, 0, 0, frameIndex * 1000000L / fps, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
            drain(true);
            if (!muxerStarted) {
                videoRelease();
                return "The encoder gave no video";
            }
            videoRelease();
            return "";
        } catch (Exception e) {
            videoRelease();
            return "Finishing the video failed: " + e;
        }
    }

    /** Stops and frees the encoder (also to cancel). */
    @UsedByGodot
    public void videoRelease() {
        try {
            if (codec != null) {
                codec.stop();
            }
        } catch (Exception ignored) {
        }
        if (codec != null) {
            codec.release();
            codec = null;
        }
        try {
            if (muxer != null && muxerStarted) {
                muxer.stop();
            }
        } catch (Exception ignored) {
        }
        if (muxer != null) {
            muxer.release();
            muxer = null;
        }
        muxerStarted = false;
        track = -1;
        y = u = v = null;
    }

    /** Moves what the encoder made into the file; [end]: until the end of the stream. */
    private void drain(boolean end) {
        int waits = 0;
        while (true) {
            int index = codec.dequeueOutputBuffer(info, end ? TIMEOUT_US : 0);
            if (index == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!end || ++waits > 500) return; // (5 s without output at the end: give up)
                continue;
            }
            if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track = muxer.addTrack(codec.getOutputFormat()); // Holds the SPS / PPS
                muxer.start();
                muxerStarted = true;
                continue;
            }
            if (index < 0) continue;
            ByteBuffer data = codec.getOutputBuffer(index);
            if ((info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                info.size = 0; // Already in the output format
            }
            if (info.size > 0 && muxerStarted && data != null) {
                data.position(info.offset);
                data.limit(info.offset + info.size);
                muxer.writeSampleData(track, data, info);
            }
            codec.releaseOutputBuffer(index, false);
            if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return;
        }
    }

    /** RGB to YUV 4:2:0 (BT.601, limited range: what players expect from H.264). */
    private void toYuv(byte[] rgb) {
        int cw = width / 2, ch = height / 2;
        if (y == null || y.length != width * height) {
            y = new byte[width * height];
            u = new byte[cw * ch];
            v = new byte[cw * ch];
        }
        for (int j = 0; j < height; j++) {
            for (int i = 0; i < width; i++) {
                int p = (j * width + i) * 3;
                int r = rgb[p] & 0xff, g = rgb[p + 1] & 0xff, b = rgb[p + 2] & 0xff;
                y[j * width + i] = (byte) (((66 * r + 129 * g + 25 * b + 128) >> 8) + 16);
            }
        }
        for (int j = 0; j < ch; j++) {
            for (int i = 0; i < cw; i++) { // The average of each 2 x 2 block
                int r = 0, g = 0, b = 0;
                for (int dy = 0; dy < 2; dy++) {
                    for (int dx = 0; dx < 2; dx++) {
                        int p = ((j * 2 + dy) * width + i * 2 + dx) * 3;
                        r += rgb[p] & 0xff;
                        g += rgb[p + 1] & 0xff;
                        b += rgb[p + 2] & 0xff;
                    }
                }
                r >>= 2;
                g >>= 2;
                b >>= 2;
                u[j * cw + i] = (byte) (((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128);
                v[j * cw + i] = (byte) (((112 * r - 94 * g - 18 * b + 128) >> 8) + 128);
            }
        }
    }

    /** Copies the converted frame into the encoder's image, whatever its layout (planar or not). */
    private void fill(Image image) {
        Image.Plane[] planes = image.getPlanes();
        copyPlane(planes[0], y, width, height);
        copyPlane(planes[1], u, width / 2, height / 2);
        copyPlane(planes[2], v, width / 2, height / 2);
    }

    private static void copyPlane(Image.Plane plane, byte[] source, int w, int h) {
        ByteBuffer buffer = plane.getBuffer();
        int rowStride = plane.getRowStride();
        int pixelStride = plane.getPixelStride();
        for (int j = 0; j < h; j++) {
            int row = j * rowStride;
            if (pixelStride == 1) {
                buffer.position(row);
                buffer.put(source, j * w, w);
            } else { // Interleaved (NV12 / NV21): every other byte
                for (int i = 0; i < w; i++) {
                    buffer.put(row + i * pixelStride, source[j * w + i]);
                }
            }
        }
    }

    // ---------------------------------------------------------------------------------------
    //   Gallery and sharing

    /**
     * Copies a video file into the gallery (Movies/My Touch). Returns its content:// URI, or ""
     * (before Android 10 the app would need a storage permission: it isn't asked for).
     */
    @UsedByGodot
    public String saveVideoToGallery(String path, String name, String mime) {
        Activity activity = getActivity();
        if (activity == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return "";
        ContentResolver resolver = activity.getContentResolver();
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
        values.put(MediaStore.MediaColumns.MIME_TYPE, mime);
        values.put(MediaStore.MediaColumns.RELATIVE_PATH, "Movies/My Touch");
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri uri = resolver.insert(MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values);
        if (uri == null) return "";
        try (InputStream in = new FileInputStream(path); OutputStream out = resolver.openOutputStream(uri)) {
            if (out == null) throw new Exception("no output");
            byte[] buffer = new byte[1 << 16];
            int count;
            while ((count = in.read(buffer)) > 0) {
                out.write(buffer, 0, count);
            }
        } catch (Exception e) {
            resolver.delete(uri, null, null);
            return "";
        }
        values.clear();
        values.put(MediaStore.MediaColumns.IS_PENDING, 0);
        resolver.update(uri, values, null, null);
        return uri.toString();
    }

    /**
     * Opens the system share sheet for a file: a path in the app's folders, or a content:// URI.
     * [text]: a caption some apps take.
     */
    @UsedByGodot
    public String shareFile(String path, String mime, String title, String text) {
        Activity activity = getActivity();
        if (activity == null) return "No activity";
        try {
            Uri uri = path.startsWith("content://") ? Uri.parse(path)
                    : FileProvider.getUriForFile(activity, activity.getPackageName() + ".mytouch.fileprovider", new File(path));
            Intent send = new Intent(Intent.ACTION_SEND);
            send.setType(mime);
            send.putExtra(Intent.EXTRA_STREAM, uri);
            if (!text.isEmpty()) send.putExtra(Intent.EXTRA_TEXT, text);
            send.setClipData(ClipData.newRawUri("", uri)); // So the chooser's preview can read it too
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            Intent chooser = Intent.createChooser(send, title);
            activity.runOnUiThread(() -> activity.startActivity(chooser));
            return "";
        } catch (Exception e) {
            return "Could not share: " + e;
        }
    }
}
