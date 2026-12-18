# Blocked or skipped work

Items here need the project owner, or could not be done safely in build mode. Each item says what is needed to unblock it.

| ID    | Item                             | Why it is blocked                                                                                                                                                                                              | What unblocks it                                                                                          |
| ----- | -------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| B-001 | Real relay calls from Salesforce | Salesforce cannot call `localhost`, and deploying the relay to a public host needs the owner's approval and possibly an account.                                                                               | Owner approves a free host, deploys `recall-relay`, then updates the `Recall_Relay` Named Credential URL. |
| B-002 | Relay API key in Salesforce      | The key is a secret. It must be entered by the owner in Setup under the `Recall_Relay_Auth` External Credential (principal `RelayPrincipal`, parameter `ApiKey`) and set as `RELAY_API_KEY` on the relay host. | Owner generates a key, sets it on the host and in Setup.                                                  |
