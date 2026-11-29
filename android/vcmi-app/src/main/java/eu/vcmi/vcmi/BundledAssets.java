package eu.vcmi.vcmi;

import android.content.Context;
import android.content.res.AssetManager;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;

import eu.vcmi.vcmi.util.Log;

/**
 * Copies the ready-to-play Heroes III assets bundled in the APK's assets/
 * into the writable VCMI data root on first launch.
 *
 * The external data root is the highest-priority data path on Android, so
 * VCMI finds the game data immediately and never shows the setup wizard.
 */
public final class BundledAssets
{
    private static final String ASSET_ROOT = "vcmi-data";
    private static final String MARKER = ".ready-to-play-data";

    private BundledAssets()
    {
    }

    public static void extractIfNeeded(Context context)
    {
        File dataRoot = Storage.getVcmiDataDir(context);
        File marker = new File(dataRoot, MARKER);
        if (marker.exists())
            return;

        Log.i("[ready-to-play] Extracting bundled H3 assets to " + dataRoot);
        AssetManager assets = context.getAssets();
        try
        {
            copyAssets(assets, ASSET_ROOT, dataRoot);
            FileOutputStream markerOut = new FileOutputStream(marker);
            markerOut.write("bundled ready-to-play assets v1\n".getBytes("UTF-8"));
            markerOut.close();
            Log.i("[ready-to-play] Extraction done");
        }
        catch (IOException e)
        {
            Log.e("[ready-to-play] Extraction failed: " + e);
        }
    }

    private static void copyAssets(AssetManager assets, String assetPath, File destDir) throws IOException
    {
        String[] entries = assets.list(assetPath);
        if (entries == null || entries.length == 0)
        {
            // a regular file
            File dest = destDir;
            File parent = dest.getParentFile();
            if (parent != null && !parent.exists() && !parent.mkdirs())
                throw new IOException("Cannot create " + parent);
            InputStream in = assets.open(assetPath);
            OutputStream out = new FileOutputStream(dest);
            byte[] buffer = new byte[65536];
            int count;
            while ((count = in.read(buffer)) != -1)
                out.write(buffer, 0, count);
            out.close();
            in.close();
            return;
        }

        if (!destDir.exists() && !destDir.mkdirs())
            throw new IOException("Cannot create " + destDir);
        for (String entry : entries)
            copyAssets(assets, assetPath + "/" + entry, new File(destDir, entry));
    }
}
