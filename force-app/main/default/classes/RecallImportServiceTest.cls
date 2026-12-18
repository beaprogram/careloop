@IsTest
private class RecallImportServiceTest {
  private static List<RecallRelayClient.NoticeDto> sample() {
    return ((RecallRelayClient.NoticePage) JSON.deserialize(
        RecallRelayMock.samplePage(),
        RecallRelayClient.NoticePage.class
      ))
      .items;
  }

  @IsTest
  static void importingTheSamePageTwiceDoesNotDuplicate() {
    RecallImportService.ImportResult first = RecallImportService.importNotices(
      sample()
    );
    Assert.areEqual(5, first.created);
    Assert.areEqual(0, first.updated);
    RecallImportService.ImportResult second = RecallImportService.importNotices(
      sample()
    );
    Assert.areEqual(0, second.created);
    Assert.areEqual(5, second.updated);
    Assert.areEqual(5, [SELECT COUNT() FROM Recall_Notice__c WITH SYSTEM_MODE]);
  }

  @IsTest
  static void duplicateNidInOnePageKeepsTheLastVersion() {
    List<RecallRelayClient.NoticeDto> items = sample();
    RecallRelayClient.NoticeDto copy = (RecallRelayClient.NoticeDto) JSON.deserialize(
      JSON.serialize(items[0]),
      RecallRelayClient.NoticeDto.class
    );
    copy.title = 'Updated title';
    items.add(copy);
    RecallImportService.ImportResult r = RecallImportService.importNotices(
      items
    );
    Assert.areEqual(5, r.created);
    Assert.areEqual(
      'Updated title',
      [
        SELECT Title__c
        FROM Recall_Notice__c
        WHERE NID__c = :copy.nid
        WITH SYSTEM_MODE
      ]
      .Title__c
    );
  }

  @IsTest
  static void untrustedValuesAreCleaned() {
    RecallRelayClient.NoticeDto bad = new RecallRelayClient.NoticeDto();
    bad.nid = '99999';
    bad.title = '  <img src=x onerror=alert(1)>   Rollator  ';
    bad.url = 'javascript:alert(1)';
    bad.lastUpdated = 'not a date';
    RecallRelayClient.NoticeDto noId = new RecallRelayClient.NoticeDto();
    noId.nid = '  ';
    RecallRelayClient.NoticeDto badId = new RecallRelayClient.NoticeDto();
    badId.nid = '1; DROP';
    RecallImportService.ImportResult r = RecallImportService.importNotices(
      new List<RecallRelayClient.NoticeDto>{ bad, noId, badId, null }
    );
    Assert.areEqual(1, r.created);
    Assert.areEqual(3, r.skipped);
    Recall_Notice__c saved = [
      SELECT Title__c, Source_URL__c, Last_Updated__c
      FROM Recall_Notice__c
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(
      '<img src=x onerror=alert(1)> Rollator',
      saved.Title__c,
      'Stored as plain text; the UI escapes it'
    );
    Assert.isNull(saved.Source_URL__c, 'Only official links are stored');
    Assert.isNull(saved.Last_Updated__c);
    Assert.isNull(
      RecallImportService.officialUrl(
        'https://evil.example/https://recalls-rappels.canada.ca/'
      )
    );
    Assert.isNull(RecallImportService.clean('    ', 10));
  }

  @IsTest
  static void imports200NoticesInOneCall() {
    List<RecallRelayClient.NoticeDto> items = new List<RecallRelayClient.NoticeDto>();
    for (Integer i = 0; i < 200; i++) {
      RecallRelayClient.NoticeDto n = new RecallRelayClient.NoticeDto();
      n.nid = String.valueOf(10000 + i);
      n.title = 'Synthetic notice ' + i;
      n.lastUpdated = '2026-12-01';
      items.add(n);
    }
    Test.startTest();
    RecallImportService.ImportResult r = RecallImportService.importNotices(
      items
    );
    Integer dml = Limits.getDmlStatements();
    Test.stopTest();
    Assert.areEqual(200, r.created);
    Assert.areEqual(1, dml, 'One upsert for 200 notices');
  }
}
