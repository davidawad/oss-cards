Play poker, pool and a fast trading card game offline against CPUs and friends, with a solver for poker and a locker full of cues and tables for pool.

![A poker table and the trading game, side by side](docs/showcase/hero.png)

One repo, three apps, all Flutter: **OSS Poker** (Texas hold'em, short deck and Omaha), **OSS Pool** (eight ball, nine ball
and free play, with real ball physics) and **Market Suits** (an independent version of [Figgie](https://www.figgie.com/)). No accounts, no ads, no tracking, no real money. The network
is used only to host or join a table nearby. More pictures: [docs/showcase.md](docs/showcase.md).

## Install

Built and tested on Android and macOS. An iOS project is included but has not been tried on a device.

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or later.

    git clone https://github.com/davidawad/oss-cards && cd oss-cards
    flutter pub get
    cd apps/poker                  # or apps/pool, or apps/figgie for Market Suits
    flutter build apk --release    # Android: build/app/outputs/flutter-apk/app-release.apk
    flutter build macos --release  # Mac: build/macos/Build/Products/Release

With [Nix](https://nixos.org/) and [just](https://just.systems/), `nix develop -c just phone poker` builds and installs
on an attached phone.

## Use

Press **Play**, choose who sits where, and press **Deal**. The menu has a tutorial, the rules, what just happened and
the hand rankings. The button at the top right shows the solver's answer. Everything else is in Settings.

- **CPU players** with their own styles, strengths and table talk
- **Pool with real physics**: top, back and side spin, cushions, pockets, powerups only if you want them, and a locker of cues,
  tables and balls you can build part by part
- **Solver** for two-player spots, estimates for the rest, each labelled with its method and error
- **Every hand kept**: replay it, see your odds at each point, solve any decision
- **Pass one phone around**, or join from others on the same network
- **Themes, cards, chips, sounds and rules** can all be changed, saved and shared as text
- **HTTP and MCP** for bots and agents: see [docs/development.md](docs/development.md#agents)

## License

[GPL-3.0-or-later](LICENSE). Fonts are under the OFL and sounds under CC0; their licences sit beside them. Figgie is a
trademark of Jane Street, who did not make and do not endorse this.
