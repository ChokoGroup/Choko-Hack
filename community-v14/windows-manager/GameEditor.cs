using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;

namespace ChaManager
{
    sealed class GameEditor : Form
    {
        readonly Control[] fields = new Control[12];
        readonly TextBox options = new TextBox { Multiline = true, Height = 68, ScrollBars = ScrollBars.Vertical };
        readonly PictureBox artwork = new PictureBox { Dock = DockStyle.Fill, SizeMode = PictureBoxSizeMode.Zoom,
            BackColor = Color.FromArgb(243, 247, 250) };
        readonly Label message = new Label { Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft, AutoEllipsis = true };
        readonly MusicPreview player = new MusicPreview();
        readonly Dictionary<string, string> selectedMedia = new Dictionary<string, string>();
        readonly Func<string[], string, string> mediaPath;
        Action refreshMedia;

        public GameEditor(string[] values, string[][] choices, bool connected, bool fixedKey, string optionsText,
            Func<string[], string, string> mediaPath, Action<string[], string, Dictionary<string, string>> apply)
        {
            this.mediaPath = mediaPath;
            Text = "Edit game — " + values[0];
            StartPosition = FormStartPosition.CenterParent;
            AutoScaleMode = AutoScaleMode.Dpi;
            Font = new Font("Segoe UI", 10);
            ClientSize = new Size(900, 625);
            MinimumSize = new Size(780, 580);
            MinimizeBox = MaximizeBox = false;

            var layout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 2, Padding = new Padding(16) };
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 52));
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 48));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            Controls.Add(layout);

            var tags = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, ColumnCount = 2 };
            tags.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 127));
            tags.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            var scroll = new Panel { Dock = DockStyle.Fill, AutoScroll = true, Padding = new Padding(0, 0, 12, 0) };
            scroll.Controls.Add(tags);
            layout.Controls.Add(scroll, 0, 0);
            string[] labels = { "Title", "ROM key", "Year", "System badge", "Genre", "Core", "Button profile",
                "Artwork filename", "Music filename", "Native system", "Native genre", "Flags" };
            for (int i = 0; i < labels.Length; i++)
            {
                if (choices[i] == null)
                    fields[i] = new TextBox { ReadOnly = (i == 1 && fixedKey) || (connected && (i == 7 || i == 8)) };
                else
                {
                    var combo = new ComboBox { DropDownStyle = ComboBoxStyle.DropDown };
                    combo.Items.AddRange(choices[i].Cast<object>().ToArray());
                    fields[i] = combo;
                }
                fields[i].Text = values[i];
                if (!connected || (i != 7 && i != 8)) AddField(tags, labels[i], fields[i]);
            }
            options.Text = optionsText;
            AddField(tags, "Core options", options);
            var hint = new Label { Text = "One option=value per line.", AutoSize = true };
            tags.Controls.Add(hint, 1, tags.RowCount++);

            var media = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 4 };
            media.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            media.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            media.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            media.RowStyles.Add(new RowStyle(SizeType.Absolute, 38));
            media.Controls.Add(artwork, 0, 0);
            var selectors = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, ColumnCount = 4 };
            selectors.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            selectors.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            selectors.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            selectors.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
            var refreshers = new List<Action>();
            AddMedia(selectors, refreshers, "art", "Carousel artwork", false);
            AddMedia(selectors, refreshers, "music", "Main music", true);
            AddMedia(selectors, refreshers, "alternate", "Alternate music", true);
            AddMedia(selectors, refreshers, "controls", "Controls artwork", false);
            AddMedia(selectors, refreshers, "large", "Large controls artwork", false);
            media.Controls.Add(selectors, 0, 1);
            var stop = ButtonFor("Stop music", () => { player.Stop(); message.Text = ""; });
            media.Controls.Add(stop, 0, 2);
            media.Controls.Add(message, 0, 3);
            layout.Controls.Add(media, 1, 0);

            var footer = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, FlowDirection = FlowDirection.RightToLeft, WrapContents = false };
            var confirm = ButtonFor("Apply", () => {
                try { apply(Values(), options.Text, selectedMedia); DialogResult = DialogResult.OK; }
                catch (Exception error) { MessageBox.Show(this, error.Message, "Could not apply game changes", MessageBoxButtons.OK, MessageBoxIcon.Warning); }
            });
            var cancel = new Button { Text = "Cancel", AutoSize = true, DialogResult = DialogResult.Cancel };
            footer.Controls.Add(confirm);
            footer.Controls.Add(cancel);
            AcceptButton = confirm;
            CancelButton = cancel;
            layout.Controls.Add(footer, 0, 1);
            layout.SetColumnSpan(footer, 2);
            refreshMedia = () => { foreach (var redraw in refreshers) redraw(); RefreshArtwork(); };
            foreach (int field in new[] { 1, 7, 8 }) fields[field].TextChanged += (s, e) => refreshMedia();
            refreshMedia();
        }

        static void AddField(TableLayoutPanel table, string label, Control input)
        {
            int row = table.RowCount++;
            table.Controls.Add(new Label { Text = label, AutoSize = true, Anchor = AnchorStyles.Left }, 0, row);
            input.Anchor = AnchorStyles.Left | AnchorStyles.Right;
            table.Controls.Add(input, 1, row);
        }

        static Button ButtonFor(string text, Action action)
        {
            var button = new Button { Text = text, AutoSize = true, Padding = new Padding(4, 0, 4, 0) };
            button.Click += (s, e) => action();
            return button;
        }

        string[] Values() { return fields.Select(field => field.Text.Trim()).ToArray(); }

        string MediaPath(string kind)
        {
            string source;
            return selectedMedia.TryGetValue(kind, out source) ? source : mediaPath(Values(), kind);
        }

        string AudioPath(string kind)
        {
            return MediaPath(kind) ?? (kind == "music" ? MediaPath("alternate") : null);
        }

        void AddMedia(TableLayoutPanel table, List<Action> refreshers, string kind, string label, bool audio)
        {
            int row = table.RowCount++;
            var description = new Label { Dock = DockStyle.Fill, Height = 24, AutoEllipsis = true, TextAlign = ContentAlignment.MiddleLeft };
            table.Controls.Add(description, 0, row);
            table.Controls.Add(ButtonFor("Browse…", () => ChooseMedia(kind, label, audio)), 1, row);
            Button play = null;
            if (audio)
            {
                play = ButtonFor("Play", () => Play(kind));
                table.Controls.Add(play, 2, row);
            }
            if (kind == "art" || audio)
                table.Controls.Add(ButtonFor("Clear", () =>
                {
                    if (audio) player.Stop();
                    selectedMedia[kind] = null;
                    refreshMedia();
                    message.Text = label + " will be cleared when you save.";
                }), 3, row);
            refreshers.Add(() => {
                string path = audio ? AudioPath(kind) : MediaPath(kind);
                string name = path == null ? "Empty or preview unavailable" : Path.GetFileName(path);
                if (kind == "music" && path != null && MediaPath(kind) == null) name = "Using alternate track";
                if (selectedMedia.ContainsKey(kind) && selectedMedia[kind] == null) name = "Cleared";
                description.Text = label + " · " + name;
                if (play != null) play.Enabled = path != null;
            });
        }

        void ChooseMedia(string kind, string label, bool audio)
        {
            using (var dialog = new OpenFileDialog { Title = "Choose " + label.ToLowerInvariant(),
                Filter = audio ? "OGG Vorbis audio|*.ogg" : "PNG artwork|*.png", CheckFileExists = true })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                if (audio) player.Stop();
                selectedMedia[kind] = dialog.FileName;
                refreshMedia();
                message.Text = Path.GetFileName(dialog.FileName) + " selected";
            }
        }

        void RefreshArtwork()
        {
            if (artwork.Image != null) { var previous = artwork.Image; artwork.Image = null; previous.Dispose(); }
            string path = MediaPath("art");
            if (path == null) return;
            try { using (var image = Image.FromFile(path)) artwork.Image = new Bitmap(image); }
            catch (Exception) { message.Text = "This artwork could not be opened."; }
        }

        async void Play(string kind)
        {
            string path = AudioPath(kind);
            if (path == null) return;
            try
            {
                message.Text = "Preparing music preview…";
                if (await player.Play(path) && !IsDisposed) message.Text = "Playing " + Path.GetFileName(path);
            }
            catch (Exception error)
            {
                if (!IsDisposed) message.Text = error.Message;
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                player.Dispose();
                if (artwork.Image != null) artwork.Image.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
