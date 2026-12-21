import GLib from 'gi://GLib';
import St from 'gi://St';
import Clutter from 'gi://Clutter';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const INTERVAL_SECONDS = 2;

// Returns {usedKb, totalKb} from /proc/meminfo; used = total - available.
function readMem() {
    const [ok, bytes] = GLib.file_get_contents('/proc/meminfo');
    if (!ok)
        return null;
    const text = new TextDecoder().decode(bytes);
    const total = Number(text.match(/^MemTotal:\s+(\d+)/m)?.[1]);
    const avail = Number(text.match(/^MemAvailable:\s+(\d+)/m)?.[1]);
    if (!total || Number.isNaN(avail))
        return null;
    return {usedKb: total - avail, totalKb: total};
}

export default class RamUsageExtension extends Extension {
    enable() {
        this._button = new PanelMenu.Button(0.0, this.metadata.name, true);
        this._label = new St.Label({text: '…%', y_align: Clutter.ActorAlign.CENTER});
        this._button.add_child(this._label);
        Main.panel.addToStatusArea(this.uuid, this._button, 0, 'right');

        // Tray icons register later and insert ahead of us; keep us leftmost.
        const box = Main.panel._rightBox;
        this._childAddedId = box.connect('child-added', () => {
            const c = this._button?.container;
            if (c && box.get_child_at_index(0) !== c)
                box.set_child_at_index(c, 0);
        });

        this._update();
        this._timer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, INTERVAL_SECONDS, () => {
            this._update();
            return GLib.SOURCE_CONTINUE;
        });
    }

    _update() {
        const mem = readMem();
        if (!mem) {
            this._label.text = '?%';
            return;
        }
        this._label.text = `${Math.round(100 * mem.usedKb / mem.totalKb)}%`;
    }

    disable() {
        if (this._timer) {
            GLib.source_remove(this._timer);
            this._timer = null;
        }
        if (this._childAddedId) {
            Main.panel._rightBox.disconnect(this._childAddedId);
            this._childAddedId = null;
        }
        this._button?.destroy();
        this._button = null;
        this._label = null;
    }
}
