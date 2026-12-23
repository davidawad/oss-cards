# Market Suits

Offline Figgie for any mix of people, CPUs and agents. Figgie was invented by Jane Street; this is an
independent version of the [public rules](https://www.figgie.com/how-to-play.html), with its own name and art, not made or endorsed by them.

    nix develop -c just phone figgie        # build and install on the attached Android phone
    nix develop -c just figgie --cpus 2     # a table without the app, for agents
    nix develop -c just figgie-arena 4000   # which trader earns most

| Path | What it is |
| --- | --- |
| `packages/figgie_core` | Rules: the twelve decks, the market, settlement. Pure and immutable. |
| `packages/figgie_ai` | Exact goal-suit odds, card values, nine CPU traders, the arena. |
| `packages/figgie_room` | The real-time table, settings, HTTP and MCP actions, remote client. |
| `apps/figgie` | The app. Draws from `TableState` alone. |

## Choices where the official rules are silent or disagree

- **Round length** is a setting. The rules page says 4 minutes, the FAQ 2. The default is 4.
- **Uneven ties:** leftover chips go one each to the tied players, starting from a seat that moves every round.
- **Crossing quotes:** a bid at or above the offer buys at the offer's price, and the reverse for offers.
- **Chips carry over** between rounds; anyone who cannot cover the ante is topped up. Both can be changed.

## The odds

Exact, from the cards dealt to you and what sales and offers prove others hold. They leave out what prices hint at and
what players have not offered. The values assume trading stops after one more card. Figgie has no known solution, so
nothing here is called one. "Table reader" is a heuristic and is labelled that way.

Traders: `fundamentalist`, `copycat` (the bottom-feeder) and `noise` follow
[arXiv 2110.00879](https://arxiv.org/abs/2110.00879). The softened bonus race and the idea of reading extreme prices
follow [figgie-bot](https://github.com/RasmusCodes/figgie-bot) (MIT); no code was copied.

## Arena

`just figgie-arena 6000`, seed 1: chips per 4-minute round after the ante, with 95% margins. Mixed tables seat four
different traders at random (about 2,650 rounds each). The last column puts one against three card counters (666 rounds
each).

| Trader | Mixed tables | Against 3 counters |
| --- | --- | --- |
| Table reader | +18.9 ±2.5 | +4.6 ±3.9 |
| Sniper | +13.8 ±2.5 | -6.6 ±4.4 |
| Card counter | +12.3 ±2.5 | -4.9 ±4.2 |
| Collector | +7.3 ±2.5 | -3.4 ±4.3 |
| Market maker | +6.8 ±2.1 | -3.7 ±2.7 |
| Fundamentalist | -5.0 ±2.4 | -15.8 ±3.9 |
| Trend follower | -7.3 ±1.2 | -12.7 ±2.0 |
| Copycat | -21.0 ±1.7 | -30.0 ±2.5 |
| Noise | -26.9 ±0.8 | -29.3 ±1.5 |

A card counter against three copies of itself must average zero, so its -4.9 shows how much chance is left in that
column. These are results against each other at default dials, not against people.
