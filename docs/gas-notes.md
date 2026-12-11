# Gas and storage notes

Measured with solc 0.8.24, optimizer disabled, on a local dev chain.
Treat the numbers as rough guidance rather than guarantees.

## Storage layout

| Slot | Field | Notes |
| --- | --- | --- |
| 0 | `admin` | address, 20 bytes |
| 1 | `planCount` | uint256 |
| 2 | `totalDeposited` | uint256 |
| 3 | `totalWithdrawn` | uint256 |
| keccak(planId, 4) | `Plan` | price, period and enabled share one slot |
| keccak(address, 5) | `Subscription` | planId and expiresAt share one slot |

## Rough costs

| Action | Gas | Why |
| --- | --- | --- |
| `createPlan`, first write | ~95k | two cold storage slots |
| `subscribe`, first purchase | ~110k | new subscription plus counter update |
| `subscribe`, extension | ~65k | warm slot rewrite |
| `active` | ~2.4k | one warm SLOAD |
| `batchActive`, ten addresses | ~24k | one SLOAD per address |

## Things that save gas

- A subscription packs into one slot, so an extension is a single SSTORE.
- `active` never writes, which keeps it usable from other contracts.
- The batch helper costs the same as an external loop but one call frame.
- Plan lookups revert on unknown ids instead of returning zeroed structs.

## Things that cost gas

- Every purchase emits an event with five fields.
- The admin setters are unbatched; there is no bulk plan update yet.
- Expiry math runs on every purchase, including the timestamp comparison.
