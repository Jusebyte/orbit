import QtQuick 2.15
import "../core"

// One place to build the Orbit spring so every pop, lift and slide shares the
// same physics. `quick` shortens the period for compact surfaces (chips, keys,
// pill rows); Theme.springSpec() collapses to a degenerate spring in Motion
// Off, which snaps the property to its target on the first tick.
//
// Usage inside the animated item:
//     Behavior on scale { SpringBehavior { } }
//     Behavior on y     { SpringBehavior { quick: true } }
Behavior {
    id: root

    property bool quick: false

    SpringAnimation {
        mass: Theme.springSpec(root.quick).mass
        spring: Theme.springSpec(root.quick).spring
        damping: Theme.springSpec(root.quick).damping
        epsilon: Theme.springSpec(root.quick).epsilon
        // Bounds the integration so a dropped frame cannot launch a card far
        // past its target; ModulusAndLerp would visibly re-enter from the edge.
        maximumFlick: 4000
    }
}
