# recall-relay API contract (v1)

Salesforce calls the relay through the `Recall_Relay` Named Credential. The `Recall_Relay_Auth` External Credential adds the API key header, so the key is never in Apex or in this repo.

## GET /api/v1/notices

Medical device notices updated on or after `since`, oldest first, in pages.

| Parameter | Required | Meaning                                                                                                                                                               |
| --------- | -------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `since`   | no       | `YYYY-MM-DD`. Notices with a last updated date on or after this day. Inclusive, so the same day can be fetched twice; Salesforce upserts on NID, so that is harmless. |
| `cursor`  | no       | The `nextCursor` value from the previous page. Opaque.                                                                                                                |
| `limit`   | no       | 1 to 200. Default 50.                                                                                                                                                 |

| Header             | Direction | Meaning                                                                                                                                                  |
| ------------------ | --------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `X-Api-Key`        | request   | Required. Sent by the External Credential.                                                                                                               |
| `X-Correlation-Id` | both      | Sent by Salesforce (the Integration Log's Correlation ID) and echoed back. Only letters, digits and `-`, up to 64 characters; anything else is replaced. |
| `X-Relay-Simulate` | request   | Failure drills only, and only when the relay runs with `RELAY_SIMULATE=true`: `timeout`, `429` or `500`.                                                 |
| `Retry-After`      | response  | Seconds to wait, sent with 429.                                                                                                                          |

### 200 response

```json
{
  "items": [
    {
      "nid": "82734",
      "title": "Medline Bariatric Rollator",
      "product": "Medline Bariatric Rollator",
      "issue": "Performance",
      "category": "Physical medicine",
      "recallClass": "Type II",
      "url": "https://recalls-rappels.canada.ca/en/alert-recall/medline-bariatric-rollator",
      "lastUpdated": "2026-10-06",
      "archived": false
    }
  ],
  "nextCursor": "MjAyNi0xMC0wNnw4MjczNA",
  "hasMore": true,
  "feedLoadedAt": "2026-12-18T02:27:31.512Z"
}
```

The example item's text comes from the public feed. A real captured page is in `force-app/main/default/staticresources/RecallRelayPageSample.json`.

Text fields are plain text after cleaning: whitespace collapsed, the feed's HTML entities decoded (including the broken `& AMP;` form), control characters removed, at most 255 characters. They may still contain `<` or `>`; consumers must escape them when displaying. `url` is either a link that starts with `https://recalls-rappels.canada.ca/` or `null`.

### Errors

| Status        | `errorCode`                            | Salesforce error category                  |
| ------------- | -------------------------------------- | ------------------------------------------ |
| 400           | `BAD_LIMIT`, `BAD_PARAMETER`           | Client Error (not retried)                 |
| 401           | `UNAUTHORIZED`                         | Configuration (not retried)                |
| 429           | `SIMULATED_RATE_LIMIT` or a real limit | Rate Limited (retried after `Retry-After`) |
| 500, 503, 504 | `FEED_UNAVAILABLE`, `SIMULATED_*`      | Server Error or Timeout (retried)          |

## GET /actuator/health

Open, no key. Used by the host to check the relay is up.
