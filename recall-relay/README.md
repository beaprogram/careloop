# recall-relay

A small Spring Boot 4 service for the CareLoop demo. It downloads the Government of Canada recalls feed, keeps medical device notices, cleans the text and serves small pages of changes to Salesforce. Why it exists: [../docs/relay-why.md](../docs/relay-why.md). API: [../docs/relay-contract.md](../docs/relay-contract.md).

Contains information licensed under the [Open Government Licence – Canada](https://open.canada.ca/en/open-government-licence-canada). Source: the Health Canada [Recalls and Safety Alerts](https://open.canada.ca/data/en/dataset/d38de914-c94c-429b-8ab1-8776c31643e3) dataset. This is not an official Government of Canada service.

The relay is not hosted anywhere. It has only been run locally.

## Run locally

Needs Java 21 or later and Maven.

```
mvn test
mvn package -DskipTests
RELAY_API_KEY=<a long random value> java -jar target/recall-relay-0.1.0.jar
curl -H "X-Api-Key: <the same value>" "http://localhost:8080/api/v1/notices?since=2026-10-01&limit=5"
```

The relay downloads the feed after it starts. Until the log shows `Feed loaded`, usually a few seconds, the API answers 503 with `FEED_UNAVAILABLE`.

Set `RELAY_SIMULATE=true` to enable the failure drill header `X-Relay-Simulate: timeout | 429 | 500`.

Never commit a real API key.
