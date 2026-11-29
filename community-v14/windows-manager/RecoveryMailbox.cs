using System;
using System.IO;
using System.Text;

namespace ChaManager
{
    static class RecoveryMailbox
    {
        const int Sector = 512;
        const int First = 2048;
        const int Fat = First + 4;
        const int Root = Fat + 512;
        const int Data = Root + 32;
        const int DiskBytes = 72 * 1024 * 1024;
        const int FileBytes = 68 * 1024 * 1024;
        internal const string Label = "CHA_INBOX";
        const string FileName = "MANAGER.BIN";
        static readonly byte[] Zeros = new byte[Sector];

        internal static byte[] Seed(byte[] report)
        {
            if (BitConverter.ToUInt16(report, First * Sector + 11) != Sector ||
                report[First * Sector + 13] != 4 || BitConverter.ToUInt16(report, First * Sector + 14) != 4 ||
                report[First * Sector + 16] != 2 || BitConverter.ToUInt16(report, First * Sector + 17) != 512 ||
                BitConverter.ToUInt16(report, First * Sector + 22) != 256 ||
                BitConverter.ToUInt32(report, 454) != First)
                throw new InvalidDataException("Unexpected recovery FAT16 geometry.");
            byte[] seed = new byte[Data * Sector];
            Buffer.BlockCopy(report, 0, seed, 0, First * Sector + 4 * Sector);
            PutInt(seed, 458, DiskBytes / Sector - First);
            PutInt(seed, First * Sector + 32, DiskBytes / Sector - First);
            PutInt(seed, First * Sector + 39, 0x1471c4e0);
            PutText(seed, First * Sector + 43, "CHA_INBOX  ");
            int clusters = FileBytes / (4 * Sector);
            for (int start = Fat; start <= Fat + 256; start += 256)
            {
                PutShort(seed, start * Sector, 0xfff8);
                PutShort(seed, start * Sector + 2, 0xffff);
                for (int i = 2; i < clusters + 2; i++)
                    PutShort(seed, start * Sector + i * 2, i == clusters + 1 ? 0xffff : i + 1);
            }
            PutText(seed, Root * Sector, "CHA_INBOX  ");
            seed[Root * Sector + 11] = 8;
            int entry = Root * Sector + 32;
            PutText(seed, entry, "MANAGER BIN");
            seed[entry + 11] = 0x20;
            PutShort(seed, entry + 26, 2);
            PutInt(seed, entry + 28, FileBytes);
            return seed;
        }

        internal static void Send(string volume, string session, string token)
        {
            string path = Path.Combine(volume, FileName);
            using (var target = new FileStream(path, FileMode.Open, FileAccess.Write, FileShare.ReadWrite, 65536, FileOptions.WriteThrough))
            {
                if (!Matches(volume, session)) throw new IOException("The CHA recovery workspace has changed.");
                var header = Encoding.ASCII.GetBytes("CHA-INBOX-1\n" + session + "\n" + token + "\nfel\n");
                target.Write(header, 0, header.Length);
                target.Write(Zeros, 0, Sector - header.Length);
                target.Flush(true);
            }
        }

        internal static bool Matches(string volume, string session)
        {
            using (var input = new FileStream(Path.Combine(volume, FileName), FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                if (input.Length != FileBytes) return false;
                input.Position = FileBytes - Sector;
                byte[] token = new byte[session.Length];
                return input.Read(token, 0, token.Length) == token.Length && Encoding.ASCII.GetString(token) == session;
            }
        }

        static void PutText(byte[] target, int offset, string value)
        {
            Encoding.ASCII.GetBytes(value).CopyTo(target, offset);
        }
        static void PutInt(byte[] target, int offset, int value)
        {
            BitConverter.GetBytes(value).CopyTo(target, offset);
        }
        static void PutShort(byte[] target, int offset, int value)
        {
            BitConverter.GetBytes((ushort)value).CopyTo(target, offset);
        }
    }
}
