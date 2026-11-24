// Snow falling over whatever is behind this item, in three depths: fine and slow far
// away, larger and quicker close by, and a few six-armed crystals in front. Drawn by
// one QtQuick.Particles system, so a few hundred flakes cost one draw call per depth.
//
// Used by osd/SnowWindow.qml (behind the windows) and the lock screen. Each depth's
// rate is per pixel of width and its lifetime is how long its slowest flake takes to
// cross the height, so a wider screen gets more snow, not denser snow, and no flake
// ever vanishes mid-screen.

import QtQuick
import QtQuick.Particles
import qs.config

Item {
    id: root

    // False pauses the fall: flakes in the air stay where they are and nothing new
    // is emitted, so turning it back on picks up mid-drift instead of from an empty sky.
    property bool running: true
    // Multipliers on the shipped density and speed. snow.amount and snow.speed.
    property real amount: Math.max(0, Config.snow?.amount ?? 1)
    property real speed: Math.max(0.1, Config.snow?.speed ?? 1)
    // Start with the sky already full, rather than a first flurry along the top edge.
    property bool prefill: true

    readonly property color flakeColor: Theme.snow

    // Far, mid, near: [size, size variation, fall px/s, its variation, opacity, flakes per 1000 px per s].
    readonly property var depths: [
        { size: 4, sizeVar: 2, fall: 32, fallVar: 8, opacity: 0.45, rate: 22, image: "snow/flake-soft.png", spin: false },
        { size: 8, sizeVar: 3, fall: 58, fallVar: 14, opacity: 0.7, rate: 10, image: "snow/flake-soft.png", spin: false },
        { size: 18, sizeVar: 6, fall: 90, fallVar: 20, opacity: 0.85, rate: 2.2, image: "snow/flake-crystal.png", spin: true }
    ]

    clip: true

    ParticleSystem {
        id: particles
        anchors.fill: parent
        paused: !root.running
    }

    Repeater {
        model: root.depths

        Item {
            id: depth
            required property var modelData
            required property int index
            readonly property string group: `snow${depth.index}`
            readonly property real fall: depth.modelData.fall * root.speed
            readonly property real slowest: Math.max(1, depth.fall - depth.modelData.fallVar * root.speed)
            // Long enough for the slowest flake to leave the bottom edge, so the fade
            // at the end of a life always happens below the screen.
            readonly property int life: Math.round((root.height + 60) / depth.slowest * 1000)

            anchors.fill: parent

            ImageParticle {
                system: particles
                groups: [depth.group]
                source: Qt.resolvedUrl(depth.modelData.image)
                color: root.flakeColor
                alpha: depth.modelData.opacity
                alphaVariation: 0.15
                entryEffect: ImageParticle.Fade
                rotationVariation: depth.modelData.spin ? 180 : 0
                rotationVelocityVariation: depth.modelData.spin ? 40 : 0
            }

            Emitter {
                system: particles
                group: depth.group
                // A strip above the top edge, wider than the screen by the drift, so
                // the sides fill as evenly as the middle.
                x: -40
                y: -30
                width: root.width + 80
                height: 1
                enabled: root.amount > 0 && root.width > 0
                emitRate: Math.max(0.1, depth.modelData.rate * root.amount * root.width / 1000)
                lifeSpan: depth.life
                startTime: root.prefill ? depth.life : 0
                size: depth.modelData.size
                sizeVariation: depth.modelData.sizeVar
                velocity: PointDirection {
                    y: depth.fall
                    yVariation: depth.modelData.fallVar * root.speed
                    x: 4 * root.speed
                    xVariation: 6 * root.speed
                }
            }

            // The side-to-side sway. Nearer flakes swing wider, as they would.
            Wander {
                system: particles
                groups: [depth.group]
                anchors.fill: parent
                xVariance: 12 + depth.index * 14
                pace: 18 + depth.index * 10
                affectedParameter: Wander.Velocity
            }
        }
    }
}
