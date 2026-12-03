# Spider Solitaire

Spider Solitaire written in [Goose](../goose), drawn with
[goose_gfx2d](../goose_gfx2d) and [goose_imgui](../goose_imgui) on
[goose_gfx](../goose_gfx).

![A two-suit game in progress](docs/screenshot.webp)

- One, two or four suits, dealt from two decks.
- Drag a run of cards, or click it to send it to the best place. The run
  under the pointer lifts, and while you carry one the places it can go
  glow.
- Unlimited undo, hints (press again for the next one), and replaying a
  deal.
- Statistics for each difficulty: games played and won, win rate, best
  score, fastest win, fewest moves, and streaks.
- The game in progress, the settings and the statistics are saved between
  runs.
- Settings: five card backs, five table colors, sound and its volume,
  animation speed, full screen, and whether a deal may leave a column
  empty.
- Cards drawn with vector artwork (pips, court cards, a spider-web back)
  into an atlas at the size they are shown, so they stay sharp at any
  window size; felt from a shader, with a lamp's light and a vignette; soft
  shadows that deepen as cards lift; flips, deals and finished runs flying
  home animated; sparkles, fireworks, confetti and a bouncing cascade of
  cards when you win; synthesized sounds.

## Playing

```sh
goose spider.goose                        # run it
goose build spider.goose && ./spider      # or build it, and run that
```

The program reads its fonts from `assets/` beside it, so an executable
needs that directory next to it.

| | |
|---|---|
| Drag, or click | move a run |
| Click the stock (bottom right) | deal a row |
| Ctrl+Z, Backspace | undo |
| H | hint |
| D | deal |
| N, F2 | new game |
| F11 | full screen |

Scoring is the classic one: 500 to start, one off for every move or deal,
and 100 for each finished run.

### For Windows, from Linux

`tools/build-windows.sh` cross-compiles with mingw-w64 (`x86_64-w64-mingw32-gcc`)
into `build-windows/`: `spider.exe`, statically linked so it needs only
Windows' own DLLs, and `assets/` beside it. Copy that folder to the Windows
machine. To try it under Wine:

```sh
GOOSE=~/dev/goose/build/goose tools/build-windows.sh
SDL_GPU_DRIVER=vulkan wine build-windows/spider.exe
```

Under Wine, use Vulkan: Wine's own `d3dcompiler_47` can't compile gfx2d's
shaders for Direct3D 12 (it lacks `GetDimensions` on structured buffers),
which real Windows' compiler can.

Saved data lives in `%APPDATA%\GooseSpider` on Windows and
`$XDG_DATA_HOME/goose-spider` (or `~/.local/share/goose-spider`) elsewhere.

## The code

| | |
|---|---|
| `spider.goose` | the program: options, the main loop |
| `rules.goose` | the rules, with no graphics: dealing, moves, finished runs, hints |
| `table.goose` | layout, each card's animation, the mouse, drawing the table, the win |
| `art.goose` | the cards' artwork and atlas, and the felt shader |
| `hud.goose` | the top bar and the menus, in imgui |
| `sfx.goose` | the sound effects, synthesized at startup |
| `store.goose` | settings, statistics and the saved game |

## Testing

```sh
goose test_rules.goose                    # plays deals by its hints, checking every card stays accounted for
tools/run.sh test_sfx.goose               # makes every sound and mixes them
tools/run.sh preview.goose -- out.png     # draws some cards large
tools/run.sh spider.goose -- --frames 600 --demo --screenshot out.png
tools/shots.sh out.png 300 100,200,290 --seed 7 --keys 90:H
```

`tools/run.sh` runs headless (`GOOSE_GFX_HEADLESS=1`); set `GOOSE` to the
compiler if it isn't on the `PATH`. The game takes, for recordings and
tests:

| | |
|---|---|
| `--frames N`, `--screenshot F` | run N frames of 1/60 s, then save the screen |
| `--shots 100,200` | also save `F_100.png`, `F_200.png` at those frames |
| `--seed N`, `--suits 1\|2\|4` | the deal |
| `--demo` | play itself by its hints |
| `--keys 90:H,120:D` | press keys at frames |
| `--mouse 60,80,260,d;70,500,300,m;80,500,300,u` | press, move and release the mouse at frames |
| `--show new\|stats\|settings\|help` | open a menu |
| `--back N`, `--felt N`, `--size WxH` | the look, and the window's size |
| `--no-save`, `--keep-save` | runs with `--frames` don't save unless told to |

The card fonts are Noto Serif Bold and Noto Sans Bold, under the SIL Open
Font License (`assets/fonts/OFL.txt`).
