using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace ChaManager
{
    sealed class InstalledCore
    {
        readonly string[] plan;
        public readonly string Name;
        public readonly long Bytes;
        public bool Blocked { get { return plan.Any(row => row.StartsWith("B\t", StringComparison.Ordinal)); } }
        public bool HasAssignments { get { return plan.Any(row => row.StartsWith("L\t", StringComparison.Ordinal) || row.StartsWith("G\t", StringComparison.Ordinal)); } }

        InstalledCore(string name, string[] plan, long bytes) { Name = name; this.plan = plan; Bytes = bytes; }
        public override string ToString() { return Name; }

        public static InstalledCore[] Read(string path, bool rename = false)
        {
            if (!File.Exists(path)) return new InstalledCore[0];
            return File.ReadLines(path, new UTF8Encoding(false, true)).Select(row => row.Split(new[] { '\t' }, 2))
                .Where(row => row.Length == 2 && Pack.ValidCoreName(row[0]))
                .GroupBy(row => row[0], StringComparer.Ordinal).Select(group =>
                {
                    string[] lines = group.Select(row => row[1]).ToArray();
                    string[] hash = lines[0].Split('\t');
                    long size;
                    if (lines.Length < 2 || !lines[1].StartsWith("D\t", StringComparison.Ordinal) ||
                        (!rename && lines[1] == "D\t" + group.Key) || hash.Length != 3 || hash[0] != "H" ||
                        !Regex.IsMatch(hash[1], @"\A[a-f0-9]{64}\z") || !Int64.TryParse(hash[2], out size) || size < 1)
                        return null;
                    return new InstalledCore(group.Key, lines, size);
                }).Where(core => core != null).OrderBy(core => core.Name, StringComparer.OrdinalIgnoreCase).ToArray();
        }

        static string Display(string name) { return name == "factory" ? "Built-in factory core" : name; }

        public string Summary(bool rename = false)
        {
            var details = plan.Skip(2).Select(row =>
            {
                string[] fields = row.Split('\t');
                if (fields.Length == 3 && fields[0] == "L")
                    return fields[1] + " (list default)" + (rename ? "" : " → " + Display(fields[2]));
                if (fields.Length == 4 && fields[0] == "G")
                    return fields[1] + " / " + fields[2] + (rename ? "" : " → " + Display(fields[3]));
                if (fields.Length == 2 && fields[0] == "B")
                    return "Manual dependency  " + fields[1];
                if (fields.Length == 3 && fields[0] == "R")
                    return fields[1].EndsWith("/device-default", StringComparison.Ordinal) ? "Device default" : fields[1];
                return row;
            }).ToArray();
            return String.Format("{0:N1} MiB on internal storage", Bytes / (1024.0 * 1024.0)) + Environment.NewLine + Environment.NewLine +
                (details.Length == 0 ? "No references were found in the installed game lists." : String.Join(Environment.NewLine, details));
        }

        public void WriteRequest(string path, string replacement = null)
        {
            if (Blocked) throw new IOException("Resolve the manual dependency before changing this core.");
            if (replacement != null && (!Pack.ValidCoreName(replacement) || replacement.StartsWith(".") || replacement == Name))
                throw new InvalidDataException("Enter a different, valid core filename ending in .so.");
            File.WriteAllText(path, Name + "\n" + (replacement == null ? "" : replacement + "\n") +
                String.Join("\n", plan) + "\n", new UTF8Encoding(false));
        }
    }
}
