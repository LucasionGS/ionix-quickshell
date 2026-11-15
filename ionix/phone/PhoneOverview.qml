// The phone's overview: every window on this monitor, across its workspaces, as large
// cards in a row you flick through. Tap a card to open it; drag it up, or tap its close
// button, to close it.
//
// Not TaskViewOverlay: that one is built around a keyboard, a strip of workspaces and a
// grid sized for a wide screen, none of which a portrait phone has room or use for. What
// is shared is the card itself, WindowPreviewCard, which draws the live thumbnail (or the
// app's icon where the compositor has no frame to give) and the title.
//
// The cards keep the monitor's own aspect ratio, so a window that fills the screen looks
// like the screen, and are sized from the room there is: they follow a fold or a rotation
// the moment the surface does.

import QtQuick
import Quickshell
import qs.components
import qs.config
import qs.services

Item {
    id: root

    required property var phone

    readonly property int pad: Theme.sp5
    readonly property real aspect: root.phone.modelData.width / Math.max(1, root.phone.modelData.height)
    readonly property int footerHeight: 34
    readonly property real availableHeight: Math.max(1, root.height - root.pad * 2)
    // As tall as the room allows, but never wider than most of the screen, so the next
    // card shows at its edge and the row reads as something to flick.
    readonly property int cardWidth: Math.max(1, Math.floor(Math.min(root.width * 0.78, (root.availableHeight * 0.86 - root.footerHeight) * root.aspect)))
    readonly property int cardHeight: Math.round(root.cardWidth / root.aspect) + root.footerHeight

    readonly property var windows: root.phone.allWindows

    // Opens on the card of the window in front, so a flick starts from where you are.
    onVisibleChanged: {
        if (visible)
            Qt.callLater(() => list.positionViewAtIndex(Math.max(0, root.windows.findIndex(w => w.activated)), ListView.Center));
    }

    ListView {
        id: list
        anchors.fill: parent
        orientation: ListView.Horizontal
        spacing: root.pad
        leftMargin: Math.max(root.pad, (root.width - root.cardWidth) / 2)
        rightMargin: list.leftMargin
        snapMode: ListView.SnapToItem
        highlightRangeMode: ListView.NoHighlightRange
        boundsBehavior: Flickable.StopAtBounds
        clip: false
        // Empty while hidden: a card is a live capture of its window, which is not worth
        // keeping up for a view nobody can see.
        model: root.visible ? root.windows : []

        delegate: Item {
            id: slot

            required property var modelData

            // How far the card has been dragged up, 0 at rest and negative above it.
            property real lift: 0
            readonly property real closeAt: root.cardHeight * 0.25

            width: root.cardWidth
            height: list.height

            Item {
                id: card
                y: (parent.height - height) / 2 + slot.lift
                width: root.cardWidth
                height: root.cardHeight
                opacity: 1 + Math.max(-0.7, slot.lift / root.cardHeight)

                Behavior on y {
                    enabled: !drag.active
                    NumberAnimation {
                        duration: Theme.durNormal
                        easing.type: Theme.easeStandard
                    }
                }

                WindowPreviewCard {
                    anchors.fill: parent
                    toplevel: slot.modelData
                    selected: slot.modelData.activated
                    onActivated: root.phone.openWindow(slot.modelData)
                }

                // Over the card's top-right corner. Its own target, taller than the glyph,
                // and above the card's tap area.
                Item {
                    id: closeButton
                    anchors.top: parent.top
                    anchors.right: parent.right
                    width: 48
                    height: 48

                    Rectangle {
                        anchors.centerIn: parent
                        width: 32
                        height: 32
                        radius: Theme.rRound
                        color: closeTouch.pressed ? Theme.closeHover : Theme.alpha(Theme.bgDeep, 0.8)
                        border.width: 1
                        border.color: Theme.controlStroke

                        Text {
                            anchors.centerIn: parent
                            text: Icons.close
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fsIcon
                            color: Theme.textBright
                        }
                    }

                    MouseArea {
                        id: closeTouch
                        anchors.fill: parent
                        onClicked: Windows.close(slot.modelData)
                    }
                }

                DragHandler {
                    id: drag
                    target: null
                    xAxis.enabled: false
                    onActiveChanged: {
                        if (active)
                            return;
                        if (slot.lift < -slot.closeAt)
                            Windows.close(slot.modelData);
                        slot.lift = 0;
                    }
                    onActiveTranslationChanged: {
                        if (active)
                            slot.lift = Math.min(0, drag.activeTranslation.y);
                    }
                }
            }
        }
    }
}
