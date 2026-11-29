using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace ChaManager
{
    sealed class UsbCleanup
    {
        static readonly StringComparer Names = StringComparer.OrdinalIgnoreCase;
        static readonly string[] Sidecars = { ".txt", ".cores.tsv", ".default-core", ".metadata.tsv", ".core-options.tsv", ".support-roms.txt" };
        static readonly string[] Protected = { "CHA_MOD", "$RECYCLE.BIN", "System Volume Information", "autorun.inf" };
        readonly Pack path;

        public UsbCleanup(string folder) { path = new Pack(folder, "Cleanup"); }

        public string[] RootItems()
        {
            return Directory.GetFileSystemEntries(path.Root).Select(Path.GetFileName)
                .Where(name => !Protected.Contains(name, Names) && IsVisible(Path.Combine(path.Root, name)))
                .OrderBy(name => name, Names).ToArray();
        }

        public string[] Packs()
        {
            return RootItems().Where(name => {
                string roms = Path.Combine(path.Root, name, "roms"), launcher = Path.Combine(path.Root, name, "usb_exec.sh");
                return Directory.Exists(roms) && File.Exists(launcher) && IsVisible(roms) && IsVisible(launcher);
            }).ToArray();
        }

        static bool IsVisible(string item)
        {
            return (File.GetAttributes(item) & (FileAttributes.ReparsePoint | FileAttributes.System | FileAttributes.Hidden)) == 0;
        }

        static string State(string name)
        {
            using (var sha = SHA256.Create())
                return ".cha-usb-lists/" + BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(
                    Pack.ValidList(name).ToLowerInvariant()))).Replace("-", "").ToLowerInvariant();
        }

        public static bool IsHidden(Pack pack, string name) { return File.Exists(pack.PathFor(State(name) + "/removed")); }
        public static bool HasCleanup(Pack pack, string name) { return File.Exists(pack.PathFor(State(name) + "/cleanup")); }

        public static bool IsArchived(Pack pack, string name)
        {
            string marker = pack.PathFor(State(name) + "/cleanup");
            return IsHidden(pack, name) && File.Exists(marker) && File.ReadLines(marker).FirstOrDefault() == "done";
        }

        public static string[] CleanupLists(string folder, bool includeArchived = false)
        {
            return Pack.Lists(folder, true).Where(name => includeArchived || !IsArchived(new Pack(folder, name), name)).ToArray();
        }

        public static string ValidateArchiveDestination(string source, string destination)
        {
            string folder = Path.GetFullPath(destination);
            if (Names.Equals(Path.GetPathRoot(folder), Path.GetPathRoot(source)))
                throw new IOException("Choose an archive folder on a different drive.");
            if (!Directory.Exists(folder))
                throw new IOException("The archive folder is unavailable. Choose an existing folder.");
            for (var parent = new DirectoryInfo(folder); parent != null; parent = parent.Parent)
                if ((parent.Attributes & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("Choose an archive folder without shortcuts or junctions.");
            return folder;
        }

        public static string Title(Pack pack, string name)
        {
            string title = pack.PathFor(State(name) + "/title");
            return File.Exists(title) ? File.ReadLines(title).FirstOrDefault() ?? name : name;
        }

        public static void RenameList(Pack pack, string title)
        {
            Pack.ValidTitle(title);
            string state = State(pack.Name);
            if (!Directory.Exists(pack.PathFor("roms/" + pack.Name)) || IsHidden(pack, pack.Name) ||
                HasCleanup(pack, pack.Name) || Directory.Exists(pack.PathFor(state + "/merge")))
                throw new IOException("Save the list and finish any pending USB maintenance before renaming it.");
            pack.WriteListTitle(state + "/title", title);
        }

        public static void SetHidden(Pack pack, string name, bool hidden)
        {
            string state = State(name);
            if (Directory.Exists(pack.PathFor(state + "/merge")))
                throw new IOException("Finish the pending merge on the CHA before changing this list.");
            if (!hidden && HasCleanup(pack, name))
                throw new IOException("This list has archived or cleaned-up files. Restore those files first.");
            string marker = pack.PathFor(state + "/removed");
            if (hidden)
            {
                Directory.CreateDirectory(Path.GetDirectoryName(marker));
                if (!File.Exists(marker))
                {
                    using (var file = new FileStream(marker, FileMode.CreateNew))
                    using (var writer = new StreamWriter(file, new UTF8Encoding(false)))
                        writer.Write(Pack.ValidList(name) + "\n");
                }
            }
            else File.Delete(marker);
        }

        public static void MarkArchived(Pack pack, string name)
        {
            SetHidden(pack, name, true);
            string marker = pack.PathFor(State(name) + "/cleanup");
            using (var file = new FileStream(marker, FileMode.CreateNew))
            using (var writer = new StreamWriter(file, new UTF8Encoding(false)))
                writer.Write("done\n");
        }

        public Plan TopLevelPlan(IEnumerable<string> names)
        {
            var plan = new Plan(path);
            var allowed = new HashSet<string>(RootItems(), Names);
            foreach (string name in names.Distinct(Names))
            {
                if (!allowed.Contains(name)) throw new IOException("This USB item cannot be archived: " + name);
                plan.AddTree(name);
            }
            return plan;
        }

        public static Plan ListPlan(Pack pack, string name, bool permanent = false)
        {
            Pack.ValidList(name);
            string state = State(name);
            if (Directory.Exists(pack.PathFor(state + "/merge")) || (HasCleanup(pack, name) && !(permanent && IsArchived(pack, name))))
                throw new IOException("This list has a cleanup or merge already recorded on the CHA.");
            string launcher = File.ReadAllText(pack.PathFor("usb_exec.sh"));
            bool custom = !launcher.Contains("games_all.txt") || !launcher.Contains("assets/games") ||
                Directory.GetFiles(pack.Root).Any(file => Regex.IsMatch(Path.GetFileName(file),
                    @"^games..\.sh$", RegexOptions.IgnoreCase) &&
                    !new[] { "games1I.sh", "games1S.sh" }.Contains(Path.GetFileName(file), Names));
            if (custom)
                throw new IOException("This pack has a custom launcher that may share files between lists. Use Hide list to keep its files.");

            var plan = new Plan(pack);
            if (permanent)
            {
                string roms = "roms/" + name;
                if (Directory.Exists(pack.PathFor(roms))) plan.AddTree(roms);
                if (Directory.Exists(pack.PathFor(state))) plan.AddTree(state);
            }
            foreach (string suffix in Sidecars) plan.AddFile(name + suffix);
            // Unlisted archives can be parent ROMs or BIOS files needed by a core.
            if (!File.Exists(pack.PathFor(name + ".txt"))) return plan;
            var selected = Pack.Open(pack.Root, name);
            foreach (string leaf in selected.Games.Select(game => game.Archive).Distinct(Names))
            {
                if (permanent) break;
                if (!Pack.Token(leaf) || Pack.IsSupport(leaf)) continue;
                if (new[] { ".zip", ".sfc", ".smc" }.Contains(Path.GetExtension(leaf), Names))
                    plan.AddFile("roms/" + name + "/" + leaf);
            }

            // Only catalogue-backed references are eligible for shared media cleanup.
            // Hidden lists still count. A missing or unparseable list keeps all shared media.
            var otherNames = Pack.Lists(pack.Root, true).Concat(Directory.GetFiles(pack.Root, "*.txt")
                .Where(file => !file.EndsWith(".support-roms.txt", StringComparison.OrdinalIgnoreCase))
                .Select(file => Path.GetFileNameWithoutExtension(file)).Where(IsCatalogueName));
            var used = new HashSet<string>(Names);
            foreach (string other in otherNames.Distinct(Names).Where(other => !Names.Equals(name, other)))
            {
                if (!File.Exists(pack.PathFor(other + ".txt"))) return plan;
                try { used.UnionWith(Media(Pack.Open(pack.Root, other))); }
                catch (IOException) { return plan; }
                catch (ArgumentException) { return plan; }
            }
            foreach (string media in Media(selected).Distinct(Names))
                if (!used.Contains(media)) plan.AddFile(media);
            return plan;
        }

        static bool IsCatalogueName(string name)
        {
            try { Pack.ValidList(name); return true; }
            catch (InvalidDataException) { return false; }
        }

        static IEnumerable<string> Media(Pack pack)
        {
            return pack.Games.SelectMany(game => pack.Media(game).Concat(ControlPaths(game))).Where(relative =>
                Pack.Token(Path.GetFileName(relative)) &&
                !new[] { "generic.png", "silent.ogg", "options_reg.png", "options_over.png" }
                    .Contains(Path.GetFileName(relative), Names));
        }

        static IEnumerable<string> ControlPaths(Game game)
        {
            string ext = Path.GetExtension(game.Key);
            if (!Names.Equals(ext, ".sfc") && !Names.Equals(ext, ".smc")) yield break;
            string stem = Path.GetFileNameWithoutExtension(game.Key);
            yield return "assets/options/" + stem + ".png";
            yield return "assets/options/large/" + stem + ".png";
        }

        internal sealed class Plan
        {
            readonly Pack path;
            readonly List<string> files = new List<string>(), folders = new List<string>();
            public string[] Items { get { return files.Concat(folders.Select(folder => folder + "/")).ToArray(); } }
            public bool HasItems { get { return files.Count != 0 || folders.Count != 0; } }
            public Plan(Pack path) { this.path = path; }

            public void AddFile(string relative)
            {
                if (File.Exists(path.PathFor(relative))) files.Add(relative);
            }

            public void AddTree(string relative)
            {
                string source = path.PathFor(relative);
                if (!Directory.Exists(source))
                {
                    if (!File.Exists(source)) throw new IOException("The selected item is no longer on the USB drive.");
                    AddFile(relative);
                    return;
                }
                foreach (string entry in Directory.GetFileSystemEntries(source))
                    AddTree(relative + "/" + Path.GetFileName(entry));
                folders.Add(relative);
            }

            public string Archive(string destination, Action prepareRemoval = null)
            {
                return ArchiveToNewDirectory(ValidateArchiveDestination(path.Root, destination), prepareRemoval);
            }

            public void DeletePermanently(Action verifyDevice)
            {
                verifyDevice();
                foreach (string relative in files) path.PathFor(relative);
                foreach (string relative in folders) path.PathFor(relative);
                foreach (string relative in files) File.Delete(path.PathFor(relative));
                foreach (string relative in folders)
                {
                    string directory = path.PathFor(relative);
                    if (Directory.Exists(directory) && !Directory.EnumerateFileSystemEntries(directory).Any())
                        Directory.Delete(directory);
                }
            }

            string ArchiveToNewDirectory(string destination, Action prepareRemoval)
            {
                var backup = new Pack(Path.Combine(destination, "CHA archive " + DateTime.Now.ToString("yyyyMMdd-HHmmss") +
                    "-" + Guid.NewGuid().ToString("N").Substring(0, 8)), "Cleanup");
                Directory.CreateDirectory(backup.Root);
                try
                {
                    foreach (string relative in folders) Directory.CreateDirectory(backup.PathFor(relative));
                    foreach (string relative in files)
                    {
                        string source = path.PathFor(relative), copy = backup.PathFor(relative);
                        Directory.CreateDirectory(Path.GetDirectoryName(copy));
                        File.Copy(source, copy);
                        if (Pack.Hash(source) != Pack.Hash(copy)) throw new IOException("Could not verify " + relative);
                    }
                    if (prepareRemoval != null) prepareRemoval();
                    foreach (string relative in files)
                    {
                        string source = path.PathFor(relative);
                        if (Pack.Hash(source) != Pack.Hash(backup.PathFor(relative)))
                            throw new IOException("This file changed during cleanup: " + relative);
                        File.Delete(source);
                    }
                    foreach (string relative in folders)
                    {
                        string source = path.PathFor(relative);
                        if (!Directory.EnumerateFileSystemEntries(source).Any()) Directory.Delete(source);
                    }
                    return backup.Root;
                }
                catch (Exception error)
                {
                    throw new IOException(error.Message + "\n\nArchive folder: " + backup.Root, error);
                }
            }
        }
    }

    sealed class UsbArchiveSettings
    {
        readonly string path;

        public UsbArchiveSettings(string path)
        {
            this.path = path;
        }

        public string Load() { return File.Exists(path) ? File.ReadAllText(path).Trim() : ""; }

        public void Save(string folder)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            string temporary = path + "." + Guid.NewGuid().ToString("N");
            try
            {
                File.WriteAllText(temporary, folder + Environment.NewLine, new UTF8Encoding(false));
                if (File.Exists(path)) File.Replace(temporary, path, null);
                else File.Move(temporary, path);
            }
            finally { File.Delete(temporary); }
        }
    }
}
