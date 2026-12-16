# Deployment checklist

A short list to walk through before a plan goes live.

## Before deploying

- [ ] `solc --version` reports 0.8.20 or newer.
- [ ] `python3 scripts/compile.py` writes both artifacts into `build/`.
- [ ] Compiler settings recorded: optimizer off, no via-IR.
- [ ] The admin address is a multisig, not a hot wallet.

## Immediately after deploying

- [ ] `admin()` returns the multisig.
- [ ] `planCount()` is zero.
- [ ] `createPlan(price, period)` emits `PlanCreated` with id 1.
- [ ] `getPlan(1)` returns the values that were sent.
- [ ] `quote(1, 3)` equals three times the plan price.

## Smoke test

1. Call `subscribe(1, 1)` with the exact quote and check `active` is true.
2. Call `subscribe(1, 2)` again and check the expiry moved by two periods.
3. Warp past the expiry and check `active` is false, `remainingTime` is zero.
4. Withdraw the collected balance to the multisig.

## Operational notes

- Disable a plan with `setPlanEnabled(id, false)`; live subscribers keep access.
- `setPlan` changes the price for future purchases only.
- Keep the ABI from `build/` next to the deployed address.
