/**
 * Regression tests for the support drills in docs/runbook.md (RB-008 to RB-011). Each test
 * recreates the drill's failure and checks what support would see.
 */
@IsTest
private class SupportDrillsTest {
  private static Integration_Log__c syncLog(Integer attempts) {
    Integration_Log__c log = RecallSyncService.newLog(
      RecallSyncJob.OPERATION,
      Date.today().addDays(-7)
    );
    log.Attempt_Count__c = attempts;
    RecallSyncService.saveLog(log);
    return log;
  }

  private static Integration_Log__c runSync(
    Integration_Log__c log,
    String step
  ) {
    RecallRelayMock.install(new List<String>{ step });
    Test.startTest();
    System.enqueueJob(new RecallSyncJob(log.Id, 0));
    Test.stopTest();
    return [
      SELECT
        Status__c,
        Error_Category__c,
        Http_Status__c,
        Message__c,
        Correlation_Id__c
      FROM Integration_Log__c
      WHERE Id = :log.Id
      WITH SYSTEM_MODE
    ];
  }

  // RB-008: relay down. The last allowed attempt fails and support gets a clear log.
  @IsTest
  static void rb008RelayDownEndsInNeedsAttentionWithARunbookPointer() {
    Integration_Log__c log = runSync(syncLog(2), '503');
    Assert.areEqual('Needs Attention', log.Status__c);
    Assert.areEqual('Server Error', log.Error_Category__c);
    Assert.areEqual(503, log.Http_Status__c);
    Assert.isTrue(
      log.Message__c.contains('runbook, entries RB-007 and RB-008'),
      log.Message__c
    );
    // Lightning turns text like "name.md" into a link to an outside site (RB-012), so log
    // messages must not contain file names with a domain-like extension.
    Assert.isFalse(log.Message__c.contains('.md'), log.Message__c);
    Assert.areEqual(
      36,
      log.Correlation_Id__c.length(),
      'Correlation ID to search the relay log with'
    );
  }

  // RB-008: a slow relay (the relay answers 504 after its simulated delay) is retried, not dropped.
  @IsTest
  static void rb008SlowRelayIsRetried() {
    Integration_Log__c log = runSync(syncLog(0), '504');
    Assert.areEqual('Retrying', log.Status__c);
    Assert.areEqual(504, log.Http_Status__c);
  }

  // RB-009: a flow fault is logged where support looks, with the platform's fault message.
  @IsTest
  static void rb009FlowFaultIsLoggedForSupport() {
    Flow.Interview fi = Flow.Interview.createInterview(
      'CareLoop_Loan_Reminder',
      new Map<String, Object>{ 'recordId' => 'not-an-id' }
    );
    fi.start();
    Assert.areEqual('FAULT', fi.getVariableValue('outcome'));
    Integration_Log__c log = [
      SELECT Status__c, Error_Category__c, Message__c, Correlation_Id__c
      FROM Integration_Log__c
      WHERE Operation__c = 'Flow: Loan reminder'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Needs Attention', log.Status__c);
    Assert.areEqual('Automation Fault', log.Error_Category__c);
    Assert.isTrue(log.Message__c.contains('invalid ID'), log.Message__c);
    Assert.isNotNull(log.Correlation_Id__c);
  }

  // RB-010: missing permission. Every entry point says which permission set to ask for.
  @IsTest
  static void rb010MissingPermissionGivesAnActionableMessage() {
    User nobody = TestDataFactory.createUser('drill', new List<String>());
    System.runAs(nobody) {
      try {
        CheckoutLwcController.getLoans(null);
        Assert.fail('Checkout should refuse');
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('CareLoop Staff permission set'),
          e.getMessage()
        );
      }
      try {
        RecallReviewController.getPendingMatches();
        Assert.fail('Review should refuse');
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('CareLoop Safety Reviewer permission set'),
          e.getMessage()
        );
      }
      InspectionService.Message m = new InspectionService.Message();
      m.messageId = 'drill-1';
      m.assetTag = 'ANY';
      m.inspectedAt = Datetime.now().addHours(-1);
      m.result = 'Pass';
      InspectionService.Outcome o = InspectionService.receive(
        new List<InspectionService.Message>{ m }
      )[0];
      Assert.areEqual(InspectionService.NO_ACCESS, o.errorCode);
      Assert.areEqual(403, InspectionRestResource.statusFor(o));
      Assert.isTrue(
        o.message.contains('CareLoop Integration permission set'),
        o.message
      );
    }
  }

  // RB-011: slow query. The fields that keep lookups indexed must stay External IDs.
  @IsTest
  static void rb011IndexedLookupFieldsStayIndexed() {
    Assert.isTrue(
      Equipment_Item__c.Serial_Number__c.getDescribe().isExternalId(),
      'Serial lookups need the index (D-033)'
    );
    Assert.isTrue(Equipment_Item__c.Asset_Tag__c.getDescribe().isExternalId());
    Assert.isTrue(
      Loan__c.Source_Id__c.getDescribe().isExternalId(),
      'Repeatable bulk loads need it'
    );
    Assert.isTrue(Contact.Borrower_Key__c.getDescribe().isExternalId());
  }

  // RB-011: the serial lookup itself stays a single bounded query.
  @IsTest
  static void rb011SerialLookupIsOneBoundedQuery() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    List<Equipment_Item__c> items = TestDataFactory.createItems(
      m.Id,
      3,
      'Available'
    );
    Set<String> serials = new Set<String>();
    for (Equipment_Item__c i : [
      SELECT Serial_Number__c
      FROM Equipment_Item__c
      WHERE Id IN :items
      WITH SYSTEM_MODE
    ]) {
      serials.add(i.Serial_Number__c);
    }
    // The lookup runs in user mode, so it runs as the reviewer who uses it in the app,
    // not as whoever runs the tests (a fresh CI org's admin has no CareLoop access).
    User reviewer = TestDataFactory.reviewerUser();
    Integer before;
    Integer after;
    List<Equipment_Item__c> found;
    System.runAs(reviewer) {
      before = Limits.getQueries();
      found = EquipmentItemSelector.bySerialNumbers(serials);
      after = Limits.getQueries();
    }
    Assert.areEqual(1, after - before);
    Assert.areEqual(3, found.size());
  }
}
