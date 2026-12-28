# Simulation model

## Reconciliation

`sim.reconcile(civilization, now)` advances a civilization from its last reconciled instant to `now`.
Rates are constant between events, so it walks from event to event:

1. a construction or research order completes;
2. a stock reaches zero or its storage limit;
3. a population step falls due (steps sit on a fixed clock grid, so when a player looks does not
   change the outcome).

Within a segment, `stock += rate x elapsed`. All amounts are `numeric(24,6)`; there is no floating point.
Work is bounded per call. If a very long absence exceeds the bound, the remainder is processed by the
next call and nothing is lost.

## Effective production

```
output = base x level x (1 + curve x (level-1)) x planet x research x directive
         x power x workforce x upkeep
```

- **power** = min(1, supply / demand)
- **workforce** = min(1, population x participation / jobs)
- **upkeep** = 1, or 0.6 while the treasury is empty and still losing credits
- **manufacturing** also slows to the mineral supply when reserves are empty, and stops drawing minerals
  when alloy storage is full

A civilization can stall but cannot be destroyed: facilities never decay, population has a floor, and
solar output needs no staff or fuel.

## Resources

| Resource | Sources | Sinks |
|---|---|---|
| Energy (MW) | Solar arrays, fusion | Every operating facility |
| Minerals | Extraction | Construction, manufacturing |
| Biomass | Cultivation | Population, habitation, biology research |
| Alloys | Manufacturing | Advanced construction |
| Research | Laboratories | Technologies |
| Credits (treasury) | Population, relay commerce, contributions | Construction, research, upkeep |
| Credits (personal) | Founder's stipend, milestones | Contributions to the treasury |

## Ledger

`ledger_entries` is append-only. Production is not written on every view. Each stock keeps `amount` and
`posted`; the difference is accrual not yet written. Any economic command first posts that accrual as a
single `production` entry. The invariant, checked in tests, is: `posted = sum(ledger)`.

## Planet balance

A starter planet's four modifiers (solar, mineral, biomass, research) always sum to 4.00 and stay within
0.85 to 1.20. Planets differ in emphasis, never in total.

## Data-driven tuning

`eras`, `facility_types`, `technologies` and `sim_config` hold every requirement, cost and rate.
