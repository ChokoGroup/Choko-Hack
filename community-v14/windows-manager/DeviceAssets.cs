using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;

namespace ChaManager
{
    sealed class DeviceAssets
    {
        internal const long UploadLimit = 64 * 1024 * 1024;
        readonly SortedDictionary<string, string> rows = new SortedDictionary<string, string>(StringComparer.Ordinal);
        internal readonly Dictionary<string, string> Uploads = new Dictionary<string, string>(StringComparer.Ordinal);
        long bytes;

        public string AddLocal(string store, string path)
        {
            long length = new FileInfo(path).Length;
            if (length == 0 || length > UploadLimit)
                throw new InvalidDataException("Use a nonempty file within the 64 MiB limit, or import a larger pack from USB.");
            string hash = Pack.Hash(path);
            if (!Uploads.ContainsKey(hash))
            {
                if (bytes + length > UploadLimit)
                    throw new InvalidDataException("The new files exceed 64 MiB. Save them in smaller batches or use USB import.");
                bytes += length;
                Uploads.Add(hash, path);
            }
            Add(store, hash, length, "-");
            return hash;
        }

        public void AddExisting(string store, string hash, long size, string path)
        {
            if (path.Split('/').Any(part => part == "." || part == ".." || part == "") ||
                path.Any(ch => Char.IsControl(ch) || ch == '\\'))
                throw new InvalidDataException("Invalid path for an existing CHA asset.");
            Add(store, hash, size, path);
        }

        void Add(string store, string hash, long size, string source)
        {
            string key = store + "\t" + hash;
            if (source == "-" || !rows.ContainsKey(key))
                rows[key] = key + "\t" + size.ToString(CultureInfo.InvariantCulture) + "\t" + source;
        }

        public byte[] Manifest()
        {
            return new UTF8Encoding(false, true).GetBytes(String.Concat(rows.Values.Select(row => row + "\n")));
        }
    }
}
