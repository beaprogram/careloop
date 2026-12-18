@IsTest
private class RecallSyncServiceTest {
  @IsTest
  static void syncPageImportsAndReturnsCursor() {
    RecallRelayMock.install(new List<String>{ 'ok' });
    Test.startTest();
    RecallSyncService.PageOutcome o = RecallSyncService.syncPage(
      Date.newInstance(2026, 10, 1),
      null,
      5,
      'c-1'
    );
    Test.stopTest();
    Assert.isTrue(o.success);
    Assert.areEqual(5, o.imported);
    Assert.isTrue(o.hasMore);
    Assert.isNotNull(o.nextCursor);
    Assert.areEqual(
      Date.newInstance(2026, 10, 1),
      RecallSyncService.defaultSince(),
      'Next run starts at the newest notice date'
    );
  }

  @IsTest
  static void syncPageReturnsErrorInsteadOfThrowing() {
    RecallRelayMock.install(new List<String>{ '500' });
    RecallSyncService.PageOutcome o = RecallSyncService.syncPage(
      null,
      null,
      50,
      'c-2'
    );
    Assert.isFalse(o.success);
    Assert.areEqual('Server Error', o.error.errorCategory);
    Assert.areEqual(0, [SELECT COUNT() FROM Recall_Notice__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void defaultSinceWithNoNoticesLooksBackTwoYears() {
    Assert.areEqual(
      Date.today().addYears(-2),
      RecallSyncService.defaultSince()
    );
  }

  @IsTest
  static void logsHaveUniqueCorrelationIds() {
    Integration_Log__c a = RecallSyncService.newLog('Recall sync', null);
    Integration_Log__c b = RecallSyncService.newLog('Recall sync', null);
    Assert.areNotEqual(a.Correlation_Id__c, b.Correlation_Id__c);
    Assert.areEqual(36, a.Correlation_Id__c.length());
    RecallSyncService.saveLog(a);
    a.Status__c = 'Succeeded';
    RecallSyncService.saveLog(a);
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Integration_Log__c WITH SYSTEM_MODE]
    );
  }
}
