# Aequus

Aequus lets anyone create a tradeable market pegged to any real-world thing —
a stock, a stat, an index, a claim about the world — and lets anyone trade on
it immediately, without waiting for a traditional price feed to exist for
that thing.

## The problem

Normal markets need two things before they can exist: someone willing to be
the first trade's counterparty, and a trustworthy price to start from. For
well-known assets (stocks, major cryptocurrencies), both already exist.
For everything else, neither does — which is why most interesting,
niche, or novel things people might want to bet on or hedge against simply
have no market.

## How it works

**Trading against a formula, not a person.** Every market is powered by a
simple pricing curve (a "virtual AMM") instead of an order book. That means
there's always someone to trade against — the curve itself — even on a
brand-new market with zero other traders. You deposit real collateral to
open a position; your gains and losses are settled against other traders'
collateral in that market.

**Anyone can create a market.** Name the asset it should track, propose a
starting price, and — for now — put up a scaling amount of capital to do so
(cheap for the first few markets, more expensive as the platform grows, to
keep this from being spammed).

**Prices are kept honest by challenges, not a data feed.** Since there's no
external price oracle for most of these assets, the system uses a different
check: anyone can "challenge" a market's price if they think it's
significantly wrong, by locking a bond as a stake in being right. If nobody
disputes the challenge, the market simply moves to the challenged price
after a short window — the optimistic default. If someone does dispute it —
by matching that bond — the decision goes to a vote.

**Disputes are settled by validators.** Validators are a small, vetted group
(currently, just the founder) who vote independently and simultaneously on
what the fair price actually was at the moment the challenge was filed. Votes
are blind — locked in before anyone can see anyone else's — so people vote
their honest belief instead of copying whoever's loudest. Whoever was wrong
(the original challenger, or the people who disputed them) forfeits their
bond to whoever was right.

**Disputing doesn't require deep pockets.** Anyone can contribute to a
shared pool that funds a dispute collectively, and split the outcome
proportionally to what they put in — so correcting an obviously wrong price
doesn't require one person to personally front the whole bond.

## Current status

Early build, running on a test network (practice mode — no real money is at
risk yet). Single validator (the founder) while the mechanism is being
proven out; the design supports adding more validators later without
changing how any of the above works.

## Why this design

The interesting problem this solves isn't "how do we build another trading
app" — it's "how do you get an honest price for something no one is already
pricing," without relying on a centralized authority to declare what's true.
The challenge/dispute/vote mechanism is a bet that, given the right economic
incentives (bonds, forfeitures, and a Schelling-point vote), a
sufficiently-vetted, independent group of people can do this reliably —
and that trading activity itself, once a challenge is public, tends to
converge on the right answer even before the formal resolution completes.
