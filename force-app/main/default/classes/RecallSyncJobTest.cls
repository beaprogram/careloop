@IsTest
private class RecallSyncJobTest {
  private static Integration_Log__c queuedLog(Integer attempts) {
    Integration_Log__c log = RecallSyncService.newLog(
      RecallSyncJob.OPERATION,
      Date.newInstance(2026, 1, 1)
    );
    log.Attempt_Count__c = attempts;
    RecallSyncService.saveLog(log);
    return log;
  }

  private static Integration_Log__c reload(Id logId) {
    return [
      SELECT
        Status__c,
        Attempt_Count__c,
        Error_Category__c,
        Http_Status__c,
        Message__c,
        Cursor__c,
        Next_Attempt_At__c,
        Records_Processed__c
      FROM Integration_Log__c
      WHERE Id = :logId
      WITH SYSTEM_MODE
    ];
  }

  private static Integration_Log__c runOnce(
    Integration_Log__c log,
    String step
  ) {
    RecallRelayMock.install(new List<String>{ step });
    Test.startTest();
    System.enqueueJob(new RecallSyncJob(log.Id, 0));
    Test.stopTest();
    return reload(log.Id);
  }

  private static String lastPage() {
    return 'page:' +
      RecallRelayMock.pageJson(
        new List<Map<String, Object>>{
          RecallRelayMock.notice('90001', 'Test Rollator', '2026-12-01')
        },
        null
      );
  }

  @IsTest
  static void startImportsFirstPageAndQueuesTheNext() {
    RecallRelayMock.install(new List<String>{ 'ok' });
    Test.startTest();
    Id logId = RecallSyncJob.start();
    Test.stopTest();
    Integration_Log__c log = reload(logId);
    Assert.areEqual('Queued', log.Status__c, 'The sample page says hasMore');
    Assert.isNotNull(log.Cursor__c);
    Assert.areEqual(5, log.Records_Processed__c);
    Assert.areEqual(0, log.Attempt_Count__c);
    Assert.areEqual(5, [SELECT COUNT() FROM Recall_Notice__c WITH SYSTEM_MODE]);
    Assert.areEqual(new List<Integer>{ 0 }, RecallSyncJob.delaysQueuedInTest);
  }

  @IsTest
  static void onlyOneRunAtATime() {
    Integration_Log__c active = queuedLog(0);
    Test.startTest();
    Id first = RecallSyncJob.start();
    Id second = RecallSyncJob.start();
    Integer queued = Limits.getQueueableJobs();
    Test.stopTest();
    Assert.areEqual(active.Id, first);
    Assert.areEqual(active.Id, second);
    Assert.areEqual(0, queued, 'No second job while one is active');
    Assert.areEqual(
      1,
      [SELECT COUNT() FROM Integration_Log__c WITH SYSTEM_MODE]
    );
  }

  @IsTest
  static void lastPageSucceeds() {
    Integration_Log__c log = runOnce(queuedLog(0), lastPage());
    Assert.areEqual('Succeeded', log.Status__c);
    Assert.isNull(log.Cursor__c);
    Assert.areEqual(1, log.Records_Processed__c);
    Assert.isTrue(
      log.Message__c.startsWith('1 pages imported.'),
      log.Message__c
    );
    Assert.isTrue(RecallSyncJob.delaysQueuedInTest.isEmpty());
  }

  @IsTest
  static void rateLimitWaitsForRetryAfter() {
    Integration_Log__c log = runOnce(queuedLog(0), '429');
    Assert.areEqual('Retrying', log.Status__c);
    Assert.areEqual(1, log.Attempt_Count__c);
    Assert.areEqual('Rate Limited', log.Error_Category__c);
    Assert.areEqual(429, log.Http_Status__c);
    Assert.areEqual(
      new List<Integer>{ 1 },
      RecallSyncJob.delaysQueuedInTest,
      'Retry-After 30 s rounds up to 1 minute'
    );
    Assert.isTrue(log.Next_Attempt_At__c > Datetime.now());
    Assert.isTrue(
      log.Message__c.contains('Attempt 1 of 3 failed'),
      log.Message__c
    );
  }

  @IsTest
  static void timeoutBacksOff() {
    Integration_Log__c log = runOnce(queuedLog(1), 'timeout');
    Assert.areEqual('Retrying', log.Status__c);
    Assert.areEqual(2, log.Attempt_Count__c);
    Assert.areEqual('Timeout', log.Error_Category__c);
    Assert.areEqual(
      new List<Integer>{ 2 },
      RecallSyncJob.delaysQueuedInTest,
      'Second attempt waits 2 minutes'
    );
  }

  @IsTest
  static void serverErrorOnLastAttemptNeedsAttention() {
    Integration_Log__c log = runOnce(queuedLog(2), '500');
    Assert.areEqual('Needs Attention', log.Status__c);
    Assert.areEqual(3, log.Attempt_Count__c);
    Assert.areEqual('Server Error', log.Error_Category__c);
    Assert.isTrue(
      log.Message__c.startsWith('Gave up after 3 attempts.'),
      log.Message__c
    );
    Assert.isNull(log.Next_Attempt_At__c);
    Assert.isTrue(
      RecallSyncJob.delaysQueuedInTest.isEmpty(),
      'Nothing more is queued'
    );
  }

  @IsTest
  static void configurationErrorIsNotRetried() {
    Integration_Log__c log = runOnce(queuedLog(0), '401');
    Assert.areEqual('Needs Attention', log.Status__c);
    Assert.areEqual('Configuration', log.Error_Category__c);
    Assert.isTrue(log.Message__c.startsWith('Not retried'), log.Message__c);
    Assert.isTrue(RecallSyncJob.delaysQueuedInTest.isEmpty());
  }

  @IsTest
  static void badJsonIsNotRetried() {
    Integration_Log__c log = runOnce(queuedLog(0), 'badjson');
    Assert.areEqual('Needs Attention', log.Status__c);
    Assert.areEqual('Parse Error', log.Error_Category__c);
    Assert.areEqual(0, [SELECT COUNT() FROM Recall_Notice__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void finishedRunIgnoresALateDuplicateJob() {
    Integration_Log__c log = queuedLog(0);
    log.Status__c = 'Succeeded';
    RecallSyncService.saveLog(log);
    RecallRelayMock mock = RecallRelayMock.install(new List<String>{ 'ok' });
    Test.startTest();
    System.enqueueJob(new RecallSyncJob(log.Id, 0));
    Test.stopTest();
    Assert.areEqual(0, mock.requests.size(), 'No callout for a finished run');
    Assert.areEqual('Succeeded', reload(log.Id).Status__c);
  }

  @IsTest
  static void sameNoticesTwiceDoNotDuplicate() {
    Integration_Log__c a = queuedLog(0);
    Integration_Log__c b = queuedLog(0);
    RecallRelayMock.install(new List<String>{ 'ok', 'ok' });
    Test.startTest();
    System.enqueueJob(new RecallSyncJob(a.Id, 0));
    System.enqueueJob(new RecallSyncJob(b.Id, 0));
    Test.stopTest();
    Assert.areEqual(
      5,
      [SELECT COUNT() FROM Recall_Notice__c WITH SYSTEM_MODE],
      'Upsert on NID'
    );
    Assert.areEqual(
      10,
      reload(a.Id).Records_Processed__c + reload(b.Id).Records_Processed__c
    );
  }

  @IsTest
  static void retryDelays() {
    Assert.areEqual(1, RecallSyncJob.retryDelayMinutes(1, null));
    Assert.areEqual(2, RecallSyncJob.retryDelayMinutes(2, null));
    Assert.areEqual(4, RecallSyncJob.retryDelayMinutes(3, null));
    Assert.areEqual(
      10,
      RecallSyncJob.retryDelayMinutes(6, null),
      'Capped at 10 minutes'
    );
    Assert.areEqual(1, RecallSyncJob.retryDelayMinutes(1, 30));
    Assert.areEqual(2, RecallSyncJob.retryDelayMinutes(1, 90));
    Assert.areEqual(10, RecallSyncJob.retryDelayMinutes(1, 3600));
    Assert.areEqual(1, RecallSyncJob.retryDelayMinutes(0, 0));
  }

  private class CrashedJob implements FinalizerContext {
    public Id getAsyncApexJobId() {
      return null;
    }
    public ParentJobResult getResult() {
      return ParentJobResult.UNHANDLED_EXCEPTION;
    }
    public Exception getException() {
      return new LimitException('Too many SOQL queries: 101');
    }
    public String getRequestId() {
      return 'test';
    }
  }

  private class FinishedJob implements FinalizerContext {
    public Id getAsyncApexJobId() {
      return null;
    }
    public ParentJobResult getResult() {
      return ParentJobResult.SUCCESS;
    }
    public Exception getException() {
      return null;
    }
    public String getRequestId() {
      return 'test';
    }
  }

  @IsTest
  static void finalizerMarksACrashedRun() {
    Integration_Log__c log = queuedLog(0);
    new RecallSyncFinalizer(log.Id).execute(new FinishedJob());
    Assert.areEqual(
      'Queued',
      reload(log.Id).Status__c,
      'A normal finish changes nothing'
    );
    new RecallSyncFinalizer(log.Id).execute(new CrashedJob());
    Integration_Log__c after = reload(log.Id);
    Assert.areEqual('Needs Attention', after.Status__c);
    Assert.isTrue(
      after.Message__c.contains('Too many SOQL queries'),
      after.Message__c
    );
  }

  @IsTest
  static void scheduleStartsARun() {
    RecallRelayMock.install(new List<String>{ lastPage() });
    Test.startTest();
    System.schedule(
      'CareLoop recall sync test',
      '0 0 6 * * ?',
      new RecallSyncSchedule()
    );
    Test.stopTest();
    Assert.areEqual(
      1,
      [
        SELECT COUNT()
        FROM Integration_Log__c
        WHERE Operation__c = :RecallSyncJob.OPERATION
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void missingCredentialIsNotRetried() {
    Integration_Log__c log = runOnce(queuedLog(0), 'nocredential');
    Assert.areEqual('Needs Attention', log.Status__c);
    Assert.areEqual('Configuration', log.Error_Category__c);
    Assert.areEqual(1, log.Attempt_Count__c);
    Assert.isTrue(
      log.Message__c.contains('ApiKey does not exist'),
      log.Message__c
    );
  }
}
