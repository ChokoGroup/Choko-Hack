using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;

namespace ChaManager
{
    static class RecoveryImage
    {
        static readonly Dictionary<string, string> Known = new Dictionary<string, string> {
            { "boot.scr", "64b775a295a159db112676ccfb47e433477ad9b072fb092ade73ee04901f81cc" },
            { "script.bin", "12dcc8d6f8e40c552b648792da5f7548d537c35966e1d236e8f0e2e96a2774b4" },
            { "u-boot-sunxi-with-spl.bin", "fb4b371fea7ab2488161629901e54235039b7269cbc2eb7104a5a7dc2830e3f8" },
            { "uInitrd", "fb07ab373147c928a4d4c2eded79df861f74ca353b965d073f76bc6cc3491d45" },
            { "zImage", "f93341943c16945066d8ddfe9b290651f8754c5ea98fd00ff8d9aeeb1829b4f9" }
        };
        internal static readonly Dictionary<string, string[]> Native = new Dictionary<string, string[]> {
            { "NATIVE.ZIM", new[] { "de3c3a02a6a5e07075968ea3810a1df8e922810849486d67d1a414599d46b016",
                "d1d35fde176e2c6f3462936742f3fb4550a07a746c6a2238da319f12a47e67e2" } },
            { "NATIVE.DTB", new[] { "e3d2574cabd7b868019b245aaa761f75108f527f130f8e6ead3a8c3469f45717" } },
            { "CONFIGFS.KO", new[] { "8123e8eac37c62ef8616592ec3d41b196c0e81a55b84b782dec3aab6975232fb" } },
            { "COMPOSE.KO", new[] { "3a70b4cba0ffc983606cd2620c21dce8ba279a536866cb4bf771692a4f2f83ae" } },
            { "USBHID.KO", new[] { "6059eed43935603312b3d6adae88cbcfaf0dfc3107089463e35690c497c721f9" } }
        };

        internal static void CopyVerified(string package, string destination)
        {
            using (var input = File.OpenRead(package))
            using (var archive = new ZipArchive(input, ZipArchiveMode.Read))
            {
                foreach (var entry in Known)
                {
                    string target = Path.Combine(destination, entry.Key);
                    Extract(archive, "CHA_FEL_MODE/h3/" + entry.Key, target);
                    if (Pack.Hash(target) != entry.Value)
                        throw new IOException(entry.Key + " does not match the supported Choko H3 recovery package.");
                }
                Extract(archive, "FILES_TO_COPY_TO_CHA_DRIVE/hackinstall.tar.xz", Path.Combine(destination, "payload.tar.xz"));
            }
        }
        static void Extract(ZipArchive archive, string name, string output)
        {
            var entry = archive.GetEntry(name);
            if (entry == null || entry.Length > 8 * 1024 * 1024)
                throw new InvalidDataException("Select a full CHA Community Update installer ZIP containing " + name);
            using (var input = entry.Open())
            using (var target = File.Create(output)) input.CopyTo(target);
        }

        static byte[] ReportDisk(string tools)
        {
            using (var file = File.OpenRead(Path.Combine(tools, "report.img.gz")))
            using (var gzip = new GZipStream(file, CompressionMode.Decompress))
                return Bytes(gzip);
        }

        internal static void Build(string recovery, string tools, string destination, string token, bool bootstrap = false)
        {
            byte[] original = File.ReadAllBytes(Path.Combine(recovery, "uInitrd"));
            var changes = new Dictionary<string, byte[]> {
                { "scripts/init-premount/mass_storage", ReadScript(Path.Combine(tools, "standalone.sh")) },
                { "conf/modules", Encoding.ASCII.GetBytes("# The Windows Manager loads USB storage explicitly.\n") }
            };
            byte[] disk = ReportDisk(tools);
            var extra = new Dictionary<string, byte[]> {
                { "cha-manager", new byte[0] },
                { "cha-manager/report.img", disk },
                { "cha-manager/busybox", File.ReadAllBytes(Path.Combine(recovery, "busybox")) },
                { "cha-manager/core-maintenance.sh", ReadScript(Path.Combine(tools, "core-maintenance.sh")) },
                { "cha-manager/request", Encoding.ASCII.GetBytes("OPERATION=open\nTOKEN=" + token + "\n") }
            };
            if (bootstrap)
            {
                extra.Add("cha-manager/inbox.seed", RecoveryMailbox.Seed(disk));
                extra.Add("cha-manager/mailbox.sh", ReadScript(Path.Combine(tools, "mailbox.sh")));
            }
            byte[] payload;
            using (var input = new MemoryStream(original, 64, original.Length - 64))
            using (var reader = new GZipStream(input, CompressionMode.Decompress))
            using (var output = new MemoryStream())
            {
                using (var writer = new GZipStream(output, CompressionLevel.Optimal, true))
                    Repack(Bytes(reader), writer, changes, extra);
                payload = output.ToArray();
            }
            WriteImage(original, destination, payload);
        }

        internal static void BuildNative(string recovery, string tools, string report, string destination, string token, byte[] expected, string update,
            DeviceAssets assets, bool removeCore = false, bool renameCore = false, bool returnToFel = false)
        {
            var files = NativeFiles(recovery, tools, report, "agent.sh");
            var edits = new Dictionary<string, byte[]> {
                { "cha-manager/request", Encoding.ASCII.GetBytes("OPERATION=save\nTOKEN=" + token + "\nPAYLOAD_HASH=" + Pack.Hash(update) + "\n" +
                    (removeCore ? "CORE_REMOVE=1\n" : renameCore ? "CORE_RENAME=1\n" : "") +
                    (returnToFel ? "RETURN_TO_FEL=1\n" : "")) },
                { "cha-manager/expected", expected },
                { "cha-manager/update", File.ReadAllBytes(update) },
                { "cha-manager/assets", assets.Manifest() }
            };
            foreach (var file in edits) files.Add(file.Key, file.Value);
            foreach (var file in assets.Uploads)
            {
                byte[] data = File.ReadAllBytes(file.Value);
                using (var sha = System.Security.Cryptography.SHA256.Create())
                    if (BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "").ToLowerInvariant() != file.Key)
                        throw new IOException("A staged file changed while preparing the save.");
                files.Add("cha-manager/blob/" + file.Key, data);
            }
            WriteNative(recovery, destination, files, 68 * 1024 * 1024);
        }

        static Dictionary<string, byte[]> NativeFiles(string recovery, string tools, string report, string start)
        {
            foreach (var entry in Native)
            {
                string path = Path.Combine(report, entry.Key);
                if (!File.Exists(path) || !entry.Value.Contains(Pack.Hash(path)))
                    throw new InvalidDataException("The CHA's kernel or USB modules are not recognized. Saving has been disabled for this firmware.");
            }
            var files = new Dictionary<string, byte[]> {
                { "bin/busybox", File.ReadAllBytes(Path.Combine(recovery, "busybox")) },
                { "cha-manager/agent.sh", ReadScript(Path.Combine(tools, "standalone.sh")) },
                { "cha-manager/core-maintenance.sh", ReadScript(Path.Combine(tools, "core-maintenance.sh")) },
                { "init", Encoding.ASCII.GetBytes("#!/bin/sh\nexport PATH=/bin\nB=/bin/busybox\n" +
                    "$B mount -t proc proc /proc && $B mount -t sysfs sysfs /sys && $B mount -t devtmpfs devtmpfs /dev || " +
                    "while :; do $B sleep 60; done\n" +
                    "exec >/dev/console 2>&1\nexec $B sh /cha-manager/" + start + "\n") }
            };
            foreach (string module in new[] { "CONFIGFS.KO", "COMPOSE.KO", "USBHID.KO" })
                files.Add("cha-manager/" + module, File.ReadAllBytes(Path.Combine(report, module)));
            files.Add("cha-manager/busybox", Encoding.ASCII.GetBytes("../bin/busybox"));
            return files;
        }

        static void WriteNative(string recovery, string destination, Dictionary<string, byte[]> files, int sizeLimit)
        {
            byte[] payload;
            using (var output = new MemoryStream())
            {
                using (var writer = new GZipStream(output, CompressionLevel.Optimal, true))
                {
                    int id = 1;
                    foreach (string dir in new[] { "bin", "dev", "proc", "sys", "cha-manager" })
                        Record(writer, Header(id++, 0x41ed), dir, new byte[0]);
                    Record(writer, Header(id++, 0x41ed), "cha-manager/blob", new byte[0]);
                    var console = Header(id++, 0x2180);
                    SetField(console, 78, 5);
                    SetField(console, 86, 1);
                    Record(writer, console, "dev/console", new byte[0]);
                    Record(writer, Header(id++, 0xa1ff), "bin/sh", Encoding.ASCII.GetBytes("busybox"));
                    foreach (var file in files)
                        Record(writer, Header(id++, file.Key == "cha-manager/busybox" ? 0xa1ff : 0x81ed), file.Key, file.Value);
                    Record(writer, Header(id, 0), "TRAILER!!!", new byte[0]);
                }
                payload = output.ToArray();
            }
            WriteImage(File.ReadAllBytes(Path.Combine(recovery, "uInitrd")), destination, payload, sizeLimit);
            byte[] boot = Encoding.ASCII.GetBytes("setenv fdt_high ffffffff\nsetenv initrd_high ffffffff\n" +
                "setenv bootargs 'console=ttyS0,115200 console=tty0 rdinit=/init panic=0 loglevel=4 cma=16M'\n" +
                "bootz 42000000 4b000000 43000000\n");
            byte[] script = new byte[boot.Length + 8];
            SetInt(script, 0, (uint)boot.Length);
            Buffer.BlockCopy(boot, 0, script, 8, boot.Length);
            WriteImage(File.ReadAllBytes(Path.Combine(recovery, "boot.scr")), Path.Combine(recovery, "native-boot.scr"), script);
        }

        static void WriteImage(byte[] source, string destination, byte[] payload, int limit = 12 * 1024 * 1024)
        {
            if (payload.Length > limit) throw new IOException("The RAM image exceeds the CHA recovery size limit.");
            byte[] header = source.Take(64).ToArray();
            SetInt(header, 4, 0);
            SetInt(header, 12, (uint)payload.Length);
            SetInt(header, 24, Crc(payload));
            SetInt(header, 4, Crc(header));
            using (var output = File.Create(destination))
            {
                output.Write(header, 0, header.Length);
                output.Write(payload, 0, payload.Length);
            }
        }

        static byte[] ReadScript(string name)
        {
            return new UTF8Encoding(false).GetBytes(File.ReadAllText(name).Replace("\r\n", "\n"));
        }

        static byte[] Bytes(Stream stream)
        {
            using (var data = new MemoryStream()) { stream.CopyTo(data); return data.ToArray(); }
        }

        static void Repack(byte[] original, Stream output, Dictionary<string, byte[]> changes, Dictionary<string, byte[]> added)
        {
            int offset = 0;
            bool trailer = false;
            while (offset + 110 <= original.Length)
            {
                byte[] header = new byte[110];
                Buffer.BlockCopy(original, offset, header, 0, header.Length);
                if (Encoding.ASCII.GetString(header, 0, 6) != "070701") throw new InvalidDataException("Invalid CPIO entry.");
                int size = Field(header, 54), nameSize = Field(header, 94);
                string name = Encoding.UTF8.GetString(original, offset + 110, nameSize - 1);
                int start = Align(offset + 110 + nameSize);
                if (name == "TRAILER!!!")
                {
                    int id = 0x80000;
                    foreach (var file in added.OrderBy(item => item.Key))
                    {
                        byte[] extra = Header(id++, file.Key == "cha-manager" ? 0x41ed : 0x81ed);
                        Record(output, extra, file.Key, file.Value);
                    }
                    Record(output, header, name, new byte[0]);
                    trailer = true;
                    break;
                }
                byte[] updated;
                if (changes.TryGetValue(name, out updated)) changes.Remove(name);
                else
                {
                    updated = new byte[size];
                    Buffer.BlockCopy(original, start, updated, 0, size);
                }
                Record(output, header, name, updated);
                offset = Align(start + size);
            }
            if (!trailer || changes.Count != 0) throw new InvalidDataException("The recovery archive is incomplete.");
        }

        static void Record(Stream stream, byte[] header, string name, byte[] data)
        {
            byte[] nameBytes = Encoding.UTF8.GetBytes(name + "\0");
            SetField(header, 54, data.Length);
            SetField(header, 94, nameBytes.Length);
            stream.Write(header, 0, header.Length);
            stream.Write(nameBytes, 0, nameBytes.Length);
            for (int i = 110 + nameBytes.Length; i % 4 != 0; i++) stream.WriteByte(0);
            stream.Write(data, 0, data.Length);
            for (int i = data.Length; i % 4 != 0; i++) stream.WriteByte(0);
        }

        static int Field(byte[] bytes, int offset)
        {
            return Int32.Parse(Encoding.ASCII.GetString(bytes, offset, 8), NumberStyles.HexNumber, CultureInfo.InvariantCulture);
        }
        static int Align(int offset) { return (offset + 3) & ~3; }
        static byte[] Header(int id, int mode)
        {
            byte[] header = Encoding.ASCII.GetBytes("070701" + new string('0', 104));
            SetField(header, 6, id);
            SetField(header, 14, mode);
            SetField(header, 38, 1);
            return header;
        }
        static void SetField(byte[] bytes, int offset, int data)
        {
            Encoding.ASCII.GetBytes(data.ToString("x8", CultureInfo.InvariantCulture)).CopyTo(bytes, offset);
        }
        static void SetInt(byte[] bytes, int offset, uint data)
        {
            for (int i = 0; i < 4; i++) bytes[offset + i] = (byte)(data >> (24 - 8 * i));
        }
        static uint Crc(byte[] buffer)
        {
            uint result = 0xffffffff;
            foreach (byte value in buffer)
            {
                result ^= value;
                for (int i = 0; i < 8; i++) result = (result >> 1) ^ ((result & 1) == 1 ? 0xedb88320 : 0);
            }
            return ~result;
        }
    }
}
