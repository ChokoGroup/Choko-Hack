using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading.Tasks;

namespace ChaManager
{
    sealed class MusicPreview : IDisposable
    {
        const uint AsyncFile = 0x00020003; // SND_FILENAME | SND_ASYNC | SND_NODEFAULT
        [DllImport("winmm.dll", CharSet = CharSet.Unicode)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool PlaySound(string file, IntPtr module, uint flags);
        string wav;
        int request;

        public async Task<bool> Play(string path)
        {
            Stop();
            int current = request;
            string destination = Path.Combine(Path.GetTempPath(), "cha-preview-" + Guid.NewGuid().ToString("N") + ".wav");
            try
            {
                await Task.Run(() => Decode(path, destination));
                if (current != request) return false;
                if (!PlaySound(destination, IntPtr.Zero, AsyncFile))
                    throw new IOException("Windows could not play the decoded preview. Check the active audio output.");
                wav = destination;
                destination = null;
                return true;
            }
            finally { Delete(destination); }
        }

        internal static void Decode(string source, string output)
        {
            string folder = Path.GetDirectoryName(typeof(MusicPreview).Assembly.Location);
            string codec = Path.Combine(folder, "bridge", "ogg-preview.exe");
            if (!File.Exists(codec)) throw new IOException("The OGG decoder is missing. Extract the complete Windows beta.");
            if (!File.Exists(source) || source.Contains("\"") || output.Contains("\""))
                throw new IOException("The selected track cannot be opened.");
            using (var process = Process.Start(new ProcessStartInfo(codec, "\"" + source + "\" \"" + output + "\"") {
                CreateNoWindow = true, UseShellExecute = false
            }))
            {
                if (!process.WaitForExit(15000))
                {
                    process.Kill();
                    throw new IOException("The music preview timed out.");
                }
                if (process.ExitCode != 0)
                    throw new IOException("The file could not be previewed as an OGG Vorbis track.");
            }
        }

        public void Stop()
        {
            request++;
            if (wav != null) PlaySound(null, IntPtr.Zero, 0);
            Delete(wav);
            wav = null;
        }

        static void Delete(string path)
        {
            if (path == null) return;
            try { File.Delete(path); }
            catch (IOException) { }
        }

        public void Dispose() { Stop(); }
    }
}
