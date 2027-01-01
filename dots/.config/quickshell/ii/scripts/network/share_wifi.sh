#!/usr/bin/env bash
set -euo pipefail

SSID="${1:-}"
if [ -z "$SSID" ]; then
  SSID=$(nmcli -t -f active,ssid dev wifi | awk -F: '$1=="yes"{sub(/^yes:/,""); print; exit}')
fi

if [ -z "$SSID" ]; then
  command -v notify-send >/dev/null 2>&1 && notify-send "Wi-Fi Share" "No Wi-Fi network selected/connected" || true
  echo "No Wi-Fi network selected/connected" >&2
  exit 1
fi

# Get saved connection info (may fail if no saved profile)
SECURITY=""
PASSWORD=""
if nmcli -s -g 802-11-wireless-security.key-mgmt connection show "$SSID" >/dev/null 2>&1; then
  SECURITY=$(nmcli -s -g 802-11-wireless-security.key-mgmt connection show "$SSID" 2>/dev/null | head -1 || true)
  PASSWORD=$(nmcli -s -g 802-11-wireless-security.psk connection show "$SSID" 2>/dev/null | head -1 || true)
else
  # Try to find a matching connection by SSID field
  CONN_NAME=$(nmcli -t -f NAME,TYPE connection show | awk -F: '$2=="802-11-wireless"{print $1}' | while read -r c; do
    s=$(nmcli -g 802-11-wireless.ssid connection show "$c" 2>/dev/null | head -1 || true)
    if [ "$s" = "$SSID" ]; then echo "$c"; break; fi
  done)
  if [ -n "$CONN_NAME" ]; then
    SECURITY=$(nmcli -s -g 802-11-wireless-security.key-mgmt connection show "$CONN_NAME" 2>/dev/null | head -1 || true)
    PASSWORD=$(nmcli -s -g 802-11-wireless-security.psk connection show "$CONN_NAME" 2>/dev/null | head -1 || true)
    SSID="$CONN_NAME"
  fi
fi

# Determine auth type for WIFI QR format
T="WPA"
case "$SECURITY" in
  ""|none) T="nopass" ;;
  sae|wpa-psk) T="WPA" ;;
  *) T="WPA" ;;
esac

# Escape special chars for WIFI QR format: \ ; , : "
escape_qr() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/;/\\;/g' -e 's/,/\\,/g' -e 's/:/\\:/g' -e 's/"/\\"/g'
}

S_ESC=$(escape_qr "$SSID")
P_ESC=$(escape_qr "$PASSWORD")
H_FLAG=""

# Hidden network?
HIDDEN=$(nmcli -g 802-11-wireless.hidden connection show "$SSID" 2>/dev/null | head -1 || true)
if [ "$HIDDEN" = "yes" ]; then
  H_FLAG="H:true;"
fi

if [ "$T" = "nopass" ] || [ -z "$PASSWORD" ]; then
  if [ -z "$PASSWORD" ] && [ "$T" != "nopass" ]; then
    # No password available - still show QR without password may be useless; warn but continue
    :
  fi
  QR="WIFI:T:${T};S:${S_ESC};${H_FLAG};"
else
  QR="WIFI:T:${T};S:${S_ESC};P:${P_ESC};${H_FLAG};"
fi

SAFE_NAME=$(printf '%s' "$SSID" | tr -c 'a-zA-Z0-9._-' '_')
OUT="/tmp/wifi-share-${SAFE_NAME}.png"
qrencode -o "$OUT" -s 10 -m 2 "$QR"

# Show a small GUI window with the QR + details
python3 - "$SSID" "$PASSWORD" "$OUT" "$SECURITY" <<'PY'
import gi, sys, os
gi.require_version('Gtk', '4.0')
from gi.repository import Gtk, Gio, Gdk

ssid = sys.argv[1]
password = sys.argv[2]
img_path = sys.argv[3]
security = sys.argv[4] if len(sys.argv) > 4 else ""

class Win(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title=f"Share Wi-Fi")
        self.set_default_size(420, 560)
        self.set_resizable(False)

        # Basic styling
        css = Gtk.CssProvider()
        css.load_from_data(b"""
        .title { font-size: 20px; font-weight: 700; }
        .subtitle { font-size: 13px; opacity: 0.8; }
        .field-label { font-size: 12px; font-weight: 600; opacity: 0.75; }
        .field-value { font-size: 14px; }
        .card { padding: 8px; }
        """)
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
        root.set_margin_top(24); root.set_margin_bottom(24)
        root.set_margin_start(24); root.set_margin_end(24)
        self.set_child(root)

        title = Gtk.Label(label="Share Wi-Fi")
        title.add_css_class("title")
        title.set_halign(Gtk.Align.START)
        root.append(title)

        subtitle = Gtk.Label(label="Scan this QR code to connect to this network.")
        subtitle.add_css_class("subtitle")
        subtitle.set_halign(Gtk.Align.START)
        subtitle.set_wrap(True)
        subtitle.set_xalign(0)
        root.append(subtitle)

        if img_path and os.path.exists(img_path):
            pic = Gtk.Picture.new_for_filename(img_path)
            pic.set_size_request(300, 300)
            pic.set_content_fit(Gtk.ContentFit.CONTAIN)
            pic.set_halign(Gtk.Align.CENTER)
            pic.set_margin_top(6)
            pic.set_margin_bottom(6)
            root.append(pic)
        else:
            err = Gtk.Label(label="(Could not generate QR code)")
            root.append(err)

        grid = Gtk.Grid()
        grid.set_column_spacing(12)
        grid.set_row_spacing(8)
        grid.set_margin_top(4)
        root.append(grid)

        def add_row(row, label, value, secret=False):
            l = Gtk.Label(label=label)
            l.add_css_class("field-label")
            l.set_halign(Gtk.Align.START)
            v = Gtk.Label(label=value if value else "(not available)")
            v.add_css_class("field-value")
            v.set_halign(Gtk.Align.START)
            v.set_selectable(True)
            v.set_wrap(True)
            v.set_xalign(0)
            if secret and value:
                v.set_text("•" * min(len(value), 16))
                v._real = value
                v._revealed = False
                box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
                box.append(v)
                toggle = Gtk.Button(label="Show")
                toggle.add_css_class("flat")
                def on_toggle(_btn):
                    v._revealed = not v._revealed
                    v.set_text(v._real if v._revealed else "•" * min(len(v._real), 16))
                    _btn.set_label("Hide" if v._revealed else "Show")
                toggle.connect("clicked", on_toggle)
                copyb = Gtk.Button(label="Copy")
                copyb.add_css_class("flat")
                def on_copy(_btn):
                    Gdk.Display.get_default().get_clipboard().set(v._real)
                    _btn.set_label("Copied!")
                    from gi.repository import GLib
                    GLib.timeout_add(1200, lambda: (_btn.set_label("Copy") or False))
                copyb.connect("clicked", on_copy)
                box.append(toggle)
                box.append(copyb)
                grid.attach(l, 0, row, 1, 1)
                grid.attach(box, 1, row, 1, 1)
            else:
                grid.attach(l, 0, row, 1, 1)
                grid.attach(v, 1, row, 1, 1)

        add_row(0, "Network name", ssid)
        sec_label = security if security else ("Open" if not password else "Protected")
        add_row(1, "Security", sec_label)
        add_row(2, "Password", password, secret=True)

        spacer = Gtk.Box()
        spacer.set_vexpand(True)
        root.append(spacer)

        btn_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        btn_box.set_halign(Gtk.Align.END)
        root.append(btn_box)

        def open_img(_):
            Gio.AppInfo.launch_default_for_uri('file://' + os.path.abspath(img_path), None)

        open_btn = Gtk.Button(label="Open image")
        open_btn.connect("clicked", open_img)
        btn_box.append(open_btn)

        close_btn = Gtk.Button(label="Close")
        close_btn.add_css_class("suggested-action")
        close_btn.connect("clicked", lambda *_: self.close())
        btn_box.append(close_btn)

class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="local.quickshell.wifi-share", flags=Gio.ApplicationFlags.NON_UNIQUE)
    def do_activate(self, *args):
        win = Win(self)
        win.present()

app = App()
app.run([])
PY
