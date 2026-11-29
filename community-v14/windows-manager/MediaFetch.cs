using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Reflection;
using System.Threading.Tasks;

namespace ChaManager
{
    sealed class MediaFetch : IDisposable
    {
        const string Source = "https://raw.githubusercontent.com/ChokoGroup/Choko-Hack-Automatic-Lists/" +
            "938e932d5fe28a1befc545bc9ec49d9a1d7e901d/CHA%20Choko%20Games%20Lists/";
        const string CatalogueHash = "d9ffc9e7cb73fbc7696e79873d4a1ab037c2410fd96c28733ff4a916b6b3b715";
        readonly string work = Path.Combine(Path.GetTempPath(), "cha-media-" + Guid.NewGuid().ToString("N"));
        readonly Dictionary<string, string> cached = new Dictionary<string, string>(StringComparer.Ordinal);
        Dictionary<string, string[]> catalogue;
        HashSet<string> diagrams;

        internal sealed class Slot
        {
            public Game Game;
            public string Kind, File;
            public bool Catalogued;
        }

        internal static Dictionary<string, string[]> ParseCatalogue(IEnumerable<string> lines)
        {
            var result = new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase);
            foreach (string raw in lines)
            {
                var row = raw.Split(new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
                if (row.Length >= 7 && Pack.Token(row[5]) && !result.ContainsKey(row[5]))
                    result.Add(row[5], new[] { row[4], row[6] });
            }
            return result;
        }

        public void Fetch(Slot[] slots)
        {
            Directory.CreateDirectory(work);
            if (catalogue == null)
            {
                string db = Download("games_all.txt", 2097152);
                if (db == null || Pack.Hash(db) != CatalogueHash)
                    throw new IOException("Could not download and verify the Choko media catalogue.");
                catalogue = ParseCatalogue(File.ReadLines(db));
                using (var source = Assembly.GetExecutingAssembly().GetManifestResourceStream("control-diagrams"))
                using (var reader = new StreamReader(source))
                    diagrams = new HashSet<string>(reader.ReadToEnd().Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries));
            }
            var groups = slots.GroupBy(slot => SourcePath(slot)).Where(group => group.Key != null).ToArray();
            Parallel.ForEach(groups, new ParallelOptions { MaxDegreeOfParallelism = 4 }, group =>
            {
                string file;
                lock (cached) cached.TryGetValue(group.Key, out file);
                if (file == null)
                {
                    file = Download(group.Key, 8 * 1024 * 1024);
                    if (file == null && group.First().Kind == "music")
                        file = Download("assets/sounds/music/set2/" + Path.GetFileName(group.Key), 8 * 1024 * 1024);
                    if (file != null && !ValidMedia(file, group.First().Kind)) file = null;
                    if (file != null) lock (cached) cached[group.Key] = file;
                }
                foreach (Slot slot in group) { slot.File = file; slot.Catalogued = true; }
            });
        }

        string SourcePath(Slot slot)
        {
            string[] disc;
            if (slot.Kind == "controls" || slot.Kind == "large")
            {
                string leaf = Path.GetFileNameWithoutExtension(slot.Game.Archive);
                string path = "assets/options/" + (slot.Kind == "large" ? "large/" : "") + leaf + ".png";
                return Pack.Token(leaf) && diagrams.Contains(path) ? path : null;
            }
            if (!catalogue.TryGetValue(slot.Game.Key, out disc) && !catalogue.TryGetValue(slot.Game.Archive, out disc))
                return null;
            string name = disc[slot.Kind == "art" ? 0 : 1];
            string extension = slot.Kind == "art" ? ".png" : ".ogg";
            if (!Pack.Token(name) || !name.EndsWith(extension, StringComparison.OrdinalIgnoreCase)) return null;
            return (slot.Kind == "art" ? "assets/games/" :
                slot.Kind == "alternate" ? "assets/sounds/music/set2/" : "assets/sounds/") + name;
        }

        static bool ValidMedia(string file, string kind)
        {
            byte[] signature = kind == "music" || kind == "alternate"
                ? new byte[] { 79, 103, 103, 83 } : new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 };
            using (var stream = File.OpenRead(file))
                return signature.All(value => stream.ReadByte() == value);
        }

        string Download(string path, int limit)
        {
            string target = Path.Combine(work, Guid.NewGuid().ToString("N") + "-" + Path.GetFileName(path));
            string url = Source + String.Join("/", path.Split('/').Select(Uri.EscapeDataString));
            bool saved = false;
            try
            {
                var request = (HttpWebRequest)WebRequest.Create(url);
                request.Timeout = request.ReadWriteTimeout = 10000;
                using (var response = request.GetResponse())
                {
                    if (response.ContentLength > limit) return null;
                    using (var source = response.GetResponseStream())
                    using (var destination = File.Create(target))
                    {
                        byte[] chunk = new byte[32768];
                        int size, total = 0;
                        while ((size = source.Read(chunk, 0, chunk.Length)) != 0)
                        {
                            total += size;
                            if (total > limit) return null;
                            destination.Write(chunk, 0, size);
                        }
                        saved = total > 0;
                    }
                }
                return saved ? target : null;
            }
            catch (WebException) { return null; }
            finally { if (!saved) File.Delete(target); }
        }

        public void Dispose()
        {
            if (Directory.Exists(work)) Directory.Delete(work, true);
        }
    }
}
