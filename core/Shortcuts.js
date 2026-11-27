// Customization is intentionally bound to the controller's Start button and
// the distinct Select/Share button, never the Guide/PS button.
// Pegasus/Qt gamepad Start uses the raw Qt key used by the XboxOS v2 theme.
// Some controller mappings expose Share/Create as Qt.Key_Select.
function isCustomizeShortcut(event) {
    return !!event && (event.key === 1048587 || event.key === 16842752);
}
