using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace ChaManager
{
    sealed class Game
    {
        public string Profile = "A", NativeSystem = "0", NativeGenre = "B", Year = "0000",
            Art = "generic.png", Key = "", Music = "silent.ogg", Flags = "0", Title = "",
            Badge = "", Genre = "", Core = "";
        public readonly SortedDictionary<string, string> Options = new SortedDictionary<string, string>(StringComparer.Ordinal);
        public string DeviceRom;
        public bool NewDeviceRom;
        public readonly Dictionary<string, string> DeviceMedia = new Dictionary<string, string>(StringComparer.Ordinal);
        public readonly Dictionary<string, string> PreviewMedia = new Dictionary<string, string>(StringComparer.Ordinal);
        public readonly HashSet<string> PresentDeviceMedia = new HashSet<string>(StringComparer.Ordinal);
        public string Archive { get { return Key.StartsWith("md_", StringComparison.Ordinal) && !Key.EndsWith(".zip", StringComparison.OrdinalIgnoreCase) ? Key.Substring(3) + ".zip" : Key; } }
        public string Stem { get { return Key.EndsWith(".zip", StringComparison.OrdinalIgnoreCase) ? Key.Substring(0, Key.Length - 4) : Key; } }
    }

    sealed class Pack
    {
        static readonly UTF8Encoding Utf8 = new UTF8Encoding(false, true);
        static readonly Regex NativeToken = new Regex(@"\A[A-Za-z0-9_.+-]{1,159}\z", RegexOptions.CultureInvariant);
        static readonly Regex ListToken = new Regex(@"\A[A-Za-z0-9][A-Za-z0-9_. ()-]{0,55}\z", RegexOptions.CultureInvariant);
        static readonly Regex CatalogueFields = new Regex(@"[\t ]+", RegexOptions.CultureInvariant);
        static readonly Regex NativeFlags = new Regex(@"\A-?[0-9]{1,9}\z", RegexOptions.CultureInvariant);
        public static readonly string[] Badges = { "", "cps1", "cps2", "cps3", "arcade-classic", "console-classic", "capcom", "cave", "iremm72", "iremm82", "konami", "megadrive", "mitchell", "neogeo", "sega16" };
        public static readonly string[] Genres = { "", "Shoot 'em up", "Shooter", "Beat 'em up", "Fighter", "Platformer", "Puzzle", "Sports", "Racing", "RPG", "Compilation", "Adventure", "Action" };
        public readonly string Root;
        public string Name, DisplayTitle, DefaultCore = "choko";
        public bool Connected;
        public string DeviceBios;
        public string[] DeviceCores = new string[0];
        public List<Game> Games = new List<Game>();
        public readonly Dictionary<string, string> Pending = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        public readonly List<string> Comments = new List<string>();

        public Pack(string root, string name)
        {
            Root = Path.GetFullPath(root);
            Name = ValidList(name);
            DisplayTitle = Name;
        }

        public static string ValidTitle(string value)
        {
            if (String.IsNullOrEmpty(value) || !ListToken.IsMatch(value))
                throw new InvalidDataException("Use 1–56 letters, numbers, spaces, parentheses, underscores, periods or hyphens for a list title.");
            return value;
        }

        public static string ValidList(string value)
        {
            if (String.IsNullOrEmpty(value) || !ListToken.IsMatch(value) || value.EndsWith(".") || value.EndsWith(" ") || Reserved(value) ||
                Regex.IsMatch(value, @"\A(?:games_all|games[12][a-f])\z", RegexOptions.IgnoreCase))
                throw new InvalidDataException("Use 1–56 letters, numbers, spaces, parentheses, underscores, periods or hyphens for a list name.");
            return value;
        }

        static bool Reserved(string name)
        {
            return Regex.IsMatch(name.Split('.')[0], @"\A(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])\z", RegexOptions.IgnoreCase);
        }

        public static bool Token(string name) { return !String.IsNullOrEmpty(name) && name != "." && name != ".." && !Reserved(name) && NativeToken.IsMatch(name); }

        internal string PathFor(string relative)
        {
            if (String.IsNullOrEmpty(relative) || relative.IndexOf('\\') >= 0) throw new IOException("Invalid relative path.");
            string path = Root;
            foreach (string part in relative.Split('/'))
            {
                if (String.IsNullOrEmpty(part) || part == "." || part == ".." ||
                    part.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 || Reserved(part))
                    throw new IOException("Invalid pack path: " + relative);
                path = Path.Combine(path, part);
                if ((File.Exists(path) || Directory.Exists(path)) &&
                    (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("A symbolic link or junction points outside the editable pack: " + relative);
            }
            return path;
        }

        public static string[] Lists(string root, bool includeHidden = false)
        {
            string dir = Path.Combine(root, "roms");
            if (!Directory.Exists(dir)) return new string[0];
            return Directory.GetDirectories(dir).Select(Path.GetFileName).Where(n => {
                try { ValidList(n); return includeHidden || !UsbCleanup.IsHidden(new Pack(root, n), n); }
                catch (InvalidDataException) { return false; }
            }).OrderBy(n => n, StringComparer.OrdinalIgnoreCase).ToArray();
        }

        IEnumerable<string> Lines(string relative)
        {
            string p = PathFor(relative);
            return File.Exists(p) ? File.ReadLines(p, Utf8) : Enumerable.Empty<string>();
        }

        public static Pack Open(string root, string name)
        {
            var pack = new Pack(root, name);
            pack.DisplayTitle = UsbCleanup.Title(pack, name);
            bool hasCatalogue = File.Exists(pack.PathFor(name + ".txt"));
            foreach (string raw in pack.Lines(name + ".txt"))
            {
                if (String.IsNullOrWhiteSpace(raw) || raw.TrimStart().StartsWith("#", StringComparison.Ordinal)) { pack.Comments.Add(raw); continue; }
                string[] f = ReadNativeRow(raw);
                pack.Games.Add(new Game { Profile = f[0], NativeSystem = f[1], NativeGenre = f[2], Year = f[3],
                    Art = f[4], Key = f[5], Music = f[6], Flags = f[7], Title = f[8] });
            }
            var games = pack.Games.ToDictionary(game => game.Key, StringComparer.OrdinalIgnoreCase);
            foreach (string row in pack.Lines(name + ".cores.tsv"))
            {
                string[] f = row.Split('\t'); Game game;
                if (f.Length == 2 && games.TryGetValue(f[0], out game)) game.Core = f[1] == "-" ? "" : f[1];
            }
            foreach (string row in pack.Lines(name + ".metadata.tsv"))
            {
                string[] f = row.Split('\t'); Game game;
                if (f.Length >= 6 && f[0] == "M" && games.TryGetValue(f[3], out game))
                { game.Badge = f[4] == "-" ? "" : f[4]; game.Genre = f[5] == "-" ? "" : f[5]; }
                else if (f.Length == 4 && games.TryGetValue(f[0], out game))
                { game.Badge = f[1]; game.Genre = f[2]; game.Year = f[3]; }
            }
            foreach (string row in pack.Lines(name + ".core-options.tsv"))
            {
                string[] f = row.Split('\t'); Game game;
                if (f.Length == 3 && games.TryGetValue(f[0], out game)) game.Options[f[1]] = f[2];
            }
            string def = pack.Lines(name + ".default-core").FirstOrDefault();
            if (!String.IsNullOrEmpty(def)) pack.DefaultCore = def.Trim();
            string romDir = pack.PathFor("roms/" + name);
            if (!hasCatalogue && Directory.Exists(romDir))
            {
                foreach (string file in Directory.GetFiles(romDir, "*.zip").OrderBy(x => x, StringComparer.OrdinalIgnoreCase))
                    if (!IsSupport(Path.GetFileName(file))) pack.Games.Add(FromArchive(file));
            }
            return pack;
        }

        internal static string[] ReadNativeRow(string raw)
        {
            string[] fields = CatalogueFields.Split(raw.Trim(), 9);
            if (fields.Length < 8) throw new InvalidDataException("Malformed catalogue row: " + raw);
            if (fields.Length == 9 && NativeFlags.IsMatch(fields[7])) return fields;
            string title = fields.Length == 9 ? fields[7] + " " + fields[8] : fields[7];
            return fields.Take(7).Concat(new[] { "0", title }).ToArray();
        }

        internal static string NormalizeFlags(string value)
        {
            return String.IsNullOrWhiteSpace(value) ? "0" : value;
        }

        public static bool IsSupport(string file)
        {
            return new[] { "neogeo.zip", "neocdz.zip", "pgm.zip", "skns.zip", "cchip.zip", "decocass.zip", "isgsm.zip", "midssio.zip", "ym2608.zip", "bubsys.zip", "coleco.zip", "fdsbios.zip", "msx.zip", "ngp.zip", "spec128.zip", "channelf.bin", "channelf.zip", "namcoc68.zip", "namcoc69.zip", "namcoc70.zip", "namcoc75.zip" }.Contains(file, StringComparer.OrdinalIgnoreCase);
        }

        public static Game FromArchive(string path)
        {
            string key = Path.GetFileName(path).ToLowerInvariant();
            if (!Token(key) || key.Contains("+") || !key.EndsWith(".zip")) throw new InvalidDataException("ROM archives need a .zip filename with letters, numbers, underscores, dots or hyphens.");
            string stem = Path.GetFileNameWithoutExtension(key);
            return new Game { Key = key, Title = stem, Art = stem + ".png", Music = stem + ".ogg" };
        }

        public string Source(string relative)
        {
            string pending;
            if (Pending.TryGetValue(relative, out pending) && File.Exists(pending)) return pending;
            string existing = PathFor(relative);
            return File.Exists(existing) ? existing : null;
        }

        public string[] Cores()
        {
            if (Connected) return DeviceCores;
            string dir = PathFor("patches");
            var names = Directory.Exists(dir) ? Directory.GetFiles(dir, "*.so").Select(Path.GetFileName) : Enumerable.Empty<string>();
            return names.Concat(Pending.Keys.Where(p => p.StartsWith("patches/", StringComparison.OrdinalIgnoreCase)).Select(p => Path.GetFileName(p)))
                .Where(ValidCoreName).Distinct(StringComparer.OrdinalIgnoreCase).OrderBy(x => x).Select(x => "usb:" + x).ToArray();
        }

        public static bool ValidCoreName(string name)
        { return !String.IsNullOrEmpty(name) && Regex.IsMatch(name, @"\A[A-Za-z0-9_. ()+-]{1,155}\.so\z") && name != "router.so" && !Reserved(name); }

        public static bool ValidCore(string value, bool defaultCore)
        {
            if (value == "factory" || (defaultCore && (value == "choko" || value == "device"))) return true;
            if (!defaultCore && value == "") return true;
            int marker = (value ?? "").IndexOf(':');
            if (marker >= 0)
                return (value.StartsWith("usb:", StringComparison.Ordinal) || value.StartsWith("device:", StringComparison.Ordinal)) && ValidCoreName(value.Substring(marker + 1));
            return !defaultCore && ValidCoreName(value);
        }

        public static string Hash(string path)
        {
            using (var sha = SHA256.Create())
            using (var file = File.OpenRead(path))
                return BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "").ToLowerInvariant();
        }

        public string SetMedia(string relativeDir, string filename, string source, bool shared)
        {
            if (!Token(filename) || !File.Exists(source)) throw new InvalidDataException("Invalid media filename.");
            string relative = relativeDir + "/" + filename;
            string previous = Source(relative);
            if (shared && previous != null && !String.Equals(previous, source, StringComparison.OrdinalIgnoreCase) && Hash(previous) != Hash(source))
            {
                filename = Path.GetFileNameWithoutExtension(filename) + "-" + Hash(source).Substring(0, 10) + Path.GetExtension(filename);
                if (!Token(filename)) throw new InvalidDataException("The media filename is too long.");
                relative = relativeDir + "/" + filename;
            }
            Pending[relative] = source;
            return filename;
        }

        public IList<string> Validate()
        {
            var issues = new List<string>();
            var keys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (Games.Count > 256) issues.Add("CHA metadata is limited to 256 games per list.");
            if (!ValidCore(DefaultCore, true)) issues.Add("Invalid list default core: " + DefaultCore);
            CheckCore(issues, "Default core", DefaultCore);
            foreach (Game g in Games)
                ValidateGame(g, keys, issues);
            return issues;
        }

        internal IList<string> ValidateGame(Game game, IEnumerable<string> otherKeys)
        {
            var issues = new List<string>();
            ValidateGame(game, new HashSet<string>(otherKeys, StringComparer.OrdinalIgnoreCase), issues);
            return issues;
        }

        void ValidateGame(Game g, HashSet<string> keys, List<string> issues)
        {
            string title = String.IsNullOrWhiteSpace(g.Title) ? g.Key : g.Title;
            if (!Token(g.Key) || g.Key.Contains("+") || (!g.Key.EndsWith(".zip", StringComparison.OrdinalIgnoreCase) && !Regex.IsMatch(g.Key, @"\Amd_[a-z0-9_]+\z")))
                    issues.Add(title + " needs a .zip ROM key or a supported md_ key.");
            else
            {
                    if (!keys.Add(g.Key)) issues.Add("Duplicate ROM key: " + g.Key);
                    if (!Connected && Source("roms/" + Name + "/" + g.Archive) == null) issues.Add("Missing ROM: " + g.Archive);
            }
            if (!Regex.IsMatch(g.Year, @"\A[0-9]{4}\z")) issues.Add(title + " needs a four-digit year (use 0000 if unknown).");
            if (String.IsNullOrWhiteSpace(g.Title) || g.Title.Any(Char.IsControl) || Utf8.GetByteCount(g.Title) > 255)
                    issues.Add("A title is empty, too long or contains a control character.");
            if (new[] { g.Profile, g.NativeSystem, g.NativeGenre }.Any(v => !Token(v) || v.Length != 1))
                    issues.Add(title + " needs one-character button profile, system and genre codes.");
            if (!NativeFlags.IsMatch(NormalizeFlags(g.Flags)))
                    issues.Add(title + " needs numeric flags. Leave blank to use 0.");
            if (!Token(g.Art) || !g.Art.EndsWith(".png", StringComparison.OrdinalIgnoreCase)) issues.Add(title + " needs a PNG artwork filename.");
            if (!Token(g.Music) || !g.Music.EndsWith(".ogg", StringComparison.OrdinalIgnoreCase)) issues.Add(title + " needs an OGG music filename.");
            if ((g.Badge != "" && (!Regex.IsMatch(g.Badge, @"\A[a-z0-9_-]{1,23}\z"))) || Utf8.GetByteCount(g.Genre) >= 64 || g.Genre.Any(Char.IsControl))
                    issues.Add(title + " has invalid badge or genre metadata.");
            if (!ValidCore(g.Core, false)) issues.Add(title + " has an invalid core reference.");
            CheckCore(issues, title, g.Core);
            foreach (var option in g.Options)
                    if (!Regex.IsMatch(option.Key, @"\A[A-Za-z0-9_.-]{1,191}\z") || !Regex.IsMatch(option.Value, @"\A[A-Za-z0-9_.+-]{1,255}\z"))
                        issues.Add(title + " has an invalid option: " + option.Key);
        }

        void CheckCore(List<string> issues, string label, string core)
        {
            if (Connected)
            {
                if (core != "" && core != "device" && core != "factory" && !DeviceCores.Contains(core, StringComparer.Ordinal))
                    issues.Add(label + " references an unavailable core: " + core);
                return;
            }
            string name = core.StartsWith("usb:", StringComparison.Ordinal) ? core.Substring(4) : core;
            if (ValidCoreName(name) && Source("patches/" + name) == null) issues.Add(label + " references missing USB core " + name);
        }

        public IEnumerable<string> Media(Game game)
        {
            yield return "assets/games/" + game.Art;
            yield return "assets/sounds/" + game.Music;
            yield return "assets/sounds/music/set2/" + game.Music;
            yield return "assets/options/" + game.Stem + ".png";
            yield return "assets/options/large/" + game.Stem + ".png";
        }

        public void Save()
        {
            IList<string> errors = Validate();
            if (errors.Count != 0) throw new InvalidDataException(String.Join(Environment.NewLine, errors.Take(20)));
            var writes = new List<KeyValuePair<string, Action<string>>>();
            foreach (var entry in Pending)
            {
                string source = entry.Value;
                writes.Add(new KeyValuePair<string, Action<string>>(entry.Key, dest => File.Copy(source, dest)));
            }
            AddText(writes, Name + ".cores.tsv", Games.Where(g => g.Core != "").Select(g => g.Key + "\t" + g.Core));
            AddText(writes, Name + ".default-core", new[] { DefaultCore });
            AddText(writes, Name + ".metadata.tsv", Games.Where(g => g.Badge != "" || g.Genre != "").Select(g =>
                "M\tusb\t-\t" + g.Key + "\t" + (g.Badge == "" ? "-" : g.Badge) + "\t" + (g.Genre == "" ? "-" : g.Genre)));
            AddText(writes, Name + ".core-options.tsv", Games.SelectMany(g => g.Options.Select(o => g.Key + "\t" + o.Key + "\t" + o.Value)));
            if (!File.Exists(PathFor("usb_exec.sh")))
                writes.Add(new KeyValuePair<string, Action<string>>("usb_exec.sh", dest => {
                    using (var source = Assembly.GetExecutingAssembly().GetManifestResourceStream("usb_exec.sh"))
                    using (var target = File.Create(dest)) source.CopyTo(target);
                }));
            AddText(writes, Name + ".txt", Comments.Concat(Games.Select(g =>
                String.Join(" ", new[] { g.Profile, g.NativeSystem, g.NativeGenre, g.Year, g.Art, g.Key, g.Music, NormalizeFlags(g.Flags), g.Title }))));
            Directory.CreateDirectory(PathFor("roms/" + Name));
            foreach (string dir in new[] { "assets/games", "assets/sounds/music/set2", "assets/options/large", "patches" })
                Directory.CreateDirectory(PathFor(dir));
            Publish(writes);
            Pending.Clear();
        }

        static void AddText(List<KeyValuePair<string, Action<string>>> writes, string name, IEnumerable<string> lines)
        {
            writes.Add(new KeyValuePair<string, Action<string>>(name, dest => File.WriteAllText(dest, String.Concat(lines.Select(l => l + "\n")), Utf8)));
        }

        internal void WriteListTitle(string relative, string title)
        {
            var writes = new List<KeyValuePair<string, Action<string>>>();
            AddText(writes, relative, new[] { ValidTitle(title) });
            Publish(writes);
        }

        public void RenameUsbCore(string name, string replacement)
        {
            if (Connected || Pending.Count != 0 || !ValidCoreName(name) || !ValidCoreName(replacement) ||
                replacement.StartsWith(".") || String.Equals(name, replacement, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Save pending edits and select a different, valid .so filename.");
            string oldFile = PathFor("patches/" + name), newFile = PathFor("patches/" + replacement);
            if (!File.Exists(oldFile) || File.Exists(newFile) || Directory.Exists(newFile))
                throw new IOException("The source core is missing or the destination filename is in use.");
            foreach (string file in Directory.GetFiles(Root).Where(path =>
                new[] { ".sh", ".nfo", ".conf", ".cfg", ".core-list" }.Contains(Path.GetExtension(path), StringComparer.OrdinalIgnoreCase)))
            {
                string leaf = Path.GetFileName(file);
                if (File.ReadAllText(PathFor(leaf)).IndexOf(name, StringComparison.Ordinal) >= 0)
                    throw new IOException("This core is referenced by " + leaf + ". Update that launcher before renaming it.");
            }

            var writes = new List<KeyValuePair<string, Action<string>>>();
            string fingerprint = Hash(oldFile);
            writes.Add(new KeyValuePair<string, Action<string>>("patches/" + replacement, temporary =>
            {
                File.Copy(oldFile, temporary);
                if (Hash(temporary) != fingerprint) throw new IOException("The renamed core did not match the original.");
            }));
            Func<string, string> renamed = value => value == name ? replacement : value == "usb:" + name ? "usb:" + replacement : value;
            foreach (string file in Directory.GetFiles(Root))
            {
                string leaf = Path.GetFileName(file);
                bool routes = leaf.EndsWith(".cores.tsv", StringComparison.OrdinalIgnoreCase);
                if (!routes && !leaf.EndsWith(".default-core", StringComparison.OrdinalIgnoreCase)) continue;
                string[] original = Lines(leaf).ToArray();
                string[] next = original.Select((line, index) =>
                {
                    if (!routes) return index == 0 ? renamed(line) : line;
                    string[] fields = line.Split('\t');
                    return fields.Length == 2 ? fields[0] + "\t" + renamed(fields[1]) : line;
                }).ToArray();
                if (!next.SequenceEqual(original)) AddText(writes, leaf, next);
            }

            var oldMarkers = new List<string>();
            foreach (string scope in Directory.GetDirectories(PathFor("patches")).Select(Path.GetFileName))
            {
                string folder = "patches/" + scope + "/";
                string marker = PathFor(folder + name + ".core.conf");
                if (!File.Exists(marker)) continue;
                string next = folder + replacement + ".core.conf";
                if (File.Exists(PathFor(next)) || Directory.GetFiles(PathFor(folder.TrimEnd('/')), "*.core.conf").Length != 1)
                    throw new IOException("Resolve conflicting core markers in " + folder + " before renaming.");
                writes.Add(new KeyValuePair<string, Action<string>>(next, temporary => File.Copy(marker, temporary)));
                oldMarkers.Add(marker);
            }
            Publish(writes);
            foreach (string marker in oldMarkers) File.Delete(marker);
            if (Hash(oldFile) != fingerprint || Hash(newFile) != fingerprint)
                throw new IOException("The core changed during the rename. Both filenames were kept.");
            File.Delete(oldFile);
        }

        sealed class Change { public string Path, Temp, Backup; public bool Installed; }

        void Publish(IEnumerable<KeyValuePair<string, Action<string>>> writes)
        {
            var staged = new List<Change>();
            string transaction = Guid.NewGuid().ToString("N");
            try
            {
                foreach (var write in writes)
                {
                    string path = PathFor(write.Key);
                    Directory.CreateDirectory(Path.GetDirectoryName(path));
                    var file = new Change { Path = path, Temp = path + "." + transaction + ".new", Backup = path + "." + transaction + ".old" };
                    staged.Add(file);
                    write.Value(file.Temp);
                }
                foreach (Change file in staged)
                {
                    if (File.Exists(file.Path)) File.Move(file.Path, file.Backup);
                    File.Move(file.Temp, file.Path);
                    file.Installed = true;
                }
            }
            catch
            {
                foreach (Change file in staged.AsEnumerable().Reverse())
                {
                    if (file.Installed) File.Delete(file.Path);
                    if (File.Exists(file.Backup)) File.Move(file.Backup, file.Path);
                    if (File.Exists(file.Temp)) File.Delete(file.Temp);
                }
                throw;
            }
            foreach (Change file in staged)
                try { if (File.Exists(file.Backup)) File.Delete(file.Backup); } catch (IOException) { }
        }

        public Pack Export(string target, string name)
        {
            var copy = new Pack(target, name) { DefaultCore = DefaultCore, Games = Games };
            copy.Comments.AddRange(Comments);
            if (File.Exists(copy.PathFor(name + ".txt")) || Directory.Exists(copy.PathFor("roms/" + name)))
                throw new IOException("A list with that name already exists in the destination.");
            foreach (Game game in Games)
            {
                CopyIfAvailable(copy, "roms/" + Name + "/" + game.Archive, "roms/" + name + "/" + game.Archive);
                foreach (string relative in Media(game)) CopyIfAvailable(copy, relative, relative);
            }
            var support = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            string romDir = PathFor("roms/" + Name);
            if (Directory.Exists(romDir))
                foreach (string file in Directory.GetFiles(romDir, "*.zip").Select(Path.GetFileName).Where(IsSupport)) support.Add(file);
            foreach (string file in Pending.Keys.Where(x => x.StartsWith("roms/" + Name + "/", StringComparison.OrdinalIgnoreCase)).Select(x => Path.GetFileName(x)).Where(IsSupport)) support.Add(file);
            foreach (string item in support) CopyIfAvailable(copy, "roms/" + Name + "/" + item, "roms/" + name + "/" + item);
            if (DefaultCore == "choko")
                CopyLegacyDefault(copy);
            var refs = Games.Select(g => g.Core).Concat(new[] { DefaultCore });
            foreach (string core in refs.Where(c => c.StartsWith("usb:", StringComparison.Ordinal)).Select(c => c.Substring(4)).Concat(refs.Where(ValidCoreName)).Distinct())
                CopyIfAvailable(copy, "patches/" + core, "patches/" + core);
            copy.Save();
            return copy;
        }

        void CopyLegacyDefault(Pack target)
        {
            foreach (string scope in new[] { Name, "default" })
            {
                string folder = "patches/" + scope + "/";
                string destFolder = "patches/" + target.Name + "/";
                string physical = PathFor(folder.TrimEnd('/'));
                if (Directory.Exists(physical))
                {
                    foreach (string marker in Directory.GetFiles(physical, "*.core.conf").OrderBy(p => p, StringComparer.Ordinal))
                    {
                        string file = Path.GetFileName(marker), core = file.Substring(0, file.Length - ".core.conf".Length);
                        if (!ValidCoreName(core) || Source("patches/" + core) == null) continue;
                        CopyIfAvailable(target, "patches/" + core, "patches/" + core);
                        CopyIfAvailable(target, folder + file, destFolder + file);
                        return;
                    }
                    if (Source(folder + "fba_libretro.so") != null)
                    {
                        CopyIfAvailable(target, folder + "fba_libretro.so", destFolder + "fba_libretro.so");
                        return;
                    }
                }
            }
            if (Source("patches/fba_libretro.so") != null)
                CopyIfAvailable(target, "patches/fba_libretro.so", "patches/" + target.Name + "/fba_libretro.so");
        }

        void CopyIfAvailable(Pack target, string source, string destination)
        {
            string location = Source(source);
            if (location == null) return;
            string existing = target.Source(destination);
            if (existing != null)
            {
                if (Hash(existing) != Hash(location)) throw new IOException("Different file already exists: " + destination + ". Use a new pack folder.");
                return;
            }
            target.Pending[destination] = location;
        }
    }
}
