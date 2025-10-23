using System;
using System.IO;
using System.IO.Compression;
using System.Linq;

class Program
{
    static int Main(string[] args)
    {
        if (args.Length == 0)
        {
            Console.Error.WriteLine("Usage: RepackApkTool <apkPath>");
            return 2;
        }
        var apk = args[0];
        if (!File.Exists(apk))
        {
            Console.Error.WriteLine($"APK not found: {apk}");
            return 3;
        }
        var dir = Path.GetDirectoryName(apk) ?? ".";
        var baseName = Path.GetFileNameWithoutExtension(apk);
        var temp = Path.Combine(dir, baseName + "-repack-temp.apk");
        var outPath = Path.Combine(dir, baseName + "-repacked.apk");
        if (File.Exists(temp)) File.Delete(temp);
        if (File.Exists(outPath)) File.Delete(outPath);
        try
        {
            using (var fsIn = File.OpenRead(apk))
            using (var zipIn = new ZipArchive(fsIn, ZipArchiveMode.Read, leaveOpen: false))
            {
                Console.WriteLine($"Input APK entries: {zipIn.Entries.Count}");
                foreach (var e in zipIn.Entries.Take(200))
                {
                    Console.WriteLine($"ENTRY: '{e.FullName}' length={e.Length} compressed={e.CompressedLength}");
                }
            }

            using (var fsIn = File.OpenRead(apk))
            using (var zipIn = new ZipArchive(fsIn, ZipArchiveMode.Read, leaveOpen: false))
            using (var fsOut = File.Open(temp, FileMode.CreateNew))
            using (var zipOut = new ZipArchive(fsOut, ZipArchiveMode.Create, leaveOpen: false))
            {
                int outCount = 0;
                var outNames = new System.Collections.Generic.List<string>();
                foreach (var entry in zipIn.Entries)
                {
                    var name = entry.FullName;
                    var compress = CompressionLevel.Optimal;
                    // For Android R+ the resources.arsc must be stored (uncompressed) and 4-byte aligned.
                    if (name.StartsWith("lib/", StringComparison.OrdinalIgnoreCase) || name.StartsWith("lib\\", StringComparison.OrdinalIgnoreCase)
                        || string.Equals(name, "resources.arsc", StringComparison.OrdinalIgnoreCase))
                        compress = CompressionLevel.NoCompression;
                    var newEntry = zipOut.CreateEntry(name, compress);
                    using (var inStream = entry.Open())
                    using (var outStream = newEntry.Open())
                    {
                        inStream.CopyTo(outStream);
                    }
                    outCount++;
                    if (outNames.Count < 200)
                        outNames.Add(name);
                }

                Console.WriteLine($"Output entries (created): {outCount}");
                foreach (var eName in outNames)
                {
                    Console.WriteLine($"OUT: '{eName}'");
                }
            }

            File.Move(temp, outPath);
            Console.WriteLine($"Repacked APK: {outPath}");
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("Repack failed: " + ex);
            if (File.Exists(temp)) File.Delete(temp);
            return 1;
        }
    }
}
