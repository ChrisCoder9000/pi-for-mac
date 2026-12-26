# Agent history scope

Run `bash Tests/PiAcceptance/pi16-agent-history/run.sh` from the repository root.

The harness compiles Pi’s history search handler and response encoder against a local dictionary. It does not start an agent listener or switch on any browser services. It checks which entries reach the response, the most recent allowed title and time, and the sum of visits for allowed profiles. It also checks that a blocked profile’s title cannot affect a search, a date cutoff or the first result.

An agent limited to selected profiles sees only attributed visits. Old shared entries without per-profile details remain hidden from that agent until there is an attributable visit. An unrestricted agent retains the existing history view.
