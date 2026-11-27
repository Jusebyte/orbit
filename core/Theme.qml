pragma Singleton
import QtQuick 2.15
import "Format.js" as Format

QtObject {
    id: t

    property real vscale: 1.0
    function dp(v) { return Math.round(v * t.vscale) }

    // Persistent Orbit preferences. These are deliberately small and safe to
    // change from the in-theme Customize panel.
    property string accentName: "cyan"
    property color accent: "#7de8ff"
    property int motionLevel: 2       // 0 = off, 1 = reduced, 2 = full
    property int homeArtMode: 0       // 0 = mix screenshot/banner, 1 = screenshot, 2 = banner
    property real trailerVolume: 0.72
    property bool detailTrailer: true
    property bool showRatings: true

    function setAccent(name) {
        accentName = name;
        if (name === "violet") accent = "#b9a1ff";
        else if (name === "amber") accent = "#ffc37a";
        else if (name === "mint") accent = "#8bf3d0";
        else accent = "#7de8ff";
        saveSettings();
    }

    function loadSettings() {
        if (!api.memory.has("Orbit Accent"))
            return;
        accentName = String(api.memory.get("Orbit Accent"));
        motionLevel = Number(api.memory.get("Orbit Motion"));
        homeArtMode = Number(api.memory.get("Orbit Home Art"));
        trailerVolume = Number(api.memory.get("Orbit Trailer Volume"));
        detailTrailer = Boolean(api.memory.get("Orbit Detail Trailer"));
        showRatings = Boolean(api.memory.get("Orbit Ratings"));
        if (!isFinite(motionLevel)) motionLevel = 2;
        if (!isFinite(homeArtMode)) homeArtMode = 0;
        if (!isFinite(trailerVolume)) trailerVolume = 0.72;
        motionLevel = Math.max(0, Math.min(2, Math.round(motionLevel)));
        homeArtMode = Math.max(0, Math.min(2, Math.round(homeArtMode)));
        trailerVolume = Math.max(0, Math.min(1, trailerVolume));
        setAccentLocal(accentName);
    }

    function setAccentLocal(name) {
        accentName = name;
        if (name === "violet") accent = "#b9a1ff";
        else if (name === "amber") accent = "#ffc37a";
        else if (name === "mint") accent = "#8bf3d0";
        else accent = "#7de8ff";
    }

    function saveSettings() {
        api.memory.set("Orbit Accent", accentName);
        api.memory.set("Orbit Motion", motionLevel);
        api.memory.set("Orbit Home Art", homeArtMode);
        api.memory.set("Orbit Trailer Volume", trailerVolume);
        api.memory.set("Orbit Detail Trailer", detailTrailer);
        api.memory.set("Orbit Ratings", showRatings);
    }

    function resetSettings() {
        accentName = "cyan";
        accent = "#7de8ff";
        motionLevel = 2;
        homeArtMode = 0;
        trailerVolume = 0.72;
        detailTrailer = true;
        showRatings = true;
        saveSettings();
    }

    readonly property color ground: "#080e19"
    readonly property color text: "#f2f6fb"
    readonly property color textSecondary: Qt.rgba(0.91, 0.94, 0.98, 0.68)
    readonly property color textMuted: Qt.rgba(0.91, 0.94, 0.98, 0.47)
    readonly property color textFaint: Qt.rgba(0.91, 0.94, 0.98, 0.31)
    readonly property color textTab: Qt.rgba(0.91, 0.94, 0.98, 0.54)
    readonly property color textHint: Qt.rgba(0.95, 0.97, 1.0, 0.82)
    readonly property color surface: Qt.rgba(0.38, 0.55, 0.72, 0.10)
    readonly property color surfaceBorder: Qt.rgba(0.62, 0.78, 0.94, 0.17)
    readonly property color cardBase: "#111d2b"
    readonly property color onLight: "#07131e"

    readonly property real radiusCover: 12
    readonly property real radiusTile: 16

    readonly property real idleOpacity: 0.76
    readonly property real ringIdle: 0.35

    // Orbit visual language: deep-space surfaces, ion-cyan accents, and orbital
    // focus geometry. The artwork stays dominant; the interface supplies a
    // restrained, technical frame rather than competing with the game imagery.
    readonly property color accentWash: Qt.rgba(accent.r, accent.g, accent.b, 0.13)
    readonly property color accentHalo: Qt.rgba(accent.r, accent.g, accent.b, 0.24)
    readonly property color accentLine: Qt.rgba(accent.r, accent.g, accent.b, 0.58)
    readonly property color glassSurface: Qt.rgba(0.035, 0.065, 0.105, 0.90)
    readonly property color glassHighlight: Qt.rgba(1, 1, 1, 0.13)
    readonly property real tabBarHeight: 96
    readonly property real hintBarHeight: 92
    readonly property real edgeMargin: 80
    readonly property real heroBand: 610
    readonly property real heroDetail: 620

    // Motion is a system, not a collection of unrelated easings. Full mode
    // enables slow ambient movement and one-shot sheen; Reduced keeps transitions
    // but removes continuous movement; Off snaps properties to their targets.
    //
    // Focus moves use spring physics: Qt 5.15's SpringAnimation integrates
    // mass/spring/stiffness/damping, which gives the slight overshoot-and-settle
    // that fixed easing curves cannot. The spring's period defines the feel and
    // is scaled by motionFactor; its 0.25 damping ratio stays in sync so the
    // overshoot travels with the duration rather than against it.
    readonly property real motionFactor: motionLevel === 0 ? 0.0 : motionLevel === 1 ? 0.58 : 1.0
    readonly property bool ambientMotion: motionLevel === 2
    readonly property int easeSoft: Easing.OutCubic
    readonly property int easeFocus: Easing.OutQuint
    readonly property int easeCinematic: Easing.InOutCubic
    readonly property int easeAmbient: Easing.InOutSine
    // Butter-spring: a light mass on a stiff spring, damped to settle quickly.
    readonly property real springMass: 0.55
    readonly property real springStiffness: 85
    readonly property real springDamping: 0.25
    readonly property real springMassSnappy: 0.42
    readonly property real springStiffnessSnappy: 140
    readonly property real springDampingSnappy: 0.22
    function springSpec(quick) {
        // Off: a huge epsilon makes the integration finish on its first step,
        // so SpringAnimation snaps the property to its target.
        if (motionLevel === 0)
            return { mass: 1.0, spring: 6.0, damping: 1.0, epsilon: 1000 };
        var f = motionFactor;
        return {
            mass: quick ? springMassSnappy : springMass,
            spring: (quick ? springStiffnessSnappy : springStiffness) * f * f,
            damping: (quick ? springDampingSnappy : springDamping) / Math.max(0.2, f),
            epsilon: 1 / Theme.dp(10)
        };
    }
    readonly property int durQuick: Math.round(150 * motionFactor)
    readonly property int durDismiss: Math.round(190 * motionFactor)
    readonly property int durBase: Math.round(230 * motionFactor)
    readonly property int durNudge: Math.round(285 * motionFactor)
    readonly property int durView: Math.round(350 * motionFactor)
    readonly property int durScene: Math.round(480 * motionFactor)
    readonly property int durLaunch: Math.round(680 * motionFactor)
    readonly property int durSweep: Math.round(920 * motionFactor)
    readonly property int durTracerIn: Math.round(160 * motionFactor)
    readonly property int durTracerOut: Math.round(240 * motionFactor)
    readonly property int durCursorBlink: 560
    readonly property int durPulse: ambientMotion ? 2100 : 0
    readonly property int durLaunchPulse: ambientMotion ? 520 : 0
    readonly property int durAmbientSpin: ambientMotion ? 18000 : 0
    readonly property int durOrbitalSpin: ambientMotion ? 26000 : 0
    readonly property int durZoom: ambientMotion ? 22000 : 0
    readonly property int durDriftX: ambientMotion ? 25000 : 0
    readonly property int durDriftY: ambientMotion ? 28000 : 0
    readonly property real focusScale: motionLevel === 2 ? 1.045 : motionLevel === 1 ? 1.015 : 1.0
    readonly property real focusLift: motionLevel === 2 ? Theme.dp(8) : motionLevel === 1 ? Theme.dp(2) : 0

    property string clock: Format.clock()
    readonly property Timer clockTimer: Timer {
        interval: 20000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: t.clock = Format.clock()
    }

    readonly property FontLoader fontRegular: FontLoader { source: Qt.resolvedUrl("../assets/fonts/Archivo-Regular.ttf") }
    readonly property FontLoader fontMedium: FontLoader { source: Qt.resolvedUrl("../assets/fonts/Archivo-Medium.ttf") }
    readonly property FontLoader fontSemiBold: FontLoader { source: Qt.resolvedUrl("../assets/fonts/Archivo-SemiBold.ttf") }
    readonly property FontLoader fontBold: FontLoader { source: Qt.resolvedUrl("../assets/fonts/Archivo-Bold.ttf") }

    readonly property string sans: fontRegular.name
}
