import QtQuick
import QtQuick.Layouts
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    property string stepsText: "--"
    property string activityVibe: "TODAY"
    property string activitySpeed: "Avg -- km/h"
    property string activityDistCal: "-- km  •  -- kcal"

    function applyJson(raw) {
        try {
            var d = JSON.parse(raw);
            stepsText = d.stepsText || "--";
            activityVibe = d.activityVibe || "TODAY";
            activitySpeed = d.activitySpeed || "Avg -- km/h";
            activityDistCal = d.activityDistCal || "-- km  •  -- kcal";
        } catch (e) {}
    }

    FontLoader { id: ndotFont; source: "fonts/Ndot55-Regular.otf" }
    FontLoader { id: monoFont; source: "fonts/SpaceMono-Regular.otf" }
    FontLoader { id: groteskFont; source: "fonts/SpaceGrotesk-Regular.otf" }

    readonly property string readCmd: "sh -c 'cat \"${XDG_DATA_HOME:-$HOME/.local/share}/r11m_health/widget_state.json\" 2>/dev/null'"

    P5Support.DataSource {
        id: stateSource
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            var out = data["stdout"] || "";
            if (out.length > 0) root.applyJson(out);
            stateSource.disconnectSource(sourceName);
        }
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            stateSource.disconnectSource(root.readCmd);
            stateSource.connectSource(root.readCmd);
        }
    }

    fullRepresentation: Rectangle {
        id: card
        implicitWidth: 240
        implicitHeight: 140
        readonly property real uiScale: Math.max(0.75, Math.min(2.8, Math.min(width / 240, height / 140)))
        radius: 24 * Math.min(1.5, uiScale)
        color: "#0E0E0E"
        border.color: "#2A2A2A"
        border.width: 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Math.round(16 * card.uiScale)
            spacing: Math.round(4 * card.uiScale)

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "● ACTIVITY"
                    color: "#FFFFFF"
                    font.family: monoFont.name
                    font.pixelSize: Math.round(10.5 * card.uiScale)
                    font.bold: true
                    font.letterSpacing: 1.4
                    Layout.fillWidth: true
                }
                Text {
                    text: root.activityVibe
                    color: "#8A8A8A"
                    font.family: monoFont.name
                    font.pixelSize: Math.round(9.5 * card.uiScale)
                    font.bold: true
                }
            }

            Text {
                text: root.stepsText
                color: "#FFFFFF"
                font.family: ndotFont.name
                font.pixelSize: Math.round(36 * card.uiScale)
                Layout.fillWidth: true
                minimumPixelSize: 18
                fontSizeMode: Text.HorizontalFit
            }

            Text {
                text: root.activitySpeed
                color: "#D71921"
                font.family: groteskFont.name
                font.pixelSize: Math.round(12 * card.uiScale)
                font.bold: true
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Text {
                text: root.activityDistCal.toUpperCase()
                color: "#8A8A8A"
                font.family: monoFont.name
                font.pixelSize: Math.round(10 * card.uiScale)
                font.letterSpacing: 0.8
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }
    }
}
