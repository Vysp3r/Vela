import QtQuick
import Quickshell.Services.Mpris

QtObject {
    id: root
    property var players: Mpris.players.values
    property string selectedName: ""
    readonly property int selectedIndex: Math.max(0, players.findIndex(p => p.dbusName === selectedName))
    readonly property var player: players.length ? players[selectedIndex] : null
    readonly property bool available: !!player
    function cleanMetadata(value) {
        // Blank glyph padding is used by some video titles/channel names.
        // Keep meaningful Unicode (including joiners in real words and emoji).
        const text = String(value || "").replace(/[\u3164\uffa0\u2800]/g, " ").replace(/\s+/g, " ").trim();
        return text.replace(/[\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]/g, "").trim() ? text : "";
    }
    readonly property string title: player ? cleanMetadata(player.trackTitle) || "Untitled media" : ""
    readonly property string artist: player ? cleanMetadata(player.trackArtist) : ""
    readonly property string album: player ? cleanMetadata(player.trackAlbum) : ""
    // A bus identity survives insertion/removal of other players without changing the target.
    onPlayersChanged: if (!players.some(p => p.dbusName === selectedName)) selectedName = players.length ? players[0].dbusName : ""
    function toggle() { if (player && player.canTogglePlaying) player.togglePlaying() }
    function previous() { if (player && player.canGoPrevious) player.previous() }
    function next() { if (player && player.canGoNext) player.next() }
}
