@IsTest
private class FeedSizeProbeTest {
  private class SmallFeed implements HttpCalloutMock {
    public HttpResponse respond(HttpRequest req) {
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      res.setBody('[]');
      return res;
    }
  }

  @IsTest
  static void logsTheOutcome() {
    Test.setMock(HttpCalloutMock.class, new SmallFeed());
    Test.startTest();
    System.enqueueJob(new FeedSizeProbe());
    Test.stopTest();
    Integration_Log__c log = [
      SELECT Status__c, Message__c
      FROM Integration_Log__c
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Succeeded', log.Status__c);
    Assert.isTrue(log.Message__c.startsWith('Received 2 bytes'));
  }

  @IsTest
  static void parsesUntyped() {
    Test.setMock(HttpCalloutMock.class, new SmallFeed());
    FeedSizeProbe.runParse('untyped');
    Assert.areEqual(
      'Succeeded',
      [SELECT Status__c FROM Integration_Log__c WITH SYSTEM_MODE].Status__c
    );
  }

  @IsTest
  static void parsesStreaming() {
    Test.setMock(HttpCalloutMock.class, new SmallFeed());
    FeedSizeProbe.runParse('streaming');
    Assert.areEqual(
      'Succeeded',
      [SELECT Status__c FROM Integration_Log__c WITH SYSTEM_MODE].Status__c
    );
  }
}
