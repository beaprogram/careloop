# Experiments

Code here is deployed only to a scratch org, on purpose, to measure platform behaviour. It is not part of the app and CI does not deploy it.

- `FeedSizeProbe`: calls the full Government of Canada recalls feed directly from Apex, synchronously and in a Queueable, and optionally parses it (`run-feed-parse-probe.apex`). Each run records what happened in an Integration Log. These are the measurements behind docs/relay-why.md.

Deploy and run:

```
sf project deploy start --source-dir experiments --target-org careloop-dev
sf apex run --target-org careloop-dev --file experiments/run-feed-size-probe.apex
```
