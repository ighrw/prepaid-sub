# prepaid-sub

Prepaid subscription plans that bill in fixed blocks of time. A subscriber pays upfront for one or more periods and the contract records an absolute expiry, so nothing has to be renewed on a schedule and no keeper is involved.

## Quick start

```sh
git clone https://github.com/ighrw/prepaid-sub.git
cd prepaid-sub
python3 scripts/compile.py
```

`scripts/compile.py` shells out to `solc` and writes artifacts into `build/`:

```
solc 0.8.24
source      PrepaidSubscription.sol
contracts   1
abi         build/PrepaidSubscription.abi
bytecode    build/PrepaidSubscription.bin
```

## How it works

- The admin registers a plan with a price per period and a period length in seconds.
- `subscribe(planId, periods)` charges `pricePerPeriod * periods` and pushes the expiry forward.
- Buying while still active stacks on top of the current expiry instead of resetting it.
- Buying after expiry starts a fresh window from `block.timestamp`.
- `active(addr)` is a single storage read, so other contracts can gate on it cheaply.

## Plans and pricing

| Field | Bounds | Meaning |
| --- | --- | --- |
| `pricePerPeriod` | above zero | cost of one period, in wei |
| `periodSeconds` | 1 hour to 365 days | length of one period |
| `periods` per call | 1 to 24 | how many periods to prepay |

## Contract API

| Function | Who | Description |
| --- | --- | --- |
| `createPlan(price, period)` | admin | register a plan and return its id |
| `setPlan(id, price, period)` | admin | change price or period |
| `setPlanEnabled(id, flag)` | admin | pause new purchases |
| `subscribe(id, periods)` | anyone, payable | prepay and extend expiry |
| `active(addr)` | anyone | true while the expiry is in the future |
| `remainingTime(addr)` | anyone | seconds left, zero when expired |
| `quote(id, periods)` | anyone | exact payment for a purchase |
| `batchActive(addrs)` | anyone | one call, many `active` answers |
| `withdraw(to, amount)` | admin | move collected revenue out |

## Development and tests

```sh
python3 scripts/compile.py
solc --bin --abi PrepaidSubscription.sol
```

There is no JS toolchain here on purpose: the contract is self-contained and compiles with plain `solc`.

## Limitations

- Plans are paid in the native token only; there is no ERC-20 path.
- Expiry is wall-clock based, so a period is not a fixed number of blocks.
- Refunds are not implemented; the admin withdraws and settles off-chain.

## License

MIT. See `LICENSE`.
