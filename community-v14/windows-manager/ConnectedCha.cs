using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32;

namespace ChaManager
{
    sealed class ConnectedCha : IDisposable
    {
        public const string SnapshotName = "Internal library";
        readonly string package, tools, fel, tar;
        readonly string work = Path.Combine(Path.GetTempPath(), "cha-manager-" + Guid.NewGuid().ToString("N"));
        OfflineCatalogue catalogue;
        string liveToken;
        public bool Live { get { return liveToken != null; } }
        public SortedDictionary<string, string> Lists { get { return catalogue.Lists; } }
        public InstalledCore[] RemovableCores { get; private set; }
        public InstalledCore[] RenamableCores { get; private set; }
        public string CurrentId { get; private set; }
        public bool Saved { get; private set; }
        public string LocalBackup { get; private set; }
        public bool CanSave { get; private set; }
        public string[] UnverifiedWriteFiles { get; private set; }

        public ConnectedCha(string installerPackage)
        {
            package = installerPackage;
            tools = Path.Combine(Path.GetDirectoryName(typeof(ConnectedCha).Assembly.Location), "bridge");
            string system = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
            string native = Path.Combine(system, Environment.Is64BitOperatingSystem && !Environment.Is64BitProcess ? "Sysnative" : "System32");
            tar = Path.Combine(native, "tar.exe");
            fel = Path.Combine(work, "sunxi-fel.exe");
            if (!File.Exists(tar) || !File.Exists(Path.Combine(tools, "standalone.sh")) ||
                !File.Exists(Path.Combine(tools, "report.img.gz")))
                throw new IOException("Extract the entire Windows beta and keep its bridge folder beside the application.");
            Directory.CreateDirectory(work);
        }

        internal void PrepareRecovery()
        {
            RecoveryImage.CopyVerified(package, work);
            using (var manifest = typeof(ConnectedCha).Assembly.GetManifestResourceStream("fel-checksums"))
            using (var reader = new StreamReader(manifest))
            {
                CopyFelTool("sunxi-fel.exe", reader.ReadLine());
                CopyFelTool("libusb-1.0.dll", reader.ReadLine());
            }
            string busybox = Path.Combine(work, "busybox");
            Run(tar, new[] { "-xOf", "payload.tar.xz", "payload/.choko/busybox" }, 15, busybox);
            if (Pack.Hash(busybox) != "d71b9e07fae1533f137f40bfa75dd126225e31bf03d4fed15c47c78e5e442bfc")
                throw new InvalidDataException("The installer does not contain the verified ARM BusyBox. Select a full CHA Community Update installer ZIP.");
        }

        void CopyFelTool(string name, string expected)
        {
            string source = Path.Combine(tools, name);
            if (!File.Exists(source))
                throw new IOException("Extract the entire Windows beta so the bundled FEL tool is available.");
            string destination = Path.Combine(work, name);
            File.Copy(source, destination);
            if (Pack.Hash(destination) != expected)
                throw new InvalidDataException("The bundled FEL tool did not match the expected checksum: " + name);
        }

        public void Connect()
        {
            PrepareRecovery();
            string token = Guid.NewGuid().ToString("N");
            EnsureFel();
            OpenReport(token, Path.Combine(work, "snapshot"));
        }

        void OpenReport(string token, string report)
        {
            RecoveryImage.Build(work, tools, Path.Combine(work, "manager-initrd"), token, true);
            Send(false);
            string volume = ReadReport(token);
            LoadReport(volume, report);
            if (!CanSave || !File.Exists(Path.Combine(volume, "FELREADY.TXT"))) return;
            try
            {
                ReadInbox(token, 10);
                liveToken = token;
            }
            catch (IOException) { }
        }

        string NewReportDirectory()
        {
            return Path.Combine(work, "report-" + Guid.NewGuid().ToString("N"));
        }

        void LoadReport(string volume, string report)
        {
            Directory.CreateDirectory(report);
            foreach (string file in new[] { "VERSION.TXT", "STATE.TSV", "MAIN.TXT", "CORES.TSV", "TITLE.TXT", "DEVICE.TXT", "INSTALLED.TXT",
                    "MEDIA.TSV", "DEPEND.TSV", "COREOPS.TSV", "COREREN.TSV" }.Concat(RecoveryImage.Native.Keys))
            {
                string input = Path.Combine(volume, file);
                if (File.Exists(input)) File.Copy(input, Path.Combine(report, file));
            }
            foreach (string folder in new[] { "PREVIEW", "SOUND" })
            {
                string preview = Path.Combine(volume, folder);
                if (!Directory.Exists(preview)) continue;
                string dest = Path.Combine(report, folder);
                Directory.CreateDirectory(dest);
                foreach (var input in new DirectoryInfo(preview).EnumerateFiles().Where(f =>
                    f.Length <= 16777216 && Regex.IsMatch(f.Name, @"\A[a-f0-9]{64}\.(png|ogg)\z")))
                    File.Copy(input.FullName, Path.Combine(dest, input.Name));
            }
            catalogue = new OfflineCatalogue(report);
            RemovableCores = InstalledCore.Read(Path.Combine(report, "COREOPS.TSV"));
            RenamableCores = InstalledCore.Read(Path.Combine(report, "COREREN.TSV"), true);
            if (Lists.Count == 0) throw new InvalidDataException("No supported internal lists were found.");
            UnverifiedWriteFiles = RecoveryImage.Native.Where(pair => {
                string path = Path.Combine(report, pair.Key);
                return !File.Exists(path) || !pair.Value.Contains(Pack.Hash(path));
            }).Select(pair => pair.Key).ToArray();
            CanSave = UnverifiedWriteFiles.Length == 0;
        }

        public Pack Load(string id)
        {
            string path = Path.Combine(work, Guid.NewGuid().ToString("N"));
            Pack result = catalogue.Open(id, path);
            CurrentId = id;
            return result;
        }

        public string Save(Pack document)
        {
            if (Saved) throw new IOException("Reopen the CHA before the next change.");
            if (!CanSave) throw new IOException("The CHA's native kernel or USB modules could not be verified. The list stays read-only.");
            string edit = Path.Combine(work, "catalogue-update.tsv");
            DeviceAssets assets = catalogue.WriteChanges(CurrentId, document, edit);
            string backupRoot = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "CHA Game List Manager", "Backups", DateTime.Now.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(backupRoot);
            if (File.Exists(catalogue.Original))
                File.Copy(catalogue.Original, Path.Combine(backupRoot, "catalogue-original.tsv"));
            else
                File.WriteAllText(Path.Combine(backupRoot, "catalogue-was-absent"), "");
            File.WriteAllBytes(Path.Combine(backupRoot, "device.txt"), catalogue.Fingerprint);
            LocalBackup = backupRoot;
            string token = Guid.NewGuid().ToString("N");
            WriteAndRefresh(token, edit, assets);
            return ".choko/game-library/backups/windows-" + token;
        }

        public void ChangeCore(InstalledCore core, string replacement = null)
        {
            var allowed = replacement == null ? RemovableCores : RenamableCores;
            if (Saved || !CanSave || !allowed.Contains(core)) throw new IOException("Reopen the CHA before making core changes.");
            string request = Path.Combine(work, "core-change.tsv");
            core.WriteRequest(request, replacement);
            string token = Guid.NewGuid().ToString("N");
            WriteAndRefresh(token, request, new DeviceAssets(), replacement == null, replacement != null);
        }

        void WriteAndRefresh(string token, string edit, DeviceAssets assets, bool remove = false, bool rename = false)
        {
            bool automatic = Live;
            RecoveryImage.BuildNative(work, tools, Path.Combine(work, "snapshot"), Path.Combine(work, "manager-initrd"),
                token, catalogue.Fingerprint, edit, assets, remove, rename, automatic);
            if (automatic)
            {
                string inbox = ReadInbox(liveToken, 12);
                RecoveryMailbox.Send(inbox, liveToken, token);
                liveToken = null;
                Saved = true;
                WaitForFel();
            }
            else EnsureFel();
            Send(true);
            try
            {
                WaitForSave(token);
                Saved = true;
            }
            finally
            {
                if (automatic)
                {
                    try
                    {
                        WaitForFel();
                        OpenReport(Guid.NewGuid().ToString("N"), NewReportDirectory());
                        Saved = !Live;
                    }
                    catch (IOException) { Saved = true; }
                }
            }
        }

        void WaitForFel()
        {
            var deadline = DateTime.UtcNow.AddSeconds(30);
            while (DateTime.UtcNow < deadline)
            {
                try { EnsureFel(); return; }
                catch (IOException) { Thread.Sleep(750); }
            }
            throw new IOException("The CHA did not return to FEL automatically. Turn it off and reconnect in FEL to try again.");
        }

        static string ReadInbox(string token, int timeout)
        {
            for (int attempt = 0; attempt < timeout; attempt++)
            {
                foreach (var drive in DriveInfo.GetDrives().Where(d => d.DriveType == DriveType.Removable || d.DriveType == DriveType.Fixed))
                {
                    try
                    {
                        if (drive.IsReady && drive.VolumeLabel == RecoveryMailbox.Label &&
                            RecoveryMailbox.Matches(drive.RootDirectory.FullName, token))
                            return drive.RootDirectory.FullName;
                    }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
                Thread.Sleep(1000);
            }
            throw new IOException("Windows could not find this CHA’s temporary edit workspace.");
        }

        void EnsureFel()
        {
            string version;
            try { version = Run(fel, new[] { "version" }, 12); }
            catch (IOException error)
            {
                throw new IOException("Windows could not talk to FEL. Re-enter FEL and check the WinUSB driver. Close any VM that has captured the USB device."
                    + Environment.NewLine + error.Message);
            }
            if (version.IndexOf("soc=00001680", StringComparison.OrdinalIgnoreCase) < 0)
                throw new IOException("This app supports the Allwinner H3 CHA.");
        }
        void Send(bool saving)
        {
            string kernel = saving ? Path.Combine("snapshot", "NATIVE.ZIM") : "zImage";
            string board = saving ? Path.Combine("snapshot", "NATIVE.DTB") : "script.bin";
            string script = saving ? "native-boot.scr" : "boot.scr";
            try
            {
                Run(fel, new[] { "uboot", "u-boot-sunxi-with-spl.bin", "write", "0x42000000", kernel, "write",
                    "0x43000000", board, "write", saving ? "0x4b000000" : "0x43300000", "manager-initrd", "write", "0x43100000", script }, saving ? 220 : 45);
            }
            catch (IOException error)
            {
                throw new IOException("Recovery did not start. Re-enter FEL and try again." + Environment.NewLine + error.Message);
            }
        }
        static string ReadReport(string token, int timeout = 180)
        {
            for (int tries = 0; tries < timeout; tries++)
            {
                foreach (var drive in DriveInfo.GetDrives().Where(d => d.DriveType == DriveType.Removable || d.DriveType == DriveType.Fixed))
                {
                    string[] result;
                    try
                    {
                        if (!drive.IsReady || drive.VolumeLabel != "CHA_REPORT") continue;
                        string receipt = Path.Combine(drive.RootDirectory.FullName, "CHAINFO.TXT");
                        if (!File.Exists(receipt) || new FileInfo(receipt).Length > 2048) continue;
                        result = File.ReadAllLines(receipt, new UTF8Encoding(false, true));
                    }
                    catch (IOException) { continue; }
                    catch (UnauthorizedAccessException) { continue; }
                    if (result.Length < 3 || result[0] != token) continue;
                    if (result[1] != "OK") throw new IOException(result[2]);
                    return drive.RootDirectory.FullName;
                }
                Thread.Sleep(1000);
            }
            throw new IOException("The CHA did not return a report drive. Check File Explorer and Disk Management for CHA_REPORT.");
        }
        static void WaitForSave(string token)
        {
            string prefix = "CHA-MGR-" + token + "-";
            for (int tries = 0; tries < 55; tries++)
            {
                using (var key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Enum\USB\VID_1D6B&PID_0104"))
                {
                    if (key != null)
                    {
                        var results = key.GetSubKeyNames();
                        if (results.Contains(prefix + "OK", StringComparer.OrdinalIgnoreCase)) return;
                        if (results.Contains(prefix + "ERROR", StringComparer.OrdinalIgnoreCase))
                            throw new IOException("The CHA rejected the save. Reopen it read-only and check the list before trying again.");
                    }
                }
                Thread.Sleep(1000);
            }
            throw new IOException("The CHA did not return a save confirmation. Reopen it read-only to verify the catalogue before retrying.");
        }

        static string Quote(string value)
        {
            string escaped = Regex.Replace(value, @"(\\*)""|(\\+)$", match =>
                match.Value.EndsWith("\"") ? new string('\\', match.Value.Length * 2 - 1) + "\"" : match.Value + match.Value);
            return "\"" + escaped + "\"";
        }

        string Run(string exe, IEnumerable<string> args, int seconds, string destination = null)
        {
            using (var process = new Process())
            {
                process.StartInfo = new ProcessStartInfo(exe, String.Join(" ", args.Select(Quote))) {
                    WorkingDirectory = work, UseShellExecute = false, CreateNoWindow = true,
                    RedirectStandardError = true, RedirectStandardOutput = true,
                    StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8
                };
                process.Start();
                Task<string> error = process.StandardError.ReadToEndAsync();
                var stdout = new MemoryStream();
                using (Stream target = destination == null ? (Stream)stdout : File.Create(destination))
                {
                    Task copy = process.StandardOutput.BaseStream.CopyToAsync(target);
                    if (!process.WaitForExit(seconds * 1000))
                    {
                        process.Kill();
                        throw new IOException("The CHA operation timed out.");
                    }
                    Task.WaitAll(copy, error);
                    if (process.ExitCode != 0)
                        throw new IOException(String.IsNullOrWhiteSpace(error.Result) ? "The recovery tool could not complete the operation." : error.Result.Trim());
                    return destination == null ? Encoding.UTF8.GetString(stdout.ToArray()) : "";
                }
            }
        }

        public void Dispose()
        {
            if (Directory.Exists(work)) Directory.Delete(work, true);
        }
    }
}
