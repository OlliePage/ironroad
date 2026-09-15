// Design-review formatter only. No app or server balance is changed.
// BigInt keeps the supplied integer exact. Compact labels truncate rather
// than round up to an amount the player does not have. Readout precision
// between milestones remains a proposal; the user's exact examples are fixed.
function formatKinetics(raw) {
    if (typeof raw !== 'string' || !/^\d+$/.test(raw)) throw new TypeError('Expected a nonnegative integer string.');
    const amount = BigInt(raw);
    if (amount >= 1000000n) return (amount / 1000000n).toLocaleString('en-GB') + 'm';
    if (amount >= 10000n) return (amount / 1000n).toLocaleString('en-GB') + 'k';
    return amount.toLocaleString('en-GB');
}
