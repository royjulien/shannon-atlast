/** A heading's address, the way GitHub makes it, so a link works in both places. */
export const slug = s => s.replace(/\*?\(next version\)\*?/g, '').toLowerCase().replace(/[`*]/g, '').trim()
    .replace(/[^\p{L}\p{N}\s_-]/gu, '').trim().replace(/\s/g, '-')
