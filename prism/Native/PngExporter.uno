using Uno;
using Uno.Compiler.ExportTargetInterop;
using Uno.Graphics;
using Uno.IO;
using Uno.Runtime.InteropServices;
using Fuse;
using OpenGL;

namespace PrismNative
{
    [DotNetType("System.Drawing.Imaging.PixelFormat")]
    extern(DOTNET) internal enum GdiPixelFormat
    {
        Format32bppPArgb = 925707,
        Format32bppArgb = 2498570,
    }

    [DotNetType("System.Drawing.RotateFlipType")]
    extern(DOTNET) internal enum GdiRotateFlipType
    {
        RotateNoneFlipY = 6,
    }

    [DotNetType("System.Drawing.Imaging.ImageFormat")]
    extern(DOTNET) internal sealed class GdiImageFormat
    {
        public static extern GdiImageFormat Png { get; }
    }

    [DotNetType("System.Drawing.Bitmap")]
    extern(DOTNET) internal sealed class GdiBitmap : IDisposable
    {
        public extern GdiBitmap(int width, int height, int stride, GdiPixelFormat format, IntPtr scan0);
        public extern void RotateFlip(GdiRotateFlipType rotateFlipType);
        public extern void Save(string filename, GdiImageFormat format);
        public extern void Dispose();
    }
}

public static class PngExporter
{
    public static string ExportCurrentGraph(DrawContext dc, ShaderGraphEngine engine, int width, int height, string fileName)
    {
        if (engine == null)
            throw new Exception("ShaderGraphEngine is not initialized.");

        int w = Math.Clamp(width, 64, 3840);
        int h = Math.Clamp(height, 64, 2160);

        if defined(OPENGL)
        {
            var rgba = engine.RenderForExport(dc, w, h);
            if (rgba == null || rgba.Length != w * h * 4)
                throw new Exception("Failed to capture export framebuffer pixels.");

            var outPath = ResolveExportPath(fileName);
            SaveRgbaAsPng(rgba, w, h, outPath);
            return outPath;
        }
        else
        {
            throw new Exception("PNG export requires an OpenGL context.");
        }
    }

    static string ResolveExportPath(string fileName)
    {
        string baseDir;
        if defined(ANDROID || iOS)
            baseDir = Directory.GetUserDirectory(UserDirectory.Data);
        else
            baseDir = Directory.GetCurrentDirectory();
        string exportsDir = Uno.IO.Path.Combine(baseDir, "exports");
        if (!Directory.Exists(exportsDir))
            Directory.CreateDirectory(exportsDir);

        string safeName = fileName;
        if (string.IsNullOrEmpty(safeName))
        {
            long ticks = Uno.Diagnostics.Clock.GetTicks();
            safeName = "prism-" + ticks.ToString() + ".png";
        }
        else
        {
            // Keep bare filename inside exports/ unless caller explicitly passed a rooted path.
            if (Uno.IO.Path.IsPathRooted(safeName))
            {
                string parent = Uno.IO.Path.GetDirectoryName(safeName);
                if (!string.IsNullOrEmpty(parent) && !Directory.Exists(parent))
                    Directory.CreateDirectory(parent);
                return safeName;
            }
            if (!safeName.EndsWith(".png"))
                safeName = safeName + ".png";
        }

        return Uno.IO.Path.Combine(exportsDir, safeName);
    }

    static void SaveRgbaAsPng(byte[] rgba, int w, int h, string outPath)
    {
        if defined(DOTNET && HOST_WINDOWS)
        {
            // OpenGL returns RGBA; GDI+ Format32bppArgb expects BGRA byte order on little-endian.
            int len = w * h * 4;
            for (int i = 0; i < len; i += 4)
            {
                byte r = rgba[i];
                rgba[i] = rgba[i + 2];
                rgba[i + 2] = r;
                rgba[i + 3] = 255;
            }

            var handle = GCHandle.Alloc(rgba, GCHandleType.Pinned);
            try
            {
                var ptr = handle.AddrOfPinnedObject();
                var bmp = new PrismNative.GdiBitmap(w, h, w * 4, PrismNative.GdiPixelFormat.Format32bppArgb, ptr);
                try
                {
                    // OpenGL ReadPixels origin is bottom-left; PNG origin is top-left.
                    bmp.RotateFlip(PrismNative.GdiRotateFlipType.RotateNoneFlipY);
                    bmp.Save(outPath, PrismNative.GdiImageFormat.Png);
                }
                finally
                {
                    bmp.Dispose();
                }
            }
            finally
            {
                handle.Free();
            }
        }
        else if defined(ANDROID)
        {
            // OpenGL ReadPixels origin is bottom-left; Android Bitmap origin is top-left (RGBA byte order).
            int rowBytes = w * 4;
            var flipped = new byte[rowBytes * h];
            for (int y = 0; y < h; y++)
            {
                int srcRow = (h - 1 - y) * rowBytes;
                int dstRow = y * rowBytes;
                for (int x = 0; x < rowBytes; x += 4)
                {
                    flipped[dstRow + x] = rgba[srcRow + x];
                    flipped[dstRow + x + 1] = rgba[srcRow + x + 1];
                    flipped[dstRow + x + 2] = rgba[srcRow + x + 2];
                    flipped[dstRow + x + 3] = 255;
                }
            }
            var err = SaveRgbaAsPngAndroid(flipped, w, h, outPath);
            if (err != null)
                throw new Exception("Android PNG export failed: " + err);
        }
        else
        {
            throw new Exception("PNG export is not implemented for this target.");
        }
    }

    [Foreign(Language.Java)]
    extern(ANDROID) static string SaveRgbaAsPngAndroid(byte[] rgba, int w, int h, string outPath)
    @{
        android.graphics.Bitmap bmp = null;
        java.io.FileOutputStream fos = null;
        try {
            byte[] bytes = rgba.copyArray();
            bmp = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.ARGB_8888);
            bmp.copyPixelsFromBuffer(java.nio.ByteBuffer.wrap(bytes));
            fos = new java.io.FileOutputStream(outPath);
            if (!bmp.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, fos)) {
                return "Bitmap.compress returned false";
            }
            fos.flush();
            return null;
        } catch (Exception e) {
            return e.getMessage() != null ? e.getMessage() : e.toString();
        } finally {
            if (fos != null) {
                try { fos.close(); } catch (Exception ignored) {}
            }
            if (bmp != null) {
                bmp.recycle();
            }
        }
    @}
}
