# Why CareLoop uses a relay for recall data

Salesforce does not read the Government of Canada recalls feed directly. A small Spring Boot service, `recall-relay/`, downloads the feed, keeps medical device notices and returns small pages of changes. This page explains why, using measurements from the scratch org and the relay, not figures copied from elsewhere.

## The feed

Measured on 2026-12-17 with `curl` and `jq`:

| Measurement            | Value                                                                        |
| ---------------------- | ---------------------------------------------------------------------------- |
| English JSON feed size | 15,985,120 bytes                                                             |
| Notices in the feed    | 34,543                                                                       |
| Medical device notices | 8,766 (4,759 active, 4,007 archived)                                         |
| Shape                  | One JSON array. No paging, no "changed since" filter, no model or lot fields |

## What Apex can do with it (measured)

The experiment is `experiments/main/default/classes/FeedSizeProbe.cls`. It was deployed only to the scratch org `careloop-dev` (API 68.0, Winter '27) and logged each result in an Integration Log.

| Context                                       | Limit reported by `Limits` in that context | Outcome                                                                                             |
| --------------------------------------------- | ------------------------------------------ | --------------------------------------------------------------------------------------------------- |
| Synchronous callout                           | heap 10,000,000                            | Failed: `System.CalloutException: Exceeded max size limit of 10000000` after 901 ms                 |
| Queueable, download only                      | heap 25,000,000, CPU 60,000 ms             | Worked: 15,985,120 bytes in 286 ms, heap used 15,987,202                                            |
| Queueable, `JSON.deserializeUntyped`          | heap 25,000,000                            | Job failed: `Apex heap size too large: 25001412` (cannot be caught)                                 |
| Queueable, streaming `JSONParser`, count only | heap 25,000,000, CPU 60,000 ms             | Worked: 34,543 records counted in 12,056 ms, CPU 11,335 ms, heap 15,987,233 before storing anything |

Notes:

- The heap limits above are what the org reported in December 2026. Older documentation and many articles quote 6 MB (synchronous) and 12 MB (asynchronous). Check `Limits.getLimitHeapSize()` in your own org rather than trusting a number from a page.
- The synchronous error message shows that the callout response limit equals the synchronous heap limit in this org.

## Decision

Direct download only works in asynchronous Apex, and only with little headroom: the raw body alone uses 64% of the Queueable heap. A full parse fails, and the streaming parse spends about 19% of the CPU budget just counting rows before any matching or saving. The feed also has no "changed since" option, so every sync would download the whole 16 MB to find a handful of changes, and it grows every week.

The relay does the heavy work once, outside Salesforce:

| Measured locally on 2026-12-17              | Value                                                 |
| ------------------------------------------- | ----------------------------------------------------- |
| Relay load of the live feed                 | 34,543 records read, 8,766 kept, 0 rejected, 1,157 ms |
| One page of 50 changes sent to Salesforce   | 16,662 bytes                                          |
| Relay memory (resident set, JVM `-Xmx256m`) | about 198 MB                                          |

Salesforce asks only for notices updated since the newest one it already has, 50 at a time, in a Queueable job with retries (checkpoint 8).

## Trade-offs accepted

- One more service to run and secure. It is stateless and can be rebuilt from the feed at any time.
- Salesforce cannot call `localhost`. Until the relay has a public URL, the Named Credential points to `https://recall-relay.invalid` and all Apex tests use `HttpCalloutMock` with a real captured relay page.

## How to reproduce

```
sf project deploy start --source-dir experiments --target-org careloop-dev
sf apex run --target-org careloop-dev --file experiments/run-feed-size-probe.apex
sf apex run --target-org careloop-dev --file experiments/run-feed-parse-probe.apex
sf data query --target-org careloop-dev --query "SELECT Operation__c, Status__c, Message__c FROM Integration_Log__c WHERE Operation__c LIKE 'Feed%'"
```
