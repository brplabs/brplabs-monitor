# brplabs-monitor

Outside watchdog for the BRPLABS production apps. Every 5 minutes a GitHub Actions run
checks the `/api/health` URLs in `targets.txt`. After 2 failures in a row it emails once;
when the app answers again it emails once more. It also reports a heartbeat to the Chief of
Staff, which flags the monitor if it goes quiet for 30 minutes.

Stopgap until BetterStack is set up (blocker B-011). Public so the 5-minute checks cost nothing.
State is `state.json`. No keys are stored here.
