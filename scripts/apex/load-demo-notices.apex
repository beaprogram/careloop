// Loads the 15 demo recall notices (real relay output, stored as a static resource) without a
// relay URL. Matching runs from the Recall_Notice__c trigger, exactly as in a live import.
// Run: sf apex run --file scripts/apex/load-demo-notices.apex --target-org careloop-dev
// Needs the CareLoop_Admin permission set. Running it again updates the same notices.
StaticResource sr = [
  SELECT Body
  FROM StaticResource
  WHERE Name = 'RecallDemoNotices'
  WITH USER_MODE
  LIMIT 1
];
RecallRelayClient.NoticePage page = (RecallRelayClient.NoticePage) JSON.deserialize(
  sr.Body.toString(),
  RecallRelayClient.NoticePage.class
);
RecallImportService.ImportResult result = RecallImportService.importNotices(
  page.items
);
System.debug(
  LoggingLevel.ERROR,
  'CARELOOP notices read=' +
    page.items.size() +
    ' created=' +
    result.created +
    ' updated=' +
    result.updated +
    ' skipped=' +
    result.skipped +
    ' failed=' +
    result.failed
);
System.debug(
  LoggingLevel.ERROR,
  'CARELOOP pending matches=' +
  [
    SELECT COUNT()
    FROM Recall_Match__c
    WHERE Review_Status__c = 'Pending Review'
    WITH USER_MODE
  ]
);
