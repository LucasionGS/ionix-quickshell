// The paired phone, as a glyph with its battery level beside it.
//
// Hidden until a phone has been paired (and for good where ionix-link is not
// installed): a fresh machine shows nothing here, and pairing starts from the
// settings page or `qs ipc call link pair`. Once there is a phone the glyph is
// always present — lit while it is connected, muted when it is out of reach — so
// "my phone is not here" reads at a glance without the module jumping in and out
// of the bar.

import QtQuick
import qs.config
import qs.components
import qs.popouts
import qs.services

Item {
    id: root

    property var bar: null
    readonly property bool popoutOpen: Popouts.isOpen("link", root.bar?.screen)

    // The battery of the phone being shown; "" when it has not said.
    readonly property var phone: Link.primary
    readonly property string level: {
        const b = root.phone?.battery;
        return (b && typeof b.level === "number") ? `${Math.round(b.level)}%` : "";
    }

    visible: Link.available && Link.hasPaired
    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    IconButton {
        id: button
        anchors.fill: parent
        vertical: Config.barVertical

        icon: Icons.phone
        label: root.level
        active: root.popoutOpen
        colour: Link.connected ? Theme.accentLight : Theme.muted
        hoverColour: Link.connected ? Theme.textBright : Theme.text

        tooltip: {
            if (!root.phone)
                return Link.running ? "Phone not connected" : "Ionix Link is not running";
            const name = root.phone.name;
            const battery = Link.batteryText(root.phone);
            return battery !== "" ? `${name}  ·  ${battery}` : name;
        }

        onClicked: Popouts.toggle("link", root.bar?.screen)
        onRightClicked: Link.openPairing()
    }

    LinkPopout {
        anchorItem: root
        shouldOpen: root.popoutOpen
    }
}
