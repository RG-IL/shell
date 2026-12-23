// A recap is only a display hint. Keep the original message for copying,
// history, and OpenCode's own session context.
function recapLength(previous, current) {
    if (!previous || !current)
        return 0;
    const old = previous.split(/\n\s*\n/);
    const words = text => new Set(text.toLowerCase().match(/[a-z\u0590-\u05ff]{3,}/g) || []);
    let count = 0;
    let offset = 0;
    const gaps = /\n\s*\n/g;
    let gap;
    while ((gap = gaps.exec(current)) !== null) {
        if (count >= old.length)
            break;
        const end = gap.index + gap[0].length;
        const paragraph = current.slice(offset, gap.index);
        if (/```|^\s*(?:[-*+] |#|>|\d+\.)/m.test(paragraph))
            break;
        const before = words(old[count]);
        const after = words(paragraph);
        const overlap = Array.from(after).filter(word => before.has(word)).length;
        if (overlap < 8 || overlap < after.size * 0.45 || overlap < before.size * 0.30)
            break;
        count++;
        offset = end;
        // Only fold multiple matching paragraphs before a distinct section.
        if (count >= 2 && /^(?:#{1,6} |\*\*[^*\n]+\*\*)/.test(current.slice(end)))
            return end;
    }
    return 0;
}

function markdown(text) {
    // Qt renders code literally. Escape HTML and image syntax only in prose.
    let fence = "";
    return text.split("\n").map(line => {
        const marker = line.match(/^ {0,3}(`{3,}|~{3,})(.*)$/);
        if (fence) {
            if (marker && marker[1].startsWith(fence) && !marker[2].trim())
                fence = "";
            return line;
        }
        if (marker) {
            fence = marker[1];
            return line;
        }
        return line.replace(/(`+)[^`]+\1|!\[|<(?=\/?[a-zA-Z!])/g, token => {
            if (token.startsWith("`"))
                return token;
            return token === "<" ? "&lt;" : "\\![";
        });
    }).join("\n");
}
