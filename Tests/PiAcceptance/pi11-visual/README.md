# Pi visual regression checks

The two background browser scenarios cover the opt-in card for local media and the normal, developer and focused split toolbars with two pinned extensions. Run on a Mac with a 2× display. The toolbar case uses a local page on port 47125. Each run has an isolated home, Chromium state, named test pasteboard and runner directory.

The archived developer bar used Graphite, the dark half of the first Space’s Auto theme. The runner sets the appearance of the test process to dark for that single capture, then restores automatic appearance. The original source scenario, the references and the pixel thresholds are unchanged. Set `PI_VISUAL_APPEARANCE=system` to retain the host appearance throughout. On a light Mac the Auto theme uses Sky, so the blue developer bar differs from the Graphite reference.

From an extracted Pi source directory, set `CRA_APP` to an absolute path to the Pi test app if it is outside `build/Pi.app`.

```bash
./test-pi-browser.sh library-media-welcome toolbar-pinned-extensions
```

The two tests also run serially in the default browser matrix. Their logs are under `build/pi-matrix` or `OUT`. To run both without the matrix, use the commands below. The first checks only the test references and deliberately wrong inputs. The second runs the browser.

```bash
bash Tests/PiAcceptance/pi11-visual/run.sh --controls
bash Tests/PiAcceptance/pi11-visual/run.sh
```

## Provenance

The four `Pi9-*.png` files are byte-for-byte copies of Pi Preview 9 captures, made before Preview 11. The welcome image came from the archived Media comparison. The other three came from the Preview 9 toolbar replay. The full PNGs agreed with two independent replays on each of three signed Preview 10 builds. Their build numbers and file digests are recorded in `Provenance.json`. The earlier `pi10-visual/Preview9.json` independently records the decoded pixel digests and 20 control measurements. No Preview 11 rendering supplies a reference.

## How to read the results

The temporary directory printed by each run contains the unmodified scenario scripts, original fixture extensions, an immutable copy of the Pi test references and fresh browser screenshots. The runner explicitly disables recording. It does not write to the source tree's `Tests/Snapshots`. The original full-image comparator runs with strict mode and no region masks. Its threshold remains more than 0.05% of pixels with a difference greater than 12 in any channel. The report also checks the exact decoded RGBA digest, native control measurements, product labels and displayed URL. The tests reject wrong images of the same dimensions, including the original Cra welcome text, a toolbar without pinned extensions and two alternate developer and split toolbars.

| File in the printed directory | Contents |
| --- | --- |
| `controls.json` | Historical reference verification and positive and negative controls |
| `scenario.log` and `pi.status` | Original scenario runner result against Pi references |
| `results.json` | Full-image results, exact digest comparison, local text recognition and geometry checks |
| `Cra/results.json`, `Cra/status` and `Cra/*.diff.png` | Separate comparison of that same live render with the unchanged Cra project references |

A nonzero Cra status records a difference from the older project and remains visible separately. The source runner is also directly available through `CRA_SNAPSHOTS=strict ./test-local.sh library-media-welcome toolbar-pinned-extensions`. A Pi failure, a missing capture, a changed reference or a failed control makes the Pi check fail.

## Why the comparisons differ

- Media uses the requested Pi name. Both cards retain the opt-in button and privacy notice. Small rasterization differences also occur in the search field.
- The developer toolbar uses the documented Inconsolata face, portrait capture icon, developer puzzle symbol and updated rule heights. The full localhost address and both pins remain visible.
- At the end of the split toolbar, Pi uses the normal toolbar's medium-weight split symbol and a matching close mark. The two controls remain 32 points apart, and close is centered 21 points from the trailing edge.

These checks measure regressions between Pi releases. The older project PNGs do not establish direct visual parity with a signed-in Arc profile.
