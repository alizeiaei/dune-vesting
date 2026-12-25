# Dune Vesting

A Solidity vault for paying multiple recipients on independent, linear ERC-20 schedules.
Each grant is fully funded when it is created. The recipient, amount and schedule are fixed.
The example uses [DUNE](https://github.com/alizeiaei/dune-erc20) as a local test token.

[راهنمای فارسی و تمرین](START-FA.md) · [Contract](src/DuneVesting.sol) · [Schedule tests](test/DuneVesting.t.sol) · [Token behavior tests](test/TokenBehavior.t.sol)

## Run the demo

Install [Foundry](https://getfoundry.sh/introduction/installation/) and run these commands
from the repository root. Forge downloads Solidity 0.8.28 on first use if it is missing.
No wallet, real funds, RPC endpoint or npm packages are required.

```sh
./check.sh --match-test testDemo -vv
./check.sh -vv
```

The wrapper uses local binaries in the ignored `.tools/` directory when available.
Otherwise it runs Forge from PATH. On systems that lose execute permissions after
extraction, use `sh check.sh -vv`.

## What the demo shows

A team allocates 12,000 DUNE over 360 days with a 90-day cliff. Vesting accrues
from the start. The cliff delays the first payment. After that, the amount
increases every second according to the block timestamp.

| Time after start | Total vested | Newly paid in this demo | Remaining in vault |
| --- | ---: | ---: | ---: |
| Just before day 90 | 0 | 0 | 12,000 |
| Day 90 | 3,000 | 3,000 | 9,000 |
| Day 180 | 6,000 | 3,000 | 6,000 |
| Day 360 | 12,000 | 6,000 | 0 |

If the first call happens on day 180, the beneficiary receives 6,000 DUNE in one payment.
The final entitlement is independent of how often the grant is claimed.

## Contract flow

1. Deploy `DuneVesting` with a standard ERC-20 contract address.
2. The funder calls `token.approve(address(vault), amount)` in token base units.
3. The same account calls `vault.createGrant(recipient, amount, 0, 90 days, 360 days)`.
   The zero start selects the current block. An explicit start must be a current
   or future Unix timestamp. Both durations are in seconds. Grant IDs begin at 1.
4. Read `getGrant(id)` for the terms and paid balance, `vestedAt(id, timestamp)`
   for the cumulative entitlement, and `releasable(id)` for the current unpaid amount.
5. Anyone can call `release(id)`. The contract pays only the recorded recipient.
   A transaction is required for every payout. A call with zero due reverts.

Between cliff and end, vested units equal `floor(amount × elapsed / duration)`.
At the end all remaining units vest, including any rounding remainder.
A zero cliff starts linear vesting immediately. A cliff equal to the full term
locks the entire grant until the end.

## Limits and tests

- One standard, exact-transfer token per vault. Rebasing, transfer fees and untrusted
  token behavior are unsupported. A short incoming transfer reverts the entire grant.
- No cancellation, admin override, beneficiary change or rescue function. **Direct
  transfers to the vault are stranded.** Always use the approval and grant flow.
- Block timestamps determine eligibility. Choose the beneficiary carefully and
  avoid relying on exact wall-clock execution.
- The tests cover time boundaries, separate grants, events, failed transfers, integer
  limits and rounding. Two fuzz tests check monotonic vesting and balance conservation.
- This is an unaudited portfolio project for local simulation. There is no public deployment.
