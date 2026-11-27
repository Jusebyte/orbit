// Small, deterministic helpers shared by Discover and Details video controls.
function seekTarget(position, duration, delta) {
    var current = Number(position);
    var total = Number(duration);
    var amount = Number(delta);
    if (!isFinite(current)) current = 0;
    if (!isFinite(total)) total = 0;
    if (!isFinite(amount)) amount = 0;

    var target = Math.max(0, current + amount);
    if (total > 0)
        target = Math.min(total, target);
    return Math.round(target);
}

function canSeek(player) {
    return !!player && player.seekable === true;
}
