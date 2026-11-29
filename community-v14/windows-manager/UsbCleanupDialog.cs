using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ChaManager
{
    sealed class UsbCleanupDialog : Form
    {
        sealed class Item
        {
            public Pack Pack;
            public string Name;
            public bool Hidden, CleanupPending, Archived;
        }

        readonly string drive;
        readonly uint volumeSerial;
        readonly UsbCleanup cleanup;
        readonly UsbArchiveSettings settings;
        readonly ComboBox view = new ComboBox();
        readonly ListView rows = new ListView();
        readonly Button archive = new Button(), permanent = new Button(), visibility = new Button(), changeArchive = new Button();
        readonly Label status = new Label(), archiveLocation = new Label();
        string archiveFolder;
        bool busy;
        public bool Changed { get; private set; }

        public UsbCleanupDialog(string drive)
        {
            this.drive = drive;
            volumeSerial = ReadVolumeSerial();
            cleanup = new UsbCleanup(drive);
            settings = new UsbArchiveSettings(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "CHA Game List Manager", "usb-archive-folder.txt"));
            archiveFolder = settings.Load();
            Text = "Clean up USB";
            StartPosition = FormStartPosition.CenterParent;
            Size = new Size(770, 555);
            MinimumSize = new Size(610, 395);
            Font = new Font("Segoe UI", 10);
            AutoScaleMode = AutoScaleMode.Dpi;

            var layout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 6, Padding = new Padding(16) };
            foreach (int height in new[] { 30, 44, 38 }) layout.RowStyles.Add(new RowStyle(SizeType.Absolute, height));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 32));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 42));
            Controls.Add(layout);
            var disk = new DriveInfo(drive);
            layout.Controls.Add(new Label { Text = disk.VolumeLabel + " (" + drive + ")", Dock = DockStyle.Fill, AutoEllipsis = true }, 0, 0);
            view.DropDownStyle = ComboBoxStyle.DropDownList;
            view.Width = 230;
            view.Items.AddRange(new[] { "USB files and folders", "Game lists" });
            layout.Controls.Add(view, 0, 1);

            var destination = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 1 };
            destination.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            destination.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            archiveLocation.Dock = DockStyle.Fill;
            archiveLocation.AutoEllipsis = true;
            archiveLocation.TextAlign = ContentAlignment.MiddleLeft;
            changeArchive.Text = "Set archive folder…";
            changeArchive.AutoSize = true;
            changeArchive.Click += (s, e) => Try(() => ChooseArchiveFolder());
            destination.Controls.Add(archiveLocation, 0, 0);
            destination.Controls.Add(changeArchive, 1, 0);
            layout.Controls.Add(destination, 0, 2);
            ShowArchiveFolder();

            rows.View = View.Details;
            rows.FullRowSelect = true;
            rows.HideSelection = false;
            rows.Dock = DockStyle.Fill;
            rows.Columns.Add("Name", 315);
            rows.Columns.Add("Location", 210);
            rows.Columns.Add("Status", 145);
            layout.Controls.Add(rows, 0, 3);
            status.Dock = DockStyle.Fill;
            status.TextAlign = ContentAlignment.MiddleLeft;
            status.AutoEllipsis = true;
            layout.Controls.Add(status, 0, 4);

            var actions = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false };
            var close = new Button { Text = "Close", DialogResult = DialogResult.Cancel, AutoSize = true };
            archive.Text = "Preview and archive…";
            permanent.Text = "Delete permanently…";
            foreach (Button button in new[] { archive, permanent, visibility, close })
            {
                button.AutoSize = true;
                button.Height = 33;
                actions.Controls.Add(button);
            }
            layout.Controls.Add(actions, 0, 5);
            CancelButton = close;
            view.SelectedIndexChanged += (s, e) => Try(Reload);
            rows.SelectedIndexChanged += (s, e) => UpdateActions();
            visibility.Click += (s, e) => Try(ChangeVisibility);
            archive.Click += (s, e) => RemoveSelection(false);
            permanent.Click += (s, e) => RemoveSelection(true);
            FormClosing += (s, e) => { if (busy) e.Cancel = true; };
            view.SelectedIndex = 0;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool GetVolumeInformation(string root, IntPtr label, uint labelSize,
            out uint serial, out uint maxName, out uint flags, IntPtr fileSystem, uint fileSystemSize);

        uint ReadVolumeSerial()
        {
            uint serial, maxName, flags;
            if (!GetVolumeInformation(drive, IntPtr.Zero, 0, out serial,
                out maxName, out flags, IntPtr.Zero, 0))
                throw new IOException("Could not identify the USB stick. Reconnect it and reopen cleanup.");
            return serial;
        }

        void VerifyStick()
        {
            if (ReadVolumeSerial() != volumeSerial)
                throw new IOException("A different drive is connected. Reopen USB cleanup before making changes.");
        }

        void Try(Action action)
        {
            try { action(); }
            catch (Exception error) { ShowError(error); }
        }

        void ShowError(Exception error)
        {
            MessageBox.Show(this, error.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }

        void ShowArchiveFolder()
        {
            archiveLocation.Text = archiveFolder.Length == 0 ? "Archive folder has not been set." : "Archive folder  " + archiveFolder;
            changeArchive.Text = archiveFolder.Length == 0 ? "Set archive folder…" : "Change archive folder…";
        }

        string ChooseArchiveFolder()
        {
            string selected = FolderPicker.Show(this, "Choose the default folder for USB archives.");
            if (selected == null) return null;
            selected = UsbCleanup.ValidateArchiveDestination(drive, selected);
            settings.Save(selected);
            archiveFolder = selected;
            ShowArchiveFolder();
            return selected;
        }

        string ArchiveDestination()
        {
            if (archiveFolder.Length == 0) return ChooseArchiveFolder();
            try { return UsbCleanup.ValidateArchiveDestination(drive, archiveFolder); }
            catch (IOException error)
            {
                MessageBox.Show(this, error.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return ChooseArchiveFolder();
            }
        }

        void Reload()
        {
            VerifyStick();
            rows.BeginUpdate();
            try
            {
                rows.Items.Clear();
                rows.MultiSelect = view.SelectedIndex == 0;
                var packs = new HashSet<string>(cleanup.Packs(), StringComparer.OrdinalIgnoreCase);
                if (view.SelectedIndex == 0)
                {
                    foreach (string name in cleanup.RootItems())
                    {
                        var row = new ListViewItem(new[] { name, "USB root",
                            packs.Contains(name) ? "Game pack" :
                            Directory.Exists(Path.Combine(drive, name)) ? "Folder" : "File" });
                        row.Tag = new Item { Name = name };
                        rows.Items.Add(row);
                    }
                    status.Text = "The active CHA_MOD updater is protected. Select the items you want to archive.";
                }
                else
                {
                    foreach (string name in packs.OrderBy(value => value, StringComparer.OrdinalIgnoreCase))
                    {
                        foreach (string list in UsbCleanup.CleanupLists(Path.Combine(drive, name), true))
                        {
                            var pack = new Pack(Path.Combine(drive, name), list);
                            bool hidden = UsbCleanup.IsHidden(pack, list), pending = UsbCleanup.HasCleanup(pack, list),
                                archived = UsbCleanup.IsArchived(pack, list);
                            var row = new ListViewItem(new[] { UsbCleanup.Title(pack, list), name,
                                archived ? "Archived leftovers" : pending ? "Cleanup pending" : hidden ? "Hidden" : "Visible" });
                            row.Tag = new Item { Name = list, Pack = pack, Hidden = hidden, CleanupPending = pending, Archived = archived };
                            rows.Items.Add(row);
                        }
                    }
                    status.Text = "Hide a list to keep all its files, or preview which files the archive can reclaim.";
                }
            }
            finally { rows.EndUpdate(); UpdateActions(); }
        }

        Item[] Selection()
        {
            return rows.SelectedItems.Cast<ListViewItem>().Select(row => (Item)row.Tag).ToArray();
        }

        void UpdateActions()
        {
            var selection = Selection();
            Item first = selection.FirstOrDefault();
            visibility.Visible = view.SelectedIndex == 1;
            visibility.Text = first != null && first.Hidden ? "Restore hidden list" : "Hide list";
            visibility.Enabled = !busy && first != null && !first.CleanupPending;
            archive.Enabled = !busy && first != null && !first.CleanupPending;
            permanent.Enabled = !busy && first != null && (!first.CleanupPending || first.Archived);
            changeArchive.Enabled = !busy;
        }

        void ChangeVisibility()
        {
            var first = Selection().First();
            string question = first.Hidden ? "Show this list again on the CHA?" : "Hide this list on the CHA and keep all its files?";
            if (MessageBox.Show(this, question, Text, MessageBoxButtons.OKCancel,
                MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.OK) return;
            VerifyStick();
            UsbCleanup.SetHidden(first.Pack, first.Name, !first.Hidden);
            Changed = true;
            Reload();
        }

        async void RemoveSelection(bool delete)
        {
            var items = Selection();
            if (busy || items.Length == 0) return;
            Item first = items[0];
            try
            {
                VerifyStick();
                var plan = first.Pack == null ? cleanup.TopLevelPlan(items.Select(item => item.Name)) :
                    UsbCleanup.ListPlan(first.Pack, first.Name, delete);
                if (!plan.HasItems) throw new IOException("No files can be safely removed. You can still hide an active list.");
                string target = delete ? null : ArchiveDestination();
                if ((!delete && target == null) || !ConfirmPlan(plan, first.Pack != null, target, delete)) return;
                busy = true;
                view.Enabled = rows.Enabled = false;
                UpdateActions();
                status.Text = delete ? "Deleting the selected files. Keep the USB connected." :
                    "Copying and verifying the archive. Keep the USB connected.";
                Changed = true;
                if (delete)
                {
                    await Task.Run(() => plan.DeletePermanently(VerifyStick));
                    Reload();
                    MessageBox.Show(this, "Selected files permanently deleted.", Text, MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return;
                }
                Action prepareRemoval = () =>
                {
                    VerifyStick();
                    if (first.Pack != null) UsbCleanup.MarkArchived(first.Pack, first.Name);
                };
                string saved = await Task.Run(() => plan.Archive(target, prepareRemoval));
                Reload();
                MessageBox.Show(this, "Archive saved and verified.\n\n" + saved, Text, MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            catch (Exception error)
            {
                ShowError(error);
                if (busy) Try(Reload);
            }
            finally
            {
                busy = false;
                view.Enabled = rows.Enabled = true;
                UpdateActions();
            }
        }

        bool ConfirmPlan(UsbCleanup.Plan plan, bool list, string target, bool delete)
        {
            using (var preview = new Form { Text = delete ? "Review permanent deletion" : "Review USB archive", StartPosition = FormStartPosition.CenterParent,
                Size = new Size(700, 480), MinimumSize = new Size(460, 315), Font = Font, ShowInTaskbar = false })
            {
                var layout = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(14), ColumnCount = 1, RowCount = 4 };
                layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 60));
                layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 35));
                layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
                layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
                layout.Controls.Add(new Label { Dock = DockStyle.Fill, Text = delete ?
                    (list ? "The listed files will be permanently removed, including ROMs, BIOS files and any saves in this list’s ROM folder. Shared pack files stay on USB." :
                        "The listed USB files and folders will be permanently removed.") : list ?
                    "The list will disappear from the CHA picker. These files will be verified in a folder on your PC before removal. Shared media, BIOS files and saves stay on the USB." :
                    "These files and folders will be verified in a folder on your PC before removal from the USB. Review any game packs you selected." }, 0, 0);
                var destination = new TextBox { Dock = DockStyle.Fill, ReadOnly = true,
                    Text = delete ? "No archive will be created" : "Archive to  " + target };
                layout.Controls.Add(destination, 0, 1);
                var paths = new TextBox { Dock = DockStyle.Fill, ReadOnly = true, Multiline = true,
                    ScrollBars = ScrollBars.Both, WordWrap = false, Lines = plan.Items };
                layout.Controls.Add(paths, 0, 2);
                var actions = new FlowLayoutPanel { Dock = DockStyle.Fill };
                var next = new Button { Text = delete ? "Delete permanently" : "Archive", AutoSize = true, DialogResult = DialogResult.OK };
                var cancel = new Button { Text = "Cancel", AutoSize = true, DialogResult = DialogResult.Cancel };
                actions.Controls.Add(next); actions.Controls.Add(cancel);
                layout.Controls.Add(actions, 0, 3);
                preview.Controls.Add(layout);
                preview.CancelButton = cancel;
                preview.Shown += (s, e) => cancel.Select();
                return preview.ShowDialog(this) == DialogResult.OK;
            }
        }
    }
}
