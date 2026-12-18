## What changed

<!-- One or two sentences. Link the checkpoint or issue. -->

## Why

## How it was tested

- [ ] Apex tests pass in a scratch org (`sf apex run test --test-level RunLocalTests --code-coverage`)
- [ ] Jest passes (`npm run test:unit`)
- [ ] relay tests pass if `recall-relay/` changed (`mvn test`)
- [ ] Code Analyzer shows no High or Critical violations

## Review checklist

- [ ] Every class declares sharing (`with sharing`, `without sharing` with a reason, or `inherited sharing`), inner classes included
- [ ] Every SOQL query and DML statement declares an access mode; any system mode use has a comment explaining why
- [ ] No SOQL or DML inside loops; bulk path tested with 200 records where it applies
- [ ] One trigger per object, logic in a handler or service
- [ ] Feed text and user input are escaped when shown (LWC and Visualforce defaults, no `innerHTML`, no `escape="false"`)
- [ ] No secrets, auth URLs, tokens or keys in the diff
- [ ] Permission sets updated for new objects, fields, classes and pages
- [ ] Runbook or decisions updated if behaviour or operations changed
- [ ] Synthetic data only, no health information
- [ ] No em dashes in public text
