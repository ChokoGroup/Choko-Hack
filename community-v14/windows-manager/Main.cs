using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace ChaManager
{
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            if (args.Length >= 2 && args[0] == "--self-test") return SelfTest.Run(args[1], args.Length == 3 ? args[2] : null);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainWindow(args.Length > 0 ? args[0] : null));
            return 0;
        }
    }

    sealed class MainWindow : Form
    {
        readonly Color background = Color.FromArgb(243, 247, 250), ink = Color.FromArgb(23, 43, 62),
            accent = Color.FromArgb(15, 112, 105), border = Color.FromArgb(213, 224, 233);
        readonly ComboBox list = new ComboBox(), defaultCore = new ComboBox();
        readonly DataGridView grid = new DataGridView();
        readonly Label location = new Label(), count = new Label(), status = new Label(), previewTitle = new Label();
        readonly PictureBox preview = new PictureBox();
        readonly TextBox filter = new TextBox();
        readonly Button save, export, add, delete, media, fetchMedia, core, options, undoFilter;
        readonly Button newList, duplicateList, renameList, manageInstalledCores;
        readonly Button playMusic, playAlternate;
        readonly Label mediaHint;
        readonly MusicPreview musicPreview = new MusicPreview();
        readonly MediaFetch mediaFetcher = new MediaFetch();
        Game previewGame;
        string root;
        Pack pack;
        ConnectedCha connected;
        bool loading, dirty;

        public MainWindow(string initialRoot)
        {
            Text = "CHA Game List Manager · Beta";
            MinimumSize = new Size(920, 590);
            Size = new Size(1370, 810);
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Dpi;
            BackColor = background;
            ForeColor = ink;
            Font = new Font("Segoe UI", 10);
            var layout = new TableLayoutPanel { Dock = DockStyle.Fill, RowCount = 6, ColumnCount = 1, Padding = new Padding(22, 16, 22, 12) };
            foreach (int h in new[] { 68, 52, 50, 46 }) layout.RowStyles.Add(new RowStyle(SizeType.Absolute, h));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 30));
            Controls.Add(layout);

            var heading = new Panel { Dock = DockStyle.Fill };
            var title = new Label { Text = "CHA Game List Manager", Font = new Font("Segoe UI Semibold", 24), AutoSize = true, Location = new Point(0, 0) };
            location.Text = "Open a Choko USB pack or create one on this computer.";
            location.Location = new Point(2, 43);
            location.AutoEllipsis = true;
            location.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
            location.Width = 1000;
            heading.Controls.Add(title);
            heading.Controls.Add(location);
            layout.Controls.Add(heading, 0, 0);

            var commands = Bar();
            commands.Controls.Add(Action("Open pack", OpenFolder, true));
            commands.Controls.Add(Action("Open connected CHA", OpenConnected));
            manageInstalledCores = Action("Manage installed cores", ManageInstalledCores);
            commands.Controls.Add(manageInstalledCores);
            commands.Controls.Add(Action("New pack", NewFolder));
            newList = Action("New list", NewList);
            duplicateList = Action("Duplicate list", Duplicate);
            commands.Controls.Add(newList);
            commands.Controls.Add(duplicateList);
            save = Action("Save", SaveCurrent, true);
            export = Action("Export to USB", Export);
            commands.Controls.Add(save);
            commands.Controls.Add(export);
            commands.Controls.Add(Action("Clean up USB", CleanUsb));
            layout.Controls.Add(commands, 0, 1);

            var selectors = Bar();
            selectors.Controls.Add(Caption("Game list"));
            ConfigureCombo(list, 232, ComboBoxStyle.DropDownList);
            selectors.Controls.Add(list);
            renameList = Action("Rename list", RenameList);
            selectors.Controls.Add(renameList);
            list.FormattingEnabled = true;
            list.Format += (s, e) =>
            {
                string id = e.ListItem as string;
                if (root != null && id != null)
                {
                    var entry = new Pack(root, id);
                    e.Value = UsbCleanup.Title(entry, id);
                }
                else if (connected != null && pack != null && e.ListItem is DeviceList &&
                    ((DeviceList)e.ListItem).Id == connected.CurrentId) e.Value = pack.DisplayTitle;
            };
            selectors.Controls.Add(Caption("List default core"));
            ConfigureCombo(defaultCore, 234, ComboBoxStyle.DropDown);
            selectors.Controls.Add(defaultCore);
            selectors.Controls.Add(Caption("Search"));
            filter.Width = 172;
            filter.Margin = new Padding(6, 6, 3, 0);
            selectors.Controls.Add(filter);
            undoFilter = Action("Clear", () => filter.Text = "");
            selectors.Controls.Add(undoFilter);
            layout.Controls.Add(selectors, 0, 2);

            var editing = Bar();
            add = Action("Add ROMs / BIOS", AddRoms);
            delete = Action("Remove rows", DeleteRows);
            media = Action("Edit game", EditSelectedGame);
            fetchMedia = Action("Fetch missing media", FetchMissingMedia);
            core = Action("Add USB core", AddCore);
            options = Action("Core options", SetOptions);
            foreach (Button command in new[] { add, delete, media, fetchMedia, core, options, Action("Validate", ValidatePack) })
                editing.Controls.Add(command);
            count.AutoSize = true; count.Margin = new Padding(16, 9, 0, 0);
            editing.Controls.Add(count);
            layout.Controls.Add(editing, 0, 3);

            var content = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 1, Margin = new Padding(0) };
            content.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            content.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 228));
            ConfigureGrid();
            content.Controls.Add(grid, 0, 0);
            var inspect = new FlowLayoutPanel { Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false, Padding = new Padding(12), BackColor = Color.White, Margin = new Padding(9, 0, 0, 0) };
            previewTitle.Text = "Artwork preview";
            previewTitle.Width = 198; previewTitle.Height = 38; previewTitle.AutoEllipsis = true;
            previewTitle.Font = new Font("Segoe UI Semibold", 11);
            preview.Size = new Size(192, 110); preview.SizeMode = PictureBoxSizeMode.Zoom; preview.BackColor = background;
            inspect.Controls.Add(previewTitle);
            inspect.Controls.Add(preview);
            mediaHint = new Label { Text = "Select a game to preview its artwork and music.", Width = 194, Height = 62, ForeColor = Color.FromArgb(71, 95, 111), Padding = new Padding(0, 8, 0, 0) };
            inspect.Controls.Add(mediaHint);
            playMusic = Action("Play main music", () => PreviewMusic("music"));
            playAlternate = Action("Play alternate music", () => PreviewMusic("alternate"));
            playMusic.Enabled = playAlternate.Enabled = false;
            inspect.Controls.Add(playMusic);
            inspect.Controls.Add(playAlternate);
            inspect.Controls.Add(Action("Stop music", () => musicPreview.Stop()));
            content.Controls.Add(inspect, 1, 0);
            layout.Controls.Add(content, 0, 4);

            status.Text = "Ready";
            status.Dock = DockStyle.Fill;
            status.TextAlign = ContentAlignment.MiddleLeft;
            status.AutoEllipsis = true;
            layout.Controls.Add(status, 0, 5);
            list.SelectedIndexChanged += (s, e) => OnListChanged();
            defaultCore.TextChanged += (s, e) => { if (!loading && pack != null) MarkDirty(); };
            filter.TextChanged += (s, e) => FilterRows();
            grid.CellValueChanged += (s, e) => { if (!loading && e.RowIndex >= 0) { MarkDirty(); RefreshPreview(); } };
            grid.Sorted += (s, e) => { if (!loading) MarkDirty(); };
            grid.SelectionChanged += (s, e) => RefreshPreview();
            grid.CellMouseDoubleClick += (s, e) =>
            {
                if (e.Button == MouseButtons.Left && e.RowIndex >= 0)
                    Safe(() => EditGame(grid.Rows[e.RowIndex]));
            };
            grid.CurrentCellDirtyStateChanged += (s, e) => { if (grid.IsCurrentCellDirty) grid.CommitEdit(DataGridViewDataErrorContexts.Commit); };
            grid.DataError += (s, e) => { status.Text = "Choose a listed value or enter it through the appropriate editor."; e.ThrowException = false; };
            grid.CellMouseDown += (s, e) =>
            {
                if (e.Button != MouseButtons.Right) return;
                if (e.RowIndex == -1) ColumnsMenu().Show(Cursor.Position);
                else if (e.ColumnIndex >= 2 && !grid.Columns[e.ColumnIndex].ReadOnly)
                    GameCellMenu(e.RowIndex, e.ColumnIndex).Show(Cursor.Position);
            };
            FormClosing += (s, e) => { if (!ConfirmLeave()) e.Cancel = true; };
            FormClosed += (s, e) => { musicPreview.Dispose(); mediaFetcher.Dispose(); if (connected != null) connected.Dispose(); };
            UpdateButtons();
            if (!String.IsNullOrEmpty(initialRoot) && Directory.Exists(initialRoot)) Shown += (s, e) => Safe(() => OpenRoot(initialRoot, false));
        }

        FlowLayoutPanel Bar() { return new FlowLayoutPanel { Dock = DockStyle.Fill, Margin = new Padding(0), WrapContents = false, AutoScroll = true }; }
        Label Caption(string text) { return new Label { Text = text, AutoSize = true, Margin = new Padding(12, 9, 2, 0) }; }
        Button Action(string text, Action action, bool primary = false)
        {
            var button = new Button { Text = text, AutoSize = true, Height = 34, Padding = new Padding(10, 0, 10, 0), Margin = new Padding(0, 3, 8, 3), FlatStyle = FlatStyle.Flat,
                BackColor = primary ? accent : Color.White, ForeColor = primary ? Color.White : ink, Cursor = Cursors.Hand };
            button.FlatAppearance.BorderColor = primary ? accent : border;
            button.Click += (s, e) => Safe(action);
            return button;
        }
        static void ConfigureCombo(ComboBox combo, int width, ComboBoxStyle style)
        { combo.Width = width; combo.DropDownStyle = style; combo.Margin = new Padding(6, 5, 6, 0); }

        void ConfigureGrid()
        {
            grid.Dock = DockStyle.Fill; grid.Margin = new Padding(0); grid.BackgroundColor = Color.White;
            grid.BorderStyle = BorderStyle.FixedSingle; grid.GridColor = border; grid.EnableHeadersVisualStyles = false;
            grid.ColumnHeadersDefaultCellStyle.BackColor = Color.FromArgb(228, 237, 242);
            grid.ColumnHeadersDefaultCellStyle.ForeColor = ink; grid.ColumnHeadersHeight = 37;
            grid.DefaultCellStyle.SelectionBackColor = Color.FromArgb(198, 234, 226);
            grid.DefaultCellStyle.SelectionForeColor = ink; grid.AlternatingRowsDefaultCellStyle.BackColor = Color.FromArgb(248, 251, 253);
            grid.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
            grid.RowHeadersWidth = 30; grid.RowTemplate.Height = 31;
            grid.AllowUserToAddRows = false; grid.AllowUserToDeleteRows = false; grid.AllowUserToResizeRows = false;
            grid.AllowUserToOrderColumns = true; grid.EditMode = DataGridViewEditMode.EditOnKeystrokeOrF2;
            AddColumn("Title", 237, null); AddColumn("ROM key", 127, null); AddColumn("Year", 65, null);
            AddColumn("System badge", 130, Pack.Badges); AddColumn("Genre", 134, Pack.Genres);
            AddColumn("Core", 174, new[] { "", "factory" }); AddColumn("Profile", 71, new[] { "A", "B", "C", "D", "E" });
            AddColumn("Artwork", 136, null); AddColumn("Music", 136, null);
            AddColumn("Native system", 105, new[] { "0", "1", "2", "3" }); AddColumn("Native genre", 110, new[] { "B", "F", "P", "R", "S", "Z" });
            AddColumn("Flags", 64, null);
            for (int i = 9; i <= 11; i++) grid.Columns[i].Visible = false;
        }
        void AddColumn(string text, int width, string[] choices)
        {
            DataGridViewColumn col;
            if (choices == null) col = new DataGridViewTextBoxColumn();
            else
            {
                var dropdown = new DataGridViewComboBoxColumn { FlatStyle = FlatStyle.Flat, DisplayStyle = DataGridViewComboBoxDisplayStyle.DropDownButton, DisplayStyleForCurrentCellOnly = true };
                dropdown.Items.AddRange(choices.Cast<object>().ToArray());
                col = dropdown;
            }
            col.HeaderText = text; col.Width = width; col.SortMode = DataGridViewColumnSortMode.Automatic;
            grid.Columns.Add(col);
        }
        ContextMenuStrip ColumnsMenu()
        {
            var menu = new ContextMenuStrip();
            foreach (DataGridViewColumn col in grid.Columns)
            {
                if (col.Index < 2) continue;
                var item = new ToolStripMenuItem(col.HeaderText) { Checked = col.Visible };
                DataGridViewColumn target = col;
                item.Click += (s, e) => target.Visible = !target.Visible;
                menu.Items.Add(item);
            }
            return menu;
        }
        ContextMenuStrip GameCellMenu(int rowIndex, int column)
        {
            var menu = new ContextMenuStrip();
            var clicked = grid.Rows[rowIndex];
            var rows = clicked.Selected ? grid.SelectedRows.Cast<DataGridViewRow>().ToArray() : new[] { clicked };
            var edit = new ToolStripMenuItem(rows.Length == 1 ? "Edit value…" : "Apply to selected games…");
            edit.Click += (s, e) => Safe(() =>
            {
                string name = grid.Columns[column].HeaderText;
                string value = Input("Edit " + name, name, Cell(clicked, column));
                if (value == null) return;
                foreach (var row in rows)
                {
                    var cell = row.Cells[column];
                    var combo = cell as DataGridViewComboBoxCell;
                    if (combo != null && !combo.Items.Contains(value.Trim())) combo.Items.Add(value.Trim());
                    cell.Value = value.Trim();
                }
            });
            menu.Items.Add(edit);
            return menu;
        }
        void UpdateButtons()
        {
            foreach (var button in new[] { save, export, add, delete, media, core, options, undoFilter }) button.Enabled = pack != null;
            bool device = connected != null;
            bool finished = device && (connected.Saved || !connected.CanSave);
            fetchMedia.Enabled = pack != null && !finished;
            foreach (var button in new[] { export, core, duplicateList })
                button.Enabled = pack != null && !device;
            newList.Enabled = !device;
            manageInstalledCores.Enabled = pack != null && !finished;
            manageInstalledCores.Text = device ? "Manage installed cores" : "Rename USB core";
            renameList.Enabled = pack != null && !finished;
            save.Text = device ? "Save to CHA" : "Save";
            list.Enabled = !device || !connected.Saved;
            grid.ReadOnly = finished;
            if (finished) save.Enabled = delete.Enabled = options.Enabled = add.Enabled = media.Enabled = false;
            foreach (int column in new[] { 7, 8 }) grid.Columns[column].ReadOnly = device;
            foreach (DataGridViewRow row in grid.Rows)
                row.Cells[1].ReadOnly = finished || (device && !((Game)row.Tag).NewDeviceRom);
            defaultCore.Enabled = pack != null && !finished;
            count.Text = pack == null ? "" : String.Format("{0} games{1}", grid.Rows.Count, dirty ? " · Unsaved" : "");
        }
        void MarkDirty() { if (pack == null) return; dirty = true; UpdateButtons(); }
        void Safe(Action action)
        {
            try { action(); }
            catch (Exception error) { MessageBox.Show(this, error.Message, "CHA Game List Manager", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
        }
        string BrowseFolder(string purpose)
        {
            return FolderPicker.Show(this, purpose);
        }
        void OpenFolder()
        {
            if (!ConfirmLeave()) return;
            string selected = BrowseFolder("Select the pack containing roms, assets and usb_exec.sh.");
            if (selected != null) OpenRoot(selected, false);
        }
        void CleanUsb()
        {
            string selected = BrowseFolder("Choose the USB stick or a folder on it.");
            if (selected == null) return;
            string drive = Path.GetPathRoot(Path.GetFullPath(selected));
            if (new DriveInfo(drive).DriveType != DriveType.Removable)
                throw new IOException("Choose a USB stick that Windows identifies as a removable drive.");
            bool editingThisDrive = connected == null && root != null &&
                String.Equals(Path.GetPathRoot(root), drive, StringComparison.OrdinalIgnoreCase);
            if (editingThisDrive && !ConfirmLeave()) return;

            using (var dialog = new UsbCleanupDialog(drive))
            {
                dialog.ShowDialog(this);
                if (!dialog.Changed || !editingThisDrive) return;
            }
            if (Pack.Lists(root).Length != 0)
            {
                OpenRoot(root, false);
                return;
            }
            loading = true;
            try
            {
                root = null; pack = null; dirty = false;
                list.Items.Clear();
                defaultCore.Items.Clear();
                defaultCore.Text = "";
                grid.Rows.Clear();
                count.Text = "";
                location.Text = "Open a Choko USB pack or create one on this computer.";
                status.Text = "USB cleanup complete.";
            }
            finally { loading = false; }
            UpdateButtons();
            RefreshPreview();
        }
        sealed class DeviceList
        {
            public readonly string Id, Title;
            public DeviceList(string id, string title) { Id = id; Title = title; }
            public override string ToString() { return Title; }
        }
        void CloseConnected()
        {
            if (connected == null) return;
            connected.Dispose();
            connected = null;
        }
        async void OpenConnected()
        {
            if (!ConfirmLeave()) return;
            string folder = AppDomain.CurrentDomain.BaseDirectory;
            string locationFile = Path.Combine(folder, "cha-device-release.txt");
            string installer = File.Exists(locationFile) ? File.ReadAllText(locationFile).Trim() : null;
            if (String.IsNullOrEmpty(installer) || !File.Exists(installer))
            {
                string[] paths = PickFiles("Choose the full CHA Community Update installer ZIP", "Choko installer ZIP|*.zip");
                if (paths.Length == 0) return;
                installer = paths[0];
            }
            status.Text = "Opening the CHA recovery workspace over USB…";
            Enabled = false;
            ConnectedCha pending = null;
            try
            {
                pending = new ConnectedCha(installer);
                await Task.Run(() => pending.Connect());
                string id = pending.Lists.ContainsKey("main") ? "main" : pending.Lists.Keys.First();
                Pack next = await Task.Run(() => pending.Load(id));
                CloseConnected();
                connected = pending;
                pending = null;
                root = next.Root;
                SetPack(next);
                RefreshLists(id);
            }
            catch (Exception error)
            {
                status.Text = "Could not open the connected CHA.";
                MessageBox.Show(this, error.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
            finally
            {
                if (pending != null) pending.Dispose();
                Enabled = true;
            }
        }
        async void LoadConnectedList(string id)
        {
            string previous = connected.CurrentId;
            if (id == previous) return;
            if (!ConfirmLeave()) { RefreshLists(previous); return; }
            status.Text = "Reading list from the CHA…";
            Enabled = false;
            try
            {
                Pack next = await Task.Run(() => connected.Load(id));
                root = next.Root;
                SetPack(next);
            }
            catch (Exception error)
            {
                RefreshLists(previous);
                status.Text = "Could not read the selected list.";
                MessageBox.Show(this, error.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
            finally { Enabled = true; }
        }
        void SaveCurrent()
        {
            if (connected == null) SavePack();
            else SaveConnected();
        }
        async void SaveConnected()
        {
            PullRows();
            if (!dirty) { status.Text = "There are no unsaved changes."; return; }
            IList<string> errors = pack.Validate();
            if (errors.Count != 0)
            {
                MessageBox.Show(this, String.Join(Environment.NewLine, errors.Take(20)), Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            string title = connected.Lists[connected.CurrentId];
            string message = "Save list edits to " + title + "? A backup of the existing catalogue will be kept on the CHA.";
            if (!connected.Live) message += Environment.NewLine + Environment.NewLine +
                "This connection uses the original recovery mode. Re-enter FEL and connect USB EXT before choosing OK.";
            if (MessageBox.Show(this, message, "Save to CHA", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
            status.Text = "Checking the device and saving its catalogue…";
            Enabled = false;
            try
            {
                string backup = await Task.Run(() => connected.Save(pack));
                dirty = false;
                RefreshConnectedList();
                status.Text = "Saved and unmounted. Backup: " + backup;
                MessageBox.Show(this, "Saved and verified. " + (connected.Live ? "You can make more edits or disconnect USB EXT." :
                    "You can now disconnect USB EXT and boot the CHA normally.")
                    + Environment.NewLine + Environment.NewLine + "Windows backup: " + connected.LocalBackup, Text);
            }
            catch (Exception error)
            {
                status.Text = "The CHA save did not complete.";
                MessageBox.Show(this, error.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
            finally { Enabled = true; }
        }

        async void ManageInstalledCores()
        {
            if (connected == null)
            {
                try { RenameUsbCore(); }
                catch (Exception error) { MessageBox.Show(this, error.Message, Text); }
                return;
            }
            if (connected == null || connected.Saved || !connected.CanSave) return;
            if (dirty) { MessageBox.Show(this, "Save or discard your list edits before changing a core.", Text); return; }
            var removal = connected.RemovableCores.ToDictionary(core => core.Name, StringComparer.Ordinal);
            var renaming = connected.RenamableCores.ToDictionary(core => core.Name, StringComparer.Ordinal);
            var cores = removal.Keys.Union(renaming.Keys, StringComparer.Ordinal).OrderBy(name => name, StringComparer.OrdinalIgnoreCase).ToArray();
            if (cores.Length == 0)
            {
                MessageBox.Show(this, "No installed cores are available to rename or remove.", Text);
                return;
            }
            InstalledCore selected;
            string replacement = null;
            using (var dialog = new Form { Text = "Manage installed cores", Font = Font, ShowInTaskbar = false,
                StartPosition = FormStartPosition.CenterParent, Size = new Size(700, 470), MinimumSize = new Size(550, 380) })
            {
                var layout = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(14), ColumnCount = 1, RowCount = 4 };
                layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 42));
                layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 43));
                layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
                layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 42));
                dialog.Controls.Add(layout);
                layout.Controls.Add(new Label { Text = "Choose an installed core to review its assignments.", Dock = DockStyle.Fill }, 0, 0);
                var chooser = new ComboBox { Dock = DockStyle.Top, DropDownStyle = ComboBoxStyle.DropDownList };
                chooser.Items.AddRange(cores);
                layout.Controls.Add(chooser, 0, 1);
                var details = new TextBox { Dock = DockStyle.Fill, Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Vertical };
                layout.Controls.Add(details, 0, 2);
                var actions = new FlowLayoutPanel { Dock = DockStyle.Fill, WrapContents = false };
                var remove = new Button { Text = "Review removal…", AutoSize = true, DialogResult = DialogResult.OK };
                var rename = new Button { Text = "Rename core…", AutoSize = true, DialogResult = DialogResult.Yes };
                var cancel = new Button { Text = "Cancel", AutoSize = true, DialogResult = DialogResult.Cancel };
                actions.Controls.Add(rename); actions.Controls.Add(remove); actions.Controls.Add(cancel);
                layout.Controls.Add(actions, 0, 3);
                dialog.CancelButton = cancel;
                chooser.SelectedIndexChanged += (s, e) =>
                {
                    string name = (string)chooser.SelectedItem;
                    InstalledCore entry, renameEntry;
                    removal.TryGetValue(name, out entry);
                    renaming.TryGetValue(name, out renameEntry);
                    var item = renameEntry ?? entry;
                    details.Text = item.Summary(renameEntry != null) +
                        (item.Blocked ? "\r\n\r\nResolve the manual dependencies before changing this core." : "");
                    remove.Visible = entry != null;
                    remove.Enabled = entry != null && !entry.Blocked;
                    rename.Visible = renameEntry != null;
                    rename.Enabled = renameEntry != null && !renameEntry.Blocked;
                };
                chooser.SelectedIndex = 0;
                DialogResult action = dialog.ShowDialog(this);
                if (action != DialogResult.OK && action != DialogResult.Yes) return;
                string selectedName = (string)chooser.SelectedItem;
                if (action == DialogResult.Yes)
                {
                    selected = renaming[selectedName];
                    replacement = Input("Rename core", "New core filename", selectedName);
                    if (replacement == null) return;
                    if (!replacement.EndsWith(".so", StringComparison.Ordinal)) replacement += ".so";
                    if (replacement == selectedName) return;
                    if (!Pack.ValidCoreName(replacement) || replacement.StartsWith(".") ||
                        cores.Any(name => String.Equals(name, replacement, StringComparison.OrdinalIgnoreCase)))
                    {
                        MessageBox.Show(this, "Choose a valid filename that no installed core is using.", Text);
                        return;
                    }
                }
                else selected = removal[selectedName];
            }
            if (selected.Blocked) return;
            string warning = selected.HasAssignments
                ? "\r\nThe listed assignments will fall back to their configured defaults. Some games may stop launching.\r\n"
                : "";
            bool renameCore = replacement != null;
            string message = renameCore
                ? "Rename " + selected.Name + " to " + replacement + "? The listed internal assignments will use the new filename. Any USB lists that reference this CHA core need to be updated separately."
                : "Remove " + selected.Name + " from internal storage? To use this core again, you’ll need to reinstall it."
                    + "\r\n" + warning + "\r\n" + selected.Summary();
            if (!connected.Live) message += "\r\n\r\nRe-enter FEL and reconnect USB EXT before choosing OK.";
            if (MessageBox.Show(this, message, renameCore ? "Rename installed core" : "Remove installed core", MessageBoxButtons.OKCancel,
                MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.OK) return;
            status.Text = "Checking installed core and dependencies…";
            Enabled = false;
            try
            {
                await Task.Run(() => connected.ChangeCore(selected, replacement));
                RefreshConnectedList();
                string success = renameCore ? "Core and assignments renamed and verified." : "Core removed and verified.";
                status.Text = success;
                MessageBox.Show(this, success + (connected.Live ? " You can make more edits or disconnect USB EXT." :
                    " You can disconnect USB EXT and boot normally."), Text);
            }
            catch (Exception error)
            {
                status.Text = "The core change did not return a verified result.";
                MessageBox.Show(this, error.Message, Text, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
            finally { Enabled = true; }
        }
        void RefreshConnectedList()
        {
            if (connected.Live)
            {
                string id = connected.CurrentId;
                SetPack(connected.Load(id));
                RefreshLists(id);
            }
            UpdateButtons();
        }
        void RenameUsbCore()
        {
            if (pack == null) return;
            if (dirty) { MessageBox.Show(this, "Save or discard your list edits before renaming a core.", Text); return; }
            var cores = pack.Cores().Select(core => core.Substring(4)).ToArray();
            if (cores.Length == 0) { MessageBox.Show(this, "This pack has no USB cores to rename.", Text); return; }
            string source;
            using (var dialog = new Form { Text = "Rename USB core", Font = Font, ShowInTaskbar = false,
                StartPosition = FormStartPosition.CenterParent, ClientSize = new Size(485, 133),
                FormBorderStyle = FormBorderStyle.FixedDialog, MinimizeBox = false, MaximizeBox = false })
            {
                dialog.Controls.Add(new Label { Text = "Choose a core from the open pack.", AutoSize = true, Location = new Point(12, 12) });
                var chooser = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Location = new Point(12, 44), Width = 460 };
                chooser.Items.AddRange(cores);
                chooser.SelectedIndex = 0;
                dialog.Controls.Add(chooser);
                var next = new Button { Text = "Continue", DialogResult = DialogResult.OK, AutoSize = true, Location = new Point(275, 86) };
                var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel, AutoSize = true, Location = new Point(377, 86) };
                dialog.Controls.Add(next); dialog.Controls.Add(cancel);
                dialog.CancelButton = cancel;
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                source = (string)chooser.SelectedItem;
            }
            string replacement = Input("Rename core", "New core filename", source);
            if (replacement == null || replacement == source) return;
            if (!replacement.EndsWith(".so", StringComparison.Ordinal)) replacement += ".so";
            if (MessageBox.Show(this, "Rename " + source + " to " + replacement + " and update its references in this USB pack?",
                "Rename USB core", MessageBoxButtons.OKCancel, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.OK) return;
            pack.RenameUsbCore(source, replacement);
            SetPack(Pack.Open(root, pack.Name));
            RefreshLists(pack.Name);
            status.Text = "Renamed USB core and updated its assignments.";
        }
        void NewFolder()
        {
            if (!ConfirmLeave()) return;
            string selected = BrowseFolder("Choose a parent folder or the root of a USB drive for the new pack.");
            if (selected == null) return;
            string folder = Input("New pack", "Pack folder name", "CHA Choko Games Lists");
            if (folder == null) return;
            string name = Input("New pack", "First game list name", "My Collection");
            if (name == null) return;
            string target = Path.Combine(selected, Pack.ValidList(folder));
            if (Directory.Exists(target) && Directory.GetFileSystemEntries(target).Length > 0)
                throw new IOException("That pack folder already contains files. Use Open pack to edit it.");
            CloseConnected();
            root = target;
            SetPack(new Pack(root, name));
            RefreshLists(name);
            MarkDirty();
        }
        internal void OpenRoot(string selected, bool empty)
        {
            if (!empty && !Directory.Exists(Path.Combine(selected, "roms")))
            {
                string[] packs = Directory.GetDirectories(selected).Where(p => Directory.Exists(Path.Combine(p, "roms"))).ToArray();
                if (packs.Length == 1) selected = packs[0];
                else throw new IOException("Choose the pack folder containing roms. Choose New pack if you need to create one.");
            }
            string[] names = Pack.Lists(selected);
            if (names.Length == 0) throw new InvalidDataException("That pack has no game folders under roms.");
            var next = Pack.Open(selected, names[0]);
            CloseConnected();
            root = next.Root;
            SetPack(next);
            RefreshLists(next.Name);
        }
        void RefreshLists(string select)
        {
            loading = true;
            try
            {
                list.Items.Clear();
                if (connected != null)
                {
                    foreach (var entry in connected.Lists.OrderBy(e => e.Key == "main" ? 0 : 1).ThenBy(e => e.Value))
                        list.Items.Add(new DeviceList(entry.Key, entry.Value));
                    list.SelectedItem = list.Items.Cast<DeviceList>().FirstOrDefault(entry => entry.Id == select);
                    return;
                }
                if (root != null) foreach (string name in Pack.Lists(root)) list.Items.Add(name);
                if (select != null && !list.Items.Contains(select)) list.Items.Add(select);
                list.SelectedItem = select;
            }
            finally { loading = false; }
        }
        void OnListChanged()
        {
            if (connected != null)
            {
                if (!loading && list.SelectedItem is DeviceList)
                    LoadConnectedList(((DeviceList)list.SelectedItem).Id);
                return;
            }
            string selected = list.SelectedItem as string;
            if (loading || selected == null || (pack != null && selected == pack.Name)) return;
            string previous = pack == null ? null : pack.Name;
            try { if (ConfirmLeave()) SetPack(Pack.Open(root, selected)); else RefreshLists(previous); }
            catch (Exception error) { RefreshLists(previous); Safe(() => { throw error; }); }
        }
        void NewList()
        {
            if (root == null) { NewFolder(); return; }
            if (!ConfirmLeave()) return;
            string name = Input("New list", "List name", "New Collection");
            if (name == null) return;
            name = Pack.ValidList(name);
            if (Pack.Lists(root).Contains(name, StringComparer.OrdinalIgnoreCase)) throw new IOException("That list already exists.");
            SetPack(new Pack(root, name));
            RefreshLists(name);
            MarkDirty();
        }
        void Duplicate()
        {
            if (pack == null) return;
            string name = Input("Duplicate list", "Name for the copy", pack.Name.Length < 47 ? pack.Name + " Copy" : "Collection Copy");
            if (name == null) return;
            PullRows(); SetPack(pack.Export(root, Pack.ValidList(name))); RefreshLists(name);
            status.Text = "List duplicated.";
        }
        void RenameList()
        {
            if (pack == null) return;
            string title = Input("Rename list", "Display name", pack.DisplayTitle);
            if (title == null) return;
            title = Pack.ValidTitle(title.Trim());
            if (title == pack.DisplayTitle) return;
            if (connected == null)
            {
                UsbCleanup.RenameList(pack, title);
                pack.DisplayTitle = title;
                RefreshLists(pack.Name);
                status.Text = "Renamed list to " + title + ".";
            }
            else
            {
                pack.DisplayTitle = title;
                MarkDirty();
                RefreshLists(connected.CurrentId);
                location.Text = "Connected CHA · " + title;
                status.Text = "Choose Save to CHA to apply the new list name.";
            }
        }
        string Input(string title, string prompt, string value, bool multiline = false)
        {
            using (var dialog = new Form { Text = title, StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog,
                MinimizeBox = false, MaximizeBox = false, ClientSize = new Size(480, multiline ? 270 : 122), Font = Font })
            {
                var label = new Label { Text = prompt, AutoSize = true, Location = new Point(15, 12) };
                var input = new TextBox { Text = value, Location = new Point(15, 37), Width = 449, Height = multiline ? 175 : 26,
                    Multiline = multiline, AcceptsReturn = multiline, ScrollBars = multiline ? ScrollBars.Vertical : ScrollBars.None };
                var ok = new Button { Text = "OK", DialogResult = DialogResult.OK, Location = new Point(306, multiline ? 224 : 78) };
                var cancel = new Button { Text = "Cancel", DialogResult = DialogResult.Cancel, Location = new Point(389, multiline ? 224 : 78) };
                dialog.Controls.AddRange(new Control[] { label, input, ok, cancel });
                dialog.AcceptButton = ok; dialog.CancelButton = cancel; dialog.ActiveControl = input;
                return dialog.ShowDialog(this) == DialogResult.OK ? input.Text : null;
            }
        }
        bool ConfirmLeave()
        {
            if (!dirty || pack == null) return true;
            if (connected != null)
                return MessageBox.Show(this, "Discard these unsaved edits? Use Save to CHA first if you want to keep them.",
                    Text, MessageBoxButtons.OKCancel, MessageBoxIcon.Question) == DialogResult.OK;
            var answer = MessageBox.Show(this, "Save the current list before continuing?", Text, MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
            return answer == DialogResult.No || (answer == DialogResult.Yes && SavePack());
        }
        void SetPack(Pack next)
        {
            loading = true;
            try
            {
                pack = next; dirty = false;
                location.Text = connected == null ? next.Root : "Connected CHA · " + connected.Lists[connected.CurrentId];
                grid.Rows.Clear();
                RefreshCores();
                foreach (Game game in next.Games) AddRow(game);
                filter.Text = "";
                status.Text = connected == null ? "Opened " + next.Name :
                    connected.Live ? "Connected. You can save multiple changes during this recovery session." :
                    connected.CanSave ? "Edit the list or use Edit game to replace media. Choose Save to CHA to apply changes." :
                    "Browsing only. Write support could not verify " + String.Join(", ", connected.UnverifiedWriteFiles) + ".";
            }
            finally { loading = false; }
            UpdateButtons(); RefreshPreview();
        }
        void RefreshCores()
        {
            string value = loading ? pack.DefaultCore : defaultCore.Text;
            defaultCore.Items.Clear();
            defaultCore.Items.AddRange((pack.Connected ? new[] { "device", "factory" } : new[] { "choko", "device" })
                .Concat(pack.Cores()).Concat(new[] { value }).Distinct().Cast<object>().ToArray());
            defaultCore.Text = value;
            var coreColumn = (DataGridViewComboBoxColumn)grid.Columns[5];
            coreColumn.Items.Clear();
            coreColumn.Items.AddRange("", "factory");
            foreach (string item in pack.Cores()) if (!coreColumn.Items.Contains(item)) coreColumn.Items.Add(item);
            foreach (DataGridViewRow row in grid.Rows)
            {
                var cell = (DataGridViewComboBoxCell)row.Cells[5];
                foreach (string item in pack.Cores()) if (!cell.Items.Contains(item)) cell.Items.Add(item);
            }
        }
        static string[] GameFields(Game game)
        {
            return new[] { game.Title, game.Key, game.Year, game.Badge, game.Genre, game.Core, game.Profile,
                game.Art, game.Music, game.NativeSystem, game.NativeGenre, game.Flags };
        }
        static void FillCells(DataGridViewRow row, Game game)
        {
            var values = GameFields(game);
            for (int i = 0; i < values.Length; i++)
            {
                var dropdown = row.Cells[i] as DataGridViewComboBoxCell;
                if (dropdown != null && !dropdown.Items.Contains(values[i])) dropdown.Items.Add(values[i]);
                row.Cells[i].Value = values[i];
            }
            row.Tag = game;
        }
        void AddRow(Game game)
        {
            var row = new DataGridViewRow();
            row.CreateCells(grid);
            FillCells(row, game);
            grid.Rows.Add(row);
        }
        string Cell(DataGridViewRow row, int index) { return Convert.ToString(row.Cells[index].Value).Trim(); }
        static void ReadGameFields(Game game, string[] values)
        {
            game.Title = values[0]; game.Key = values[1]; game.Year = values[2];
            game.Badge = values[3]; game.Genre = values[4]; game.Core = values[5];
            game.Profile = values[6]; game.Art = values[7]; game.Music = values[8];
            game.NativeSystem = values[9]; game.NativeGenre = values[10]; game.Flags = Pack.NormalizeFlags(values[11]);
        }
        void PullRows()
        {
            grid.EndEdit();
            var games = new List<Game>();
            foreach (DataGridViewRow row in grid.Rows)
            {
                var game = (Game)row.Tag;
                ReadGameFields(game, Enumerable.Range(0, grid.Columns.Count).Select(i => Cell(row, i)).ToArray());
                games.Add(game);
            }
            pack.Games = games;
            pack.DefaultCore = defaultCore.Text.Trim();
        }
        bool SavePack()
        {
            if (pack == null) return true;
            try
            {
                PullRows(); pack.Save(); dirty = false; RefreshLists(pack.Name);
                status.Text = "Saved " + pack.Name + " to " + pack.Root;
                UpdateButtons();
                return true;
            }
            catch (Exception error) { MessageBox.Show(this, error.Message, "Could not save the list", MessageBoxButtons.OK, MessageBoxIcon.Warning); return false; }
        }
        void Export()
        {
            if (pack == null) return;
            PullRows();
            string folder = BrowseFolder("Choose a destination USB drive or another folder.");
            if (folder == null) return;
            string target = Input("Export to USB", "Pack folder name", "CHA Choko Games Lists");
            if (target == null) return;
            pack.Export(Path.Combine(folder, Pack.ValidList(target)), pack.Name);
            status.Text = "Exported " + pack.Name + " to " + folder + ". Safely eject the USB before unplugging it.";
        }
        void FilterRows()
        {
            string value = filter.Text.Trim();
            grid.EndEdit();
            grid.CurrentCell = null;
            foreach (DataGridViewRow row in grid.Rows)
                row.Visible = value == "" || row.Cells.Cast<DataGridViewCell>().Any(cell => Convert.ToString(cell.Value).IndexOf(value, StringComparison.OrdinalIgnoreCase) >= 0);
            if (pack != null) status.Text = grid.Rows.Cast<DataGridViewRow>().Count(r => r.Visible) + " of " + grid.Rows.Count + " games shown";
        }
        DataGridViewRow Selected() { return grid.SelectedRows.Count == 0 ? null : grid.SelectedRows[0]; }
        void AddRoms()
        {
            var selected = PickFiles("Choose ROM ZIPs or BIOS archives", "ZIP archives|*.zip", true);
            if (selected.Length == 0) return;
            PullRows();
            foreach (string path in selected)
            {
                Game g = Pack.FromArchive(path);
                Game duplicate = pack.Games.FirstOrDefault(x => x.Archive.Equals(g.Key, StringComparison.OrdinalIgnoreCase));
                if (connected != null)
                {
                    StageConnectedRom(g, duplicate, path);
                    continue;
                }
                string target = "roms/" + pack.Name + "/" + g.Key;
                if (pack.Source(target) != null && Pack.Hash(pack.Source(target)) != Pack.Hash(path) &&
                    MessageBox.Show(this, "Replace " + g.Key + " in this list?", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes)
                    continue;
                if (duplicate == null && !Pack.IsSupport(g.Key))
                {
                    if (pack.Source("assets/games/" + g.Art) == null) g.Art = "generic.png";
                    if (pack.Source("assets/sounds/" + g.Music) == null &&
                        pack.Source("assets/sounds/music/set2/" + g.Music) == null) g.Music = "silent.ogg";
                    AddRow(g);
                    pack.Games.Add(g);
                }
                pack.Pending[target] = path;
            }
            MarkDirty(); FilterRows();
        }
        void StageConnectedRom(Game game, Game existing, string path)
        {
            using (var stream = File.OpenRead(path))
            using (var archive = new ZipArchive(stream, ZipArchiveMode.Read))
                if (!archive.Entries.Any(entry => entry.Length > 0))
                    throw new InvalidDataException("The archive is empty: " + game.Key);
            if (game.Key == "neogeo.zip")
            {
                if (MessageBox.Show(this, "Use this Neo Geo BIOS for the selected internal list?", Text,
                    MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes) pack.DeviceBios = path;
                return;
            }
            if (Pack.IsSupport(game.Key))
                throw new InvalidDataException("Import this support archive through Choko's USB library tools: " + game.Key);
            if (existing != null)
            {
                if (MessageBox.Show(this, "Use this ROM version for " + existing.Title + " in this list?", Text,
                    MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes) existing.DeviceRom = path;
                return;
            }
            game.DeviceRom = path;
            game.NewDeviceRom = true;
            game.Art = "generic.png";
            game.Music = "silent.ogg";
            game.Badge = "arcade-classic";
            pack.Games.Add(game);
            AddRow(game);
        }
        string[] PickFiles(string name, string pattern, bool multiple = false)
        {
            using (var dialog = new OpenFileDialog { Title = name, Filter = pattern, Multiselect = multiple, CheckFileExists = true })
                return dialog.ShowDialog(this) == DialogResult.OK ? dialog.FileNames : new string[0];
        }
        void DeleteRows()
        {
            if (grid.SelectedRows.Count == 0) return;
            string where = connected == null ? "the pack" : "the CHA";
            if (MessageBox.Show(this, "Remove the selected entries from this list? Their files will stay on " + where + ".", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
            foreach (var row in grid.SelectedRows.Cast<DataGridViewRow>().ToArray()) grid.Rows.Remove(row);
            MarkDirty();
        }
        void EditSelectedGame()
        {
            var row = Selected();
            if (row != null) EditGame(row);
        }
        void EditGame(DataGridViewRow row)
        {
            if (grid.ReadOnly || pack == null || row.Tag == null) return;
            PullRows();
            var game = (Game)row.Tag;
            var choices = grid.Columns.Cast<DataGridViewColumn>().Select(c =>
                c is DataGridViewComboBoxColumn
                    ? ((DataGridViewComboBoxCell)row.Cells[c.Index]).Items.Cast<object>().Select(Convert.ToString).ToArray()
                    : null).ToArray();
            musicPreview.Stop();
            using (var editor = new GameEditor(GameFields(game), choices, pack.Connected, row.Cells[1].ReadOnly,
                OptionsText(game), (values, kind) => MediaPath(game, kind, values[1], values[7], values[8]),
                (values, optionsText, replacements) => ApplyGameEdit(row, game, values, optionsText, replacements)))
                editor.ShowDialog(this);
        }
        void ApplyGameEdit(DataGridViewRow row, Game game, string[] values, string optionsText, Dictionary<string, string> replacements)
        {
            var draft = new Game { DeviceRom = game.DeviceRom, NewDeviceRom = game.NewDeviceRom };
            ReadGameFields(draft, values);
            foreach (var item in game.DeviceMedia) draft.DeviceMedia.Add(item.Key, item.Value);
            foreach (var item in game.PreviewMedia) draft.PreviewMedia.Add(item.Key, item.Value);
            draft.PresentDeviceMedia.UnionWith(game.PresentDeviceMedia);
            foreach (var item in ParseOptions(optionsText)) draft.Options.Add(item.Key, item.Value);
            var pending = pack.Pending.ToArray();
            try
            {
                foreach (var item in replacements) StageMedia(draft, item.Key, item.Value);
                if (!pack.Connected && (replacements.ContainsKey("music") || replacements.ContainsKey("alternate")))
                    StagePackMusic(draft, replacements);
                var issues = pack.ValidateGame(draft, pack.Games.Where(g => g != game).Select(g => g.Key));
                if (issues.Count != 0) throw new InvalidDataException(String.Join(Environment.NewLine, issues));
            }
            catch
            {
                pack.Pending.Clear();
                foreach (var item in pending) pack.Pending.Add(item.Key, item.Value);
                throw;
            }
            loading = true;
            try { FillCells(row, draft); }
            finally { loading = false; }
            MarkDirty();
            RefreshPreview();
            status.Text = "Changes staged for " + draft.Title + ". Use " + save.Text + " to write the list.";
        }
        void StageMedia(Game game, string type, string path)
        {
            bool sound = type == "music" || type == "alternate";
            if (path == null)
            {
                if (connected != null) game.DeviceMedia[type] = null;
                else if (type == "art") game.Art = "generic.png";
                return;
            }
            if (sound)
            {
                byte[] signature = new byte[4];
                using (var data = File.OpenRead(path))
                    if (data.Read(signature, 0, 4) != 4 || System.Text.Encoding.ASCII.GetString(signature) != "OggS")
                        throw new InvalidDataException("Choose a valid OGG track.");
            }
            else
            {
                using (var image = Image.FromFile(path))
                    if (image.RawFormat.Guid != System.Drawing.Imaging.ImageFormat.Png.Guid)
                        throw new InvalidDataException("Choose a valid PNG image.");
            }
            if (connected != null)
            {
                game.DeviceMedia[type] = path;
                return;
            }
            if (type == "art")
                game.Art = pack.SetMedia("assets/games", Path.GetFileName(path), path, true);
            else if (!sound)
            {
                string directory = type == "large" ? "assets/options/large" : "assets/options";
                string name = game.Stem + ".png";
                if (pack.Source(directory + "/" + name) != null &&
                    Pack.Hash(pack.Source(directory + "/" + name)) != Pack.Hash(path) &&
                    MessageBox.Show(Form.ActiveForm ?? this, "Replace the controls image shared by lists using this ROM key?", Text, MessageBoxButtons.YesNo) != DialogResult.Yes)
                    throw new InvalidDataException("The controls artwork replacement was cancelled.");
                pack.SetMedia(directory, name, path, false);
            }
        }
        void StagePackMusic(Game game, Dictionary<string, string> replacements)
        {
            string primary, alternate;
            if (!Pack.Token(game.Music)) throw new InvalidDataException("Use a valid music filename.");
            if (!replacements.TryGetValue("music", out primary)) primary = pack.Source("assets/sounds/" + game.Music);
            if (!replacements.TryGetValue("alternate", out alternate)) alternate = pack.Source("assets/sounds/music/set2/" + game.Music);
            if (primary == null && alternate == null) { game.Music = "silent.ogg"; return; }
            string mainId = primary == null ? "none" : Pack.Hash(primary).Substring(0, 12);
            string altId = alternate == null ? "none" : Pack.Hash(alternate).Substring(0, 12);
            string name = "track-" + mainId + "-" + altId + ".ogg";
            if (primary != null) pack.SetMedia("assets/sounds", name, primary, false);
            if (alternate != null) pack.SetMedia("assets/sounds/music/set2", name, alternate, false);
            game.Music = name;
        }
        bool NeedsMedia(Game game, string kind)
        {
            string pending;
            if (pack.Connected)
            {
                if (game.DeviceMedia.TryGetValue(kind, out pending)) return pending == null;
                if (game.PresentDeviceMedia.Contains(kind)) return false;
            }
            else if (kind == "controls" || kind == "large")
            {
                string folder = kind == "large" ? "assets/options/large/" : "assets/options/";
                return pack.Source(folder + game.Stem + ".png") == null;
            }
            else if (kind == "alternate")
                return pack.Source("assets/sounds/music/set2/" + game.Music) == null;

            if (kind == "art") return game.Art == "" || game.Art == "generic.png";
            if (kind == "music") return game.Music == "" || game.Music == "silent.ogg" ||
                (!pack.Connected && game.Music.StartsWith("track-none-", StringComparison.Ordinal));
            return true;
        }

        async void FetchMissingMedia()
        {
            if (pack == null || grid.ReadOnly) return;
            PullRows();
            string[] kinds = { "art", "music", "alternate", "controls", "large" };
            var slots = pack.Games.SelectMany(game => kinds.Where(kind => NeedsMedia(game, kind))
                .Select(kind => new MediaFetch.Slot { Game = game, Kind = kind })).ToArray();
            if (slots.Length == 0) { status.Text = "This list has no empty media slots."; return; }
            if (MessageBox.Show(this, "Fetch missing media for " + pack.DisplayTitle + "? Existing artwork, music and controls will be kept.",
                "Fetch missing media", MessageBoxButtons.OKCancel, MessageBoxIcon.Question) != DialogResult.OK) return;
            status.Text = "Looking up and downloading missing media…";
            Enabled = false;
            try
            {
                await Task.Run(() => mediaFetcher.Fetch(slots));
                var known = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                if (pack.Connected)
                {
                    known.UnionWith(pack.Games.SelectMany(game => game.DeviceMedia.Values.Concat(new[] { game.DeviceRom }))
                        .Concat(new[] { pack.DeviceBios }).Where(path => path != null));
                }
                long pending = known.Sum(path => new FileInfo(path).Length);
                int count = 0;
                var skipped = new List<string>();
                foreach (var group in slots.GroupBy(slot => slot.Game))
                {
                    var stagedMusic = new Dictionary<string, string>();
                    foreach (var item in group)
                    {
                        if (item.File == null)
                        {
                            if (item.Catalogued || item.Kind == "art" || item.Kind == "music")
                                skipped.Add(item.Game.Title + " / " + item.Kind);
                            continue;
                        }
                        if (!NeedsMedia(item.Game, item.Kind)) continue;
                        long length = new FileInfo(item.File).Length;
                        if (pack.Connected && !known.Contains(item.File) && pending + length > DeviceAssets.UploadLimit)
                        {
                            skipped.Add(item.Game.Title + " / " + item.Kind + " (next save batch)");
                            continue;
                        }
                        try
                        {
                            StageMedia(item.Game, item.Kind, item.File);
                            if (!pack.Connected && (item.Kind == "music" || item.Kind == "alternate"))
                                stagedMusic[item.Kind] = item.File;
                            if (pack.Connected && known.Add(item.File)) pending += length;
                            count++;
                        }
                        catch (Exception error) { skipped.Add(item.Game.Title + " / " + item.Kind + " (" + error.Message + ")"); }
                    }
                    if (stagedMusic.Count == 1 && stagedMusic.ContainsKey("alternate") &&
                        Pack.Token(group.Key.Music) && group.Key.Music != "silent.ogg")
                    {
                        string relative = "assets/sounds/music/set2/" + group.Key.Music;
                        if (pack.Source(relative) == null)
                            pack.SetMedia("assets/sounds/music/set2", group.Key.Music, stagedMusic["alternate"], false);
                    }
                    else if (stagedMusic.Count != 0) StagePackMusic(group.Key, stagedMusic);
                }
                if (count != 0)
                {
                    loading = true;
                    try { foreach (DataGridViewRow row in grid.Rows) FillCells(row, (Game)row.Tag); }
                    finally { loading = false; }
                    MarkDirty();
                    RefreshPreview();
                }
                status.Text = count + " media files staged. " + skipped.Count + " slots still empty.";
                string note = count != 0 ? " Choose " + save.Text + " to install them." : "";
                if (skipped.Count > 0) note += "\r\n\r\n" + String.Join("\r\n", skipped.Take(12)) +
                    (skipped.Count > 12 ? "\r\n… and " + (skipped.Count - 12) + " more." : "");
                MessageBox.Show(this, status.Text + note, "Fetch missing media");
            }
            catch (Exception error) { status.Text = "Media fetch did not complete."; MessageBox.Show(this, error.Message, Text); }
            finally { Enabled = true; }
        }
        void AddCore()
        {
            string[] chosen = PickFiles("Select a CHA-compatible ARM libretro core", "Libretro cores|*.so");
            if (chosen.Length == 0) return;
            string name = Path.GetFileName(chosen[0]);
            byte[] elf = new byte[20];
            using (var file = File.OpenRead(chosen[0]))
                if (file.Read(elf, 0, 20) != 20 || elf[0] != 127 || elf[1] != 69 || elf[2] != 76 || elf[3] != 70 ||
                    elf[4] != 1 || elf[5] != 1 || elf[16] != 3 || elf[17] != 0 || elf[18] != 40 || elf[19] != 0 || !Pack.ValidCoreName(name))
                    throw new InvalidDataException("Choose a 32-bit ARM ELF shared library for the CHA.");
            string current = pack.Source("patches/" + name);
            if (current != null && Pack.Hash(current) != Pack.Hash(chosen[0]))
                name = Path.GetFileNameWithoutExtension(name) + "-" + Pack.Hash(chosen[0]).Substring(0, 10) + ".so";
            if (!Pack.ValidCoreName(name)) throw new InvalidDataException("The core filename is too long.");
            pack.Pending["patches/" + name] = chosen[0];
            RefreshCores(); MarkDirty(); status.Text = "USB core available: " + name;
        }
        void SetOptions()
        {
            var row = Selected();
            if (row == null) return;
            var game = (Game)row.Tag;
            string value = Input("Per-game core options", "One option=value per line. Leave empty to clear.", OptionsText(game), true);
            if (value == null) return;
            var next = ParseOptions(value);
            game.Options.Clear();
            foreach (var option in next) game.Options.Add(option.Key, option.Value);
            MarkDirty();
        }
        static string OptionsText(Game game)
        {
            return String.Join(Environment.NewLine, game.Options.Select(o => o.Key + "=" + o.Value));
        }
        static SortedDictionary<string, string> ParseOptions(string value)
        {
            var next = new SortedDictionary<string, string>(StringComparer.Ordinal);
            foreach (string line in value.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries))
            {
                string[] item = line.Split(new[] { '=' }, 2);
                if (item.Length != 2 || !Pack.Token(item[0].Trim()) || !Pack.Token(item[1].Trim())) throw new InvalidDataException("Use option=value with simple names and values.");
                next.Add(item[0].Trim(), item[1].Trim());
            }
            return next;
        }
        void ValidatePack()
        {
            if (pack == null) return;
            PullRows();
            var messages = pack.Validate();
            int missing = pack.Connected ? 0 : pack.Games.Count(g => Pack.Token(g.Art) && Pack.Token(g.Music) &&
                (pack.Source("assets/games/" + g.Art) == null ||
                 (pack.Source("assets/sounds/" + g.Music) == null && pack.Source("assets/sounds/music/set2/" + g.Music) == null)));
            string passed = pack.Connected ? "Tags and core references passed validation." : "ROM references, tags, and core references passed validation.";
            string result = messages.Count == 0 ? passed : String.Join(Environment.NewLine, messages.Take(20));
            if (missing > 0) result += Environment.NewLine + missing + " game(s) may use built-in artwork or silence if matching media is not available on the CHA.";
            MessageBox.Show(this, result, "Validate list", MessageBoxButtons.OK, messages.Count == 0 ? MessageBoxIcon.Information : MessageBoxIcon.Warning);
        }
        void RefreshPreview()
        {
            if (loading) return;
            var selected = pack == null ? null : Selected();
            if (preview.Image != null) { var previous = preview.Image; preview.Image = null; previous.Dispose(); }
            Game game = selected == null ? null : (Game)selected.Tag;
            if (previewGame != game) musicPreview.Stop();
            previewGame = game;
            playMusic.Enabled = selected != null && PreviewMusicPath(selected, "music") != null;
            playAlternate.Enabled = selected != null && MediaPath(selected, "alternate") != null;
            if (selected == null) { previewTitle.Text = "Artwork preview"; mediaHint.Text = "Select a game to preview its artwork and music."; return; }
            previewTitle.Text = Cell(selected, 0);
            string path = MediaPath(selected, "art");
            mediaHint.Text = path == null ? "No artwork available. Choose Edit game to add a card." :
                (game.DeviceMedia.ContainsKey("art") ? "Replacement artwork staged." : "Carousel artwork");
            if (path == null && game.PreviewMedia.ContainsKey("art") && game.PreviewMedia["art"] == "")
                mediaHint.Text = "Artwork is larger than the space available in the preview report.";
            else if (game.PreviewMedia.Any(item => item.Key != "art" && item.Value == ""))
                mediaHint.Text = "At least one track exceeded the preview report's available space.";
            if (path == null) return;
            try { using (Image source = Image.FromFile(path)) preview.Image = new Bitmap(source); }
            catch (Exception) { status.Text = "The selected artwork could not be opened."; }
        }
        string MediaPath(DataGridViewRow row, string kind)
        {
            return MediaPath((Game)row.Tag, kind, Cell(row, 1), Cell(row, 7), Cell(row, 8));
        }
        string MediaPath(Game game, string kind, string key, string art, string track)
        {
            if (game == null) return null;
            if (connected != null)
            {
                string path;
                if (game.DeviceMedia.TryGetValue(kind, out path) || game.PreviewMedia.TryGetValue(kind, out path))
                    return !String.IsNullOrEmpty(path) && File.Exists(path) ? path : null;
                return null;
            }
            if (kind == "controls" || kind == "large")
            {
                if (!Pack.Token(key)) return null;
                string stem = key.EndsWith(".zip", StringComparison.OrdinalIgnoreCase) ? Path.GetFileNameWithoutExtension(key) : key;
                return pack.Source("assets/options/" + (kind == "large" ? "large/" : "") + stem + ".png");
            }
            string name = kind == "art" ? art : track;
            if (!Pack.Token(name)) return null;
            if (kind == "art") return pack.Source("assets/games/" + name);
            return pack.Source((kind == "alternate" ? "assets/sounds/music/set2/" : "assets/sounds/") + name);
        }
        string PreviewMusicPath(DataGridViewRow row, string kind)
        {
            return MediaPath(row, kind) ?? (kind == "music" ? MediaPath(row, "alternate") : null);
        }
        async void PreviewMusic(string kind)
        {
            var row = Selected();
            if (row == null) return;
            string path = PreviewMusicPath(row, kind);
            if (path == null) return;
            try
            {
                status.Text = "Preparing music preview…";
                if (await musicPreview.Play(path)) status.Text = "Playing " + Path.GetFileName(path);
            }
            catch (Exception error)
            {
                if (!IsDisposed)
                    MessageBox.Show(this, error.Message, "Music preview", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        }
    }
}
