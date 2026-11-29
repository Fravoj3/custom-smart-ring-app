import QtQuick
import QtQuick.Layouts
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    FontLoader { id: ndotFont; source: "fonts/Ndot55-Regular.otf" }
    FontLoader { id: monoFont; source: "fonts/SpaceMono-Regular.otf" }
    FontLoader { id: groteskFont; source: "fonts/SpaceGrotesk-Regular.otf" }

    property real moveProgress: 0.0
    property real stepsProgress: 0.0
    property real sleepProgress: 0.0
    property string moveText: "-- kcal"
    property string stepsText: "--"
    property string sleepText: "--h"

    function applyJson(raw) {
        try {
            var d = JSON.parse(raw);
            moveProgress = Number(d.moveProgress || 0);
            stepsProgress = Number(d.stepsProgress || 0);
            sleepProgress = Number(d.sleepProgress || 0);
            moveText = d.moveText || "-- kcal";
            stepsText = d.stepsText || "--";
            sleepText = d.sleepShortText || "--h";
        } catch (e) {}
    }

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
        implicitWidth: 320
        implicitHeight: 144
        readonly property real uiScale: Math.max(0.75, Math.min(2.8, Math.min(width / 320, height / 144)))
        radius: 24 * Math.min(1.5, uiScale)
        color: "#0E0E0E"
        border.color: "#2A2A2A"
        border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.margins: Math.round(14 * card.uiScale)
            spacing: Math.round(14 * card.uiScale)

            Item {
                id: ringsItem
                Layout.preferredWidth: Math.round(104 * card.uiScale)
                Layout.preferredHeight: Math.round(104 * card.uiScale)

                Repeater {
                    model: [
                        { r: 0.42, col: "#D71921", prog: root.moveProgress, count: 28, dot: 4.0 },
                        { r: 0.30, col: "#FFFFFF", prog: root.stepsProgress, count: 22, dot: 3.4 },
                        { r: 0.18, col: "#8A8A8A", prog: root.sleepProgress, count: 16, dot: 3.2 }
                    ]
                    delegate: Item {
                        anchors.fill: parent
                        readonly property var ringSpec: modelData
                        readonly property int filledCount: Math.round(Math.max(0, Math.min(1, ringSpec.prog)) * ringSpec.count)
                        Repeater {
                            model: ringSpec.count
                            delegate: Rectangle {
                                readonly property real angle: -Math.PI / 2 + (2 * Math.PI * index / ringSpec.count)
                                readonly property real radiusPx: ringsItem.width * ringSpec.r
                                readonly property real dotSize: Math.max(4, ringSpec.dot * 2 * (ringsItem.width / 104))
                                width: dotSize
                                height: dotSize
                                radius: dotSize / 2
                                x: ringsItem.width / 2 + radiusPx * Math.cos(angle) - width / 2
                                y: ringsItem.height / 2 + radiusPx * Math.sin(angle) - height / 2
                                color: index < filledCount ? ringSpec.col : "#222222"
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Math.round(4 * card.uiScale)

                Text {
                    text: "RECOVERY RINGS"
                    color: "#8A8A8A"
                    font.family: monoFont.name
                    font.pixelSize: Math.round(10 * card.uiScale)
                    font.bold: true
                    font.letterSpacing: 1.4
                }
                Text {
                    text: "MOVE  " + root.moveText
                    color: "#D71921"
                    font.family: ndotFont.name
                    font.pixelSize: Math.round(18 * card.uiScale)
                }
                Text {
                    text: "STEPS " + root.stepsText
                    color: "#FFFFFF"
                    font.family: ndotFont.name
                    font.pixelSize: Math.round(18 * card.uiScale)
                }
                Text {
                    text: "SLEEP " + root.sleepText
                    color: "#8A8A8A"
                    font.family: ndotFont.name
                    font.pixelSize: Math.round(18 * card.uiScale)
                }
            }
        }
    }
}
