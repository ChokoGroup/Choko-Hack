using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Globalization;
using System.Security.Cryptography;

namespace ChaManager
{
    sealed class OfflineCatalogue
    {
        static readonly Encoding Utf8 = new UTF8Encoding(false, true);
        static readonly Regex ListId = new Regex(@"\A(?:main|[a-f0-9]{20})\z");
        static readonly Regex ContentId = new Regex(@"\A[a-f0-9]{64}\z");
        readonly string root;
        readonly List<string[]> rows;
        public readonly byte[] Fingerprint;
        public readonly string Original;
        public readonly SortedDictionary<string, string> Lists = new SortedDictionary<string, string>();
        readonly string[] cores;
        readonly string[][] previews, dependencies;
        static readonly string[] AssetKinds = { "rom", "bios", "art", "music", "controls", "large", "alternate" };

        public OfflineCatalogue(string report)
        {
            root = report;
            Original = Find("STATE.TSV");
            Fingerprint = File.ReadAllBytes(Find("DEVICE.TXT"));
            string[] stamps = Read("DEVICE.TXT");
            var inputs = new[] { "VERSION.TXT", "STATE.TSV", "MAIN.TXT", "CORES.TSV", "TITLE.TXT" };
            if (stamps.Length != 6 || !Regex.IsMatch(stamps[0], @"\A[0-9a-fA-F]{32}\z"))
                throw new InvalidDataException("Invalid eMMC fingerprint.");
            for (int i = 0; i < inputs.Length; i++)
            {
                string path = Find(inputs[i]);
                if ((File.Exists(path) ? Pack.Hash(path) : "absent") != stamps[i + 1])
                    throw new InvalidDataException("The CHA report is incomplete: " + inputs[i]);
            }
            rows = Read("STATE.TSV").Where(line => line != "").Select(line => line.Split('\t')).ToList();
            if (rows.Any(row => row.Length < 2)) throw new InvalidDataException("Invalid internal catalogue.");
            cores = Read("INSTALLED.TXT").Where(Pack.ValidCoreName).Distinct().Select(name => "device:" + name).ToArray();
            previews = Read("MEDIA.TSV").Select(line => line.Split('\t')).Where(row => row.Length == 4).ToArray();
            dependencies = Read("DEPEND.TSV").Select(line => line.Split('\t')).Where(row => row.Length == 6).ToArray();
            foreach (var row in rows.Where(row => row[0] == "L"))
            {
                if (row.Length < 4 || !ListId.IsMatch(row[1])) throw new InvalidDataException("Invalid internal list ID.");
                if (row.Length < 5 || row[4] != "deleted") Lists.Add(row[1], row[2]);
            }
            if (!Lists.ContainsKey("main") && !rows.Any(row => row[0] == "L" && row[1] == "main"))
                AddMain();
        }

        string Find(string name) { return Path.Combine(root, name); }
        string[] Read(string name) { return File.Exists(Find(name)) ? File.ReadAllLines(Find(name), Utf8) : new string[0]; }
        void AddMain()
        {
            string title = Read("TITLE.TXT").FirstOrDefault();
            if (String.IsNullOrWhiteSpace(title)) title = "Main carousel";
            var routes = Read("CORES.TSV").Select(s => s.Split('\t')).Where(s => s.Length == 2)
                .GroupBy(s => s[0]).ToDictionary(g => g.Key, g => g.Last()[1]);
            rows.Add(new[] { "L", "main", title, "-" });
            foreach (string line in Read("MAIN.TXT"))
            {
                if (String.IsNullOrWhiteSpace(line) || line.TrimStart().StartsWith("#")) continue;
                string key = Native(line)[5], core;
                if (!Pack.Token(key) || !key.EndsWith(".zip", StringComparison.Ordinal))
                    throw new InvalidDataException("Move this custom main list to the shared library on the CHA first.");
                rows.Add(new[] { "E", "main", "stock", key, routes.TryGetValue(key, out core) ? core : "-", line });
            }
            Lists.Add("main", title);
        }

        static string[] Native(string row)
        {
            return Pack.ReadNativeRow(row);
        }
        static string DisplayCore(string value)
        {
            return value == "-" || value == "factory" || value.StartsWith("device:", StringComparison.Ordinal)
                ? value : "device:" + value;
        }
        IEnumerable<string[]> ForList(string id, string rowType)
        {
            return rows.Where(row => row[0] == rowType && row[1] == id);
        }
        string[] List(string id)
        {
            var row = ForList(id, "L").SingleOrDefault();
            if (!Lists.ContainsKey(id) || row == null) throw new InvalidDataException("The internal list could not be found.");
            return row;
        }

        public Pack Open(string id, string folder)
        {
            string[] list = List(id);
            const string name = ConnectedCha.SnapshotName;
            Directory.CreateDirectory(Path.Combine(folder, "assets", "games"));
            string prefix = Path.Combine(folder, name);
            var games = new List<string>();
            var assignments = new List<string>();
            foreach (var row in ForList(id, "E"))
            {
                games.Add(row[5]);
                if (row[4] != "-") assignments.Add(row[3] + "\t" + DisplayCore(row[4]));
            }
            File.WriteAllLines(prefix + ".txt", games, Utf8);
            File.WriteAllLines(prefix + ".cores.tsv", assignments, Utf8);
            File.WriteAllLines(prefix + ".metadata.tsv", ForList(id, "M").Select(row =>
                String.Join("\t", new[] { "M", "usb", "-", row[3], row[4], row[5] })), Utf8);
            File.WriteAllLines(prefix + ".core-options.tsv", ForList(id, "O").Select(row => String.Join("\t", row.Skip(3))), Utf8);
            File.WriteAllText(prefix + ".default-core", list[3] == "-" ? "device" : DisplayCore(list[3]), Utf8);
            Pack result = Pack.Open(folder, name);
            result.Connected = true;
            result.DisplayTitle = list[2];
            result.DeviceCores = cores;
            foreach (Game game in result.Games)
            {
                string reference = ForList(id, "E").First(row => row[3] == game.Key)[2];
                var shared = rows.FirstOrDefault(row => row[0] == "G" && row[1] == reference && row.Length >= 10);
                if (shared != null)
                {
                    for (int i = 2; i < 6; i++)
                        if (ContentId.IsMatch(shared[i + 3])) game.PresentDeviceMedia.Add(AssetKinds[i]);
                    if (rows.Any(row => row.Length == 3 && row[0] == "T" && row[1] == reference && ContentId.IsMatch(row[2])))
                        game.PresentDeviceMedia.Add("alternate");
                }
                else
                {
                    foreach (var asset in dependencies.Where(row => row[0] == reference && row[1] == game.Key))
                        if (asset[2] == "controls" || asset[2] == "large" ||
                            (asset[2] == "alternate" && game.Music != "silent.ogg"))
                            game.PresentDeviceMedia.Add(asset[2]);
                }
                foreach (var media in previews.Where(row => row[0] == reference && row[1] == game.Key))
                {
                    if (media[3] == "-")
                    {
                        if (!game.PreviewMedia.ContainsKey(media[2])) game.PreviewMedia[media[2]] = "";
                        continue;
                    }
                    if (Regex.IsMatch(media[3], @"\A(?:PREVIEW/[a-f0-9]{64}\.png|SOUND/[a-f0-9]{64}\.ogg)\z"))
                    {
                        string path = Find(media[3]);
                        if (File.Exists(path)) game.PreviewMedia[media[2]] = path;
                    }
                }
            }
            return result;
        }

        public DeviceAssets WriteChanges(string id, Pack document, string destination)
        {
            string[] list = List(id);
            var errors = document.Validate();
            if (errors.Count != 0) throw new InvalidDataException(String.Join(Environment.NewLine, errors.Take(20)));
            if (document.Games.Count == 0) throw new InvalidDataException("Keep at least one game in the connected list.");
            var originals = ForList(id, "E").ToDictionary(row => row[3], StringComparer.Ordinal);
            var records = new List<string[]>();
            var newShared = new List<string[]>();
            var known = new HashSet<string>(rows.Where(r => r[0] == "G").Select(r => r[1]), StringComparer.Ordinal);
            var assets = new DeviceAssets();
            var settings = (string[])list.Clone();
            if (document.DisplayTitle != list[2]) settings[2] = Pack.ValidTitle(document.DisplayTitle);
            settings[3] = Core(document.DefaultCore, true);
            foreach (Game game in document.Games)
            {
                string[] before;
                originals.TryGetValue(game.Key, out before);
                if ((before == null && game.DeviceRom == null) || !new[] { "A", "B", "C", "D", "E" }.Contains(game.Profile))
                    throw new InvalidDataException("A game entry changed its ROM key or has an invalid button profile.");
                string[] native = before == null ? null : Native(before[5]);
                string reference = before == null ? "-" : before[2];
                string line = String.Join(" ", new[] { game.Profile, game.NativeSystem, game.NativeGenre, game.Year,
                    Cleared(game, "art") || native == null ? "generic.png" : native[4], game.Key,
                    Cleared(game, "music") || native == null ? "silent.ogg" : native[6], Pack.NormalizeFlags(game.Flags), game.Title });
                if (game.DeviceRom != null || game.DeviceMedia.Count != 0)
                    reference = MakeVariant(reference, game, line, assets, known, newShared);
                records.Add(new[] { "E", id, reference, game.Key, Core(game.Core, false), line });
                if (game.Badge != "" || game.Genre != "")
                    records.Add(new[] { "M", id, reference, game.Key, game.Badge == "" ? "-" : game.Badge, game.Genre == "" ? "-" : game.Genre });
                foreach (var option in game.Options)
                    records.Add(new[] { "O", id, reference, game.Key, option.Key, option.Value });
            }
            if (document.DeviceBios != null)
                records.Add(new[] { "B", id, assets.AddLocal("roms", document.DeviceBios) });
            var replaced = document.DeviceBios == null ? new[] { "E", "M", "O", "L" } : new[] { "E", "M", "O", "L", "B" };
            var preserved = rows.Where(row => row[1] != id || !replaced.Contains(row[0]));
            string text = String.Concat(preserved.Concat(new[] { settings }).Concat(newShared).Concat(records).Select(row => String.Join("\t", row) + "\n"));
            if (Utf8.GetByteCount(text) > 2097152) throw new InvalidDataException("The updated catalogue exceeds the supported size.");
            File.WriteAllText(destination, text, Utf8);
            return assets;
        }
        static bool Cleared(Game game, string kind)
        {
            string path;
            return game.DeviceMedia.TryGetValue(kind, out path) && path == null;
        }
        string MakeVariant(string prior, Game game, string line, DeviceAssets changes, HashSet<string> known, List<string[]> extra)
        {
            string[] digests = Enumerable.Repeat("-", AssetKinds.Length).ToArray();
            var shared = rows.FirstOrDefault(r => r[0] == "G" && r[1] == prior && r.Length >= 10);
            for (int i = 0; i < AssetKinds.Length; i++)
            {
                string kind = AssetKinds[i], local = null, store = i < 2 ? "roms" : "media";
                if (i == 0) local = game.DeviceRom;
                else if (game.DeviceMedia.TryGetValue(kind, out local) && local == null) continue;
                if (local != null) { digests[i] = changes.AddLocal(store, local); continue; }
                if (shared != null)
                {
                    var alternate = rows.FirstOrDefault(r => r.Length == 3 && r[0] == "T" && r[1] == prior);
                    digests[i] = i == 6 ? (alternate == null ? "-" : alternate[2]) : shared[i + 3];
                    continue;
                }
                var baseAsset = dependencies.FirstOrDefault(r => r[0] == prior && r[1] == game.Key && r[2] == kind);
                long size;
                if (baseAsset != null && ContentId.IsMatch(baseAsset[3]) &&
                    Int64.TryParse(baseAsset[4], NumberStyles.None, CultureInfo.InvariantCulture, out size) && size > 0)
                {
                    digests[i] = baseAsset[3];
                    changes.AddExisting(store, digests[i], size, baseAsset[5]);
                }
            }
            if (!ContentId.IsMatch(digests[0])) throw new InvalidDataException("The CHA report could not locate the ROM for " + game.Title + ".");
            string reference;
            using (var sha = SHA256.Create())
                reference = BitConverter.ToString(sha.ComputeHash(Utf8.GetBytes("windows assets\n" + game.Key + "\n" + String.Join("\n", digests)))).Replace("-", "").ToLowerInvariant();
            if (known.Add(reference))
            {
                extra.Add(new[] { "G", reference, game.Key }.Concat(digests.Take(6)).Concat(new[] { line }).ToArray());
                if (digests[6] != "-") extra.Add(new[] { "T", reference, digests[6] });
                foreach (var original in rows.Where(r => r.Length == 5 && r[0] == "X" && r[4] == prior))
                    extra.Add(new[] { "X", original[1], original[2], original[3], reference });
            }
            return reference;
        }
        string Core(string value, bool defaultCore)
        {
            if (value == (defaultCore ? "device" : "")) return "-";
            if (value == "factory") return value;
            if (cores.Contains(value, StringComparer.Ordinal)) return value.Substring(7);
            throw new InvalidDataException("This core is unavailable on the CHA: " + value);
        }
    }
}
