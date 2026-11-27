.pragma library

function singleLine(value) {
    return String(value === undefined || value === null ? "" : value)
        .replace(/[\r\n\t\u2028\u2029]/g, "");
}

function searchLine(value) {
    return String(value === undefined || value === null ? "" : value)
        .replace(/[\r\n\t\u2028\u2029]+/g, " ");
}
