using System;
using System.IO;
using System.Linq;
using System.Windows.Forms;

namespace ChaManager
{
    static class SelfTest
    {
        static void Require(bool value, string message)
        {
            if (!value) throw new InvalidDataException(message);
        }

        static void TestUsbCleanup(string temp)
        {
            string usb = Path.Combine(temp, "usb");
            var cleanup = new UsbCleanup(usb);
            var pack = new Pack(Path.Combine(usb, "Collections"), "Old list");
            Directory.CreateDirectory(Path.Combine(usb, "CHA_MOD"));
            Directory.CreateDirectory(Path.Combine(usb, "Old diagnostics"));
            foreach (string folder in new[] { "roms/Old list", "roms/Keep list", "assets/games", "assets/sounds" })
                Directory.CreateDirectory(pack.PathFor(folder));
            File.WriteAllText(pack.PathFor("usb_exec.sh"), "# standard fixture: games_all.txt assets/games");
            File.WriteAllText(pack.PathFor("Old list.txt"), "A 0 B 1990 shared.png old.zip old.ogg 0 Old game\n");
            File.WriteAllText(pack.PathFor("Keep list.txt"), "A 0 B 1991 shared.png keep.zip keep.ogg 0 Keep game\n");
            foreach (string file in new[] { "roms/Old list/old.zip", "roms/Old list/neogeo.zip", "roms/Old list/old.srm", "roms/Old list/unknown.zip",
                "assets/games/shared.png", "assets/sounds/old.ogg", "Old list.core-options.tsv" })
                File.WriteAllText(pack.PathFor(file), "");

            Require(cleanup.RootItems().Contains("Old diagnostics") && !cleanup.RootItems().Contains("CHA_MOD"), "USB updater protection failed.");
            Require(cleanup.Packs().SequenceEqual(new[] { "Collections" }), "USB packs could not be identified.");
            UsbCleanup.SetHidden(pack, "Keep list", true);
            Require(!Pack.Lists(pack.Root).Contains("Keep list") && Pack.Lists(pack.Root, true).Contains("Keep list"),
                "A hidden list was not filtered or could no longer be restored.");
            Require(UsbCleanup.CleanupLists(pack.Root).Contains("Keep list"), "The cleanup view hid a restorable list.");
            var archive = UsbCleanup.ListPlan(pack, "Old list").Items;
            Require(archive.Contains("assets/sounds/old.ogg") && archive.Contains("roms/Old list/old.zip") &&
                !archive.Any(file => file.EndsWith("shared.png") || file.EndsWith("neogeo.zip") || file.EndsWith("old.srm") || file.EndsWith("unknown.zip")),
                "USB archive did not preserve shared media, BIOS or saves.");
            UsbCleanup.SetHidden(pack, "Keep list", false);
            Require(Pack.Lists(pack.Root).Contains("Keep list"), "The hidden list could not be restored.");
            File.Delete(pack.PathFor("Keep list.txt"));
            Require(!UsbCleanup.ListPlan(pack, "Old list").Items.Contains("assets/sounds/old.ogg"),
                "Media should stay in place when another list has no catalogue.");
            UsbCleanup.MarkArchived(pack, "Old list");
            Require(!UsbCleanup.CleanupLists(pack.Root).Contains("Old list"), "An archived list still appeared in the cleanup view.");
            Require(UsbCleanup.CleanupLists(pack.Root, true).Contains("Old list"), "Archived leftovers could not be cleaned up.");
            UsbCleanup.ListPlan(pack, "Old list", true).DeletePermanently(() => { });
            Require(!Directory.Exists(pack.PathFor("roms/Old list")) && !UsbCleanup.HasCleanup(pack, "Old list") &&
                File.Exists(pack.PathFor("assets/games/shared.png")), "Permanent cleanup left retired files or removed shared artwork.");
            cleanup.TopLevelPlan(new[] { "Old diagnostics" }).DeletePermanently(() => { });
            Require(!Directory.Exists(Path.Combine(usb, "Old diagnostics")), "Permanent folder deletion created leftovers.");
            string settingPath = Path.Combine(temp, "settings", "usb-archive-folder.txt");
            var settings = new UsbArchiveSettings(settingPath);
            Require(settings.Load() == "", "A default archive path was assumed before setup.");
            settings.Save(Path.Combine(temp, "My archive"));
            Require(new UsbArchiveSettings(settingPath).Load() == Path.Combine(temp, "My archive"),
                "The chosen archive folder was not saved for the next session.");
            settings.Save(Path.Combine(temp, "Another archive"));
            Require(new UsbArchiveSettings(settingPath).Load() == Path.Combine(temp, "Another archive"),
                "The previous archive folder was not replaced.");
            string report = Path.Combine(temp, "coreops.tsv");
            string stamp = new string('a', 64) + "\t1048576\n";
            File.WriteAllText(report, "optional.so\tH\t" + stamp + "optional.so\tD\tfactory\n" +
                "optional.so\tL\tTest games\tfactory\n" +
                "default.so\tH\t" + stamp + "default.so\tD\tdefault.so\n");
            InstalledCore core = InstalledCore.Read(report).Single();
            Require(core.Name == "optional.so" && core.HasAssignments && !core.Blocked &&
                core.Summary().Contains("Built-in factory core"), "The core-removal preview omitted a dependency or offered the default.");
            string request = Path.Combine(temp, "core-request.tsv");
            core.WriteRequest(request);
            Require(File.ReadAllText(request).StartsWith("optional.so\nH\t"),
                "The removal request did not retain the reviewed core fingerprint.");
        }

        public static int Run(string report, string fixtureParent)
        {
            string temp = Path.Combine(Path.GetTempPath(), "cha-manager-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(temp);
            try
            {
                TestUsbCleanup(temp);
                string root = Path.Combine(temp, "pack");
                string archive = Path.Combine(temp, "arcade.zip");
                File.WriteAllText(archive, "Fixture: retro_load_game retro_api_version");
                string media = Path.Combine(temp, "art.png");
                using (var bitmap = new System.Drawing.Bitmap(2, 2)) bitmap.Save(media, System.Drawing.Imaging.ImageFormat.Png);
                var pack = new Pack(root, "Mixed collection");
                Game first = Pack.FromArchive(archive);
                first.Title = "Arcade – Test";
                first.Badge = "cps3";
                first.Genre = "Beat 'em up";
                first.Year = "1999";
                first.Core = "usb:test.so";
                first.Options.Add("sample_option", "enabled");
                string prefix = "roms/Mixed collection/";
                pack.Pending.Add(prefix + first.Archive, archive);
                pack.Pending.Add(prefix + "neogeo.zip", archive);
                pack.Pending.Add("patches/test.so", archive);
                foreach (string location in pack.Media(first)) pack.Pending.Add(location, location.EndsWith(".png") ? media : archive);
                var second = new Game { Key = "md_console", Title = "Console test", Core = "factory", Badge = "megadrive" };
                pack.Pending.Add(prefix + "console.zip", archive);
                pack.Games.Add(first);
                pack.Games.Add(second);
                pack.DefaultCore = "usb:test.so";
                pack.Comments.Add("# Catalogue comment");
                pack.Save();
                var opened = Pack.Open(root, pack.Name);
                UsbCleanup.RenameList(opened, "New display name");
                Require(Pack.Open(root, pack.Name).DisplayTitle == "New display name" && Directory.Exists(opened.PathFor(prefix.TrimEnd('/'))),
                    "The USB rename did not preserve the ROM folder.");
                Require(opened.Comments.Count == 1 && opened.Games.Count == 2, "Catalogue did not round trip.");
                var reread = opened.Games[0];
                Require(reread.Title == first.Title && reread.Badge == first.Badge && reread.Genre == first.Genre &&
                    reread.Year == first.Year && reread.Core == first.Core && reread.Options["sample_option"] == "enabled" &&
                    opened.DefaultCore == pack.DefaultCore && opened.Cores().Contains(first.Core), "Tags or cores did not round trip.");
                Require(opened.Games[1].Archive == "console.zip" && opened.Games[1].Core == "factory", "Console alias was lost.");
                string catalogue = opened.PathFor(opened.Name + ".txt");
                string[] catalogueRows = File.ReadAllLines(catalogue);
                catalogueRows[1] = catalogueRows[1].Replace(" 0 Arcade", " Arcade");
                catalogueRows[2] = catalogueRows[2].Replace(" 0 Console test", " -1 Console test");
                File.WriteAllLines(catalogue, catalogueRows);
                opened = Pack.Open(root, pack.Name);
                Require(opened.Games[0].Flags == "0" && opened.Games[0].Title == first.Title &&
                    opened.Games[1].Flags == "-1", "Legacy flags or title were misread.");
                opened.Games[0].Flags = "";
                opened.Games.Reverse();
                opened.Save();
                Require(Pack.Open(root, pack.Name).Games.Single(g => g.Key == first.Key).Flags == "0", "Blank flags did not save as 0.");
                Require(Pack.Open(root, pack.Name).Games[0].Key == "md_console", "Game order was lost.");
                string target = Path.Combine(temp, "usb", "CHA Choko Games Lists");
                var exported = opened.Export(target, "Travel collection");
                var reopened = Pack.Open(target, exported.Name);
                Require(reopened.Validate().Count == 0 && reopened.Source("roms/Travel collection/neogeo.zip") != null &&
                    reopened.Source("usb_exec.sh") != null && reopened.Media(reread).All(p => reopened.Source(p) != null),
                    "The export omitted pack files.");
                bool conflict = false;
                File.WriteAllText(exported.PathFor("assets/games/" + first.Art), "different asset");
                try { opened.Export(target, "Conflict test"); }
                catch (IOException) { conflict = true; }
                Require(conflict && Pack.Lists(target).SequenceEqual(new[] { exported.Name }), "A conflict damaged the destination.");
                string marker = exported.PathFor("patches/default/test.so.core.conf");
                Directory.CreateDirectory(Path.GetDirectoryName(marker));
                File.WriteAllText(marker, "");
                exported.RenameUsbCore("test.so", "renamed.so");
                var renamed = Pack.Open(target, exported.Name);
                Require(renamed.DefaultCore == "usb:renamed.so" && renamed.Games.Any(game => game.Core == "usb:renamed.so") &&
                    File.Exists(renamed.PathFor("patches/default/renamed.so.core.conf")) && !File.Exists(marker) &&
                    !File.Exists(renamed.PathFor("patches/test.so")), "The USB core and its references were not renamed.");
                opened.Games.Add(opened.Games[0]);
                Require(opened.Validate().Any(m => m.Contains("Duplicate ROM key")), "A duplicate ROM passed validation.");
                opened.Games.RemoveAt(opened.Games.Count - 1);
                string reportFolder = Path.Combine(temp, "report");
                Directory.CreateDirectory(reportFolder);
                string deviceVersion = Path.Combine(reportFolder, "VERSION.TXT");
                string main = Path.Combine(reportFolder, "MAIN.TXT");
                File.WriteAllText(deviceVersion, "14.0.0\n");
                File.WriteAllText(main, "A 1 P 1989 strider.png strider.zip strider.ogg 0 Strider\n");
                File.WriteAllText(Path.Combine(reportFolder, "INSTALLED.TXT"), "compatible.so\n");
                string identity = Path.Combine(reportFolder, "DEVICE.TXT");
                File.WriteAllText(identity, new string('a', 32) + "\n" + Pack.Hash(deviceVersion) +
                    "\nabsent\n" + Pack.Hash(main) + "\nabsent\nabsent\n");
                var internalLibrary = new OfflineCatalogue(reportFolder);
                Require(internalLibrary.Lists["main"] == "Main carousel", "The standalone main list did not open.");
                var connectedDocument = internalLibrary.Open("main", Path.Combine(temp, "device-editor"));
                var connectedGame = connectedDocument.Games[0];
                connectedDocument.DisplayTitle = "Renamed carousel";
                connectedGame.Title = "Strider – Test";
                connectedGame.Core = "device:compatible.so";
                connectedGame.Options.Add("test_option", "enabled");
                string edits = Path.Combine(temp, "edits.tsv");
                internalLibrary.WriteChanges("main", connectedDocument, edits);
                var change = File.ReadAllText(edits);
                Require(change.Contains("L\tmain\tRenamed carousel\t-") && change.Contains("E\tmain\tstock\tstrider.zip\tcompatible.so") &&
                    change.Contains("strider.ogg 0 Strider – Test\n") &&
                    change.Contains("O\tmain\tstock\tstrider.zip\ttest_option\tenabled\n"), "The standalone edit did not round trip.");
                Require(File.ReadAllText(main).EndsWith("strider.ogg 0 Strider\n"), "Opening a report changed the original list.");
                string romHash = Pack.Hash(archive);
                File.WriteAllText(Path.Combine(reportFolder, "DEPEND.TSV"),
                    "stock\tstrider.zip\trom\t" + romHash + "\t" + new FileInfo(archive).Length + "\tusr/share/roms/strider.zip\n");
                internalLibrary = new OfflineCatalogue(reportFolder);
                connectedDocument = internalLibrary.Open("main", Path.Combine(temp, "device-editor-media"));
                connectedDocument.Games[0].DeviceMedia["art"] = media;
                var added = new Game { Key = "added.zip", Title = "Added game", DeviceRom = archive, Core = "device:compatible.so" };
                added.DeviceMedia["alternate"] = media;
                connectedDocument.Games.Add(added);
                DeviceAssets transfer = internalLibrary.WriteChanges("main", connectedDocument, edits);
                string[] output = File.ReadAllLines(edits);
                Require(output.Count(row => row.StartsWith("G\t")) == 2 &&
                    output.Any(row => row.StartsWith("E\tmain\t") && row.Contains("\tadded.zip\tcompatible.so\t")) &&
                    transfer.Uploads.Count == 2, "The connected asset changes did not preserve both ROM entries.");
                string plan = System.Text.Encoding.UTF8.GetString(transfer.Manifest());
                Require(plan.Contains("roms\t" + romHash) && !plan.Contains("../"), "The device asset plan is invalid.");
                connectedDocument.Games[0].DeviceMedia["art"] = null;
                connectedDocument.Games[0].DeviceMedia["music"] = null;
                internalLibrary.WriteChanges("main", connectedDocument, edits);
                Require(File.ReadAllText(edits).Contains("generic.png strider.zip silent.ogg"),
                    "Clearing media retained the original art or music filename.");
                var index = MediaFetch.ParseCatalogue(new[] { "A 0 B 1990 test.png test.zip test.ogg 0 Example" });
                Require(index["test.zip"].SequenceEqual(new[] { "test.png", "test.ogg" }), "The media catalogue was not read correctly.");
                bool incompatibleReport = false;
                File.AppendAllText(main, "# changed\n");
                try { new OfflineCatalogue(reportFolder); }
                catch (InvalidDataException) { incompatibleReport = true; }
                Require(incompatibleReport, "An incomplete recovery report was accepted.");
                Application.EnableVisualStyles();
                using (var form = new MainWindow(null))
                {
                    form.OpenRoot(root, false);
                    form.ShowInTaskbar = false;
                    form.Opacity = 0;
                    form.Show();
                    Application.DoEvents();
                    using (var image = new System.Drawing.Bitmap(form.Width, form.Height))
                    {
                        form.DrawToBitmap(image, new System.Drawing.Rectangle(0, 0, image.Width, image.Height));
                        image.Save(Path.ChangeExtension(report, ".png"), System.Drawing.Imaging.ImageFormat.Png);
                    }
                }
                bool applied = false;
                using (var editor = new GameEditor(
                    new[] { "Arcade – Test", "arcade.zip", "1999", "cps3", "Fighter", "factory", "A", "art.png", "arcade.ogg", "0", "F", "0" },
                    new string[12][], false, false, "", (values, kind) => kind == "art" ? media : null,
                    (values, options, replacements) => applied = values[0] == "Arcade – Test" && replacements.Count == 0))
                {
                    editor.Opacity = 0;
                    editor.ShowInTaskbar = false;
                    editor.Show();
                    Application.DoEvents();
                    var artwork = Descendants(editor).OfType<PictureBox>().Single();
                    Require(artwork.Image != null && artwork.Height > 100, "The game editor artwork preview did not render.");
                    Descendants(editor).OfType<Button>().Single(button => button.Text == "Apply").PerformClick();
                    Require(applied, "The game editor did not apply edits.");
                }
                if (fixtureParent != null)
                    opened.Export(Path.Combine(fixtureParent, "CHA Choko Games Lists"), "Windows export test");
                File.WriteAllText(report, "PASS: WinForms startup and game editor; catalogue and connected edits; USB cleanup and shared-file protection; installed core dependency preview and protected defaults.");
                return 0;
            }
            catch (Exception error)
            {
                File.WriteAllText(report, error.ToString());
                return 1;
            }
            finally
            {
                Directory.Delete(temp, true);
            }
        }

        static System.Collections.Generic.IEnumerable<Control> Descendants(Control parent)
        {
            foreach (Control child in parent.Controls)
            {
                yield return child;
                foreach (Control nested in Descendants(child)) yield return nested;
            }
        }
    }
}
