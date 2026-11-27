// Home rail artwork selection. The Home page deliberately does NOT replace
// Pegasus' background image. This only chooses what is drawn inside each card.
function randomAsset(list, randomFn) {
    if (!list || !list.length)
        return "";
    var value = randomFn ? Number(randomFn()) : Math.random();
    if (!isFinite(value)) value = 0.5;
    value = Math.max(0, Math.min(0.999999999, value));
    return list[Math.floor(value * list.length)] || "";
}

function tileArtwork(game, randomFn, mode) {
    if (!game || !game.assets)
        return "";

    var assets = game.assets;
    var screenshots = assets.screenshotList || [];
    var banners = assets.bannerList || [];
    var screenshot = randomAsset(screenshots, randomFn) || assets.screenshot;
    var banner = randomAsset(banners, randomFn) || assets.banner;

    if (mode === 1 && screenshot) return screenshot;
    if (mode === 2 && banner) return banner;

    // Mixed mode chooses between the two wide sources rather than always
    // preferring screenshots. This makes the Home rail feel alive while the
    // Library stays a stable box-front grid.
    if (screenshot && banner)
        return (Math.random() < 0.58) ? screenshot : banner;
    if (screenshot) return screenshot;
    if (banner) return banner;

    return assets.tile || assets.boxFront || "";
}
