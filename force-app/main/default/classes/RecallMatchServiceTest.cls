@IsTest
private class RecallMatchServiceTest {
  private static Equipment_Model__c model(
    String manufacturer,
    String modelName,
    String category
  ) {
    return new Equipment_Model__c(
      Manufacturer__c = manufacturer,
      Model_Name__c = modelName,
      Category__c = category
    );
  }

  private static Integer scoreOf(String noticeText, Equipment_Model__c m) {
    return RecallMatchService.score(RecallMatchService.tokens(noticeText), m)
      .value;
  }

  @IsTest
  static void tokensAreLowerCaseWithoutPunctuationOrPlurals() {
    Set<String> t = RecallMatchService.tokens(
      'Raz-AT, Raz-CAT  (Mobile Shower Commode Chairs) & the Walker'
    );
    Assert.isTrue(t.contains('raz'));
    Assert.isTrue(t.contains('chair'), 'Plural s removed');
    Assert.isTrue(t.contains('walker'));
    Assert.isFalse(t.contains('the'), 'Stop word removed');
    Assert.isTrue(RecallMatchService.tokens(null).isEmpty());
    Assert.isTrue(
      RecallMatchService.tokens('glass').contains('glass'),
      'Words ending in ss keep their s'
    );
  }

  @IsTest
  static void realNoticeTitlesScoreAsExpected() {
    // Titles below are from public Government of Canada recall notices.
    Assert.areEqual(
      100,
      scoreOf(
        'Medline Bariatric Rollator',
        model('Medline', 'Bariatric Rollator', 'Rollator')
      )
    );
    Assert.areEqual(
      100,
      scoreOf(
        'Raz Shower Commode Chairs',
        model('Raz Design', 'Shower Commode Chair', 'Shower Commode')
      )
    );
    Assert.areEqual(
      100,
      scoreOf(
        '7392 PCP Folding Bathtub Transfer Bench',
        model('PCP', 'Folding Bathtub Transfer Bench', 'Transfer Bench')
      )
    );
    // Same category, different brand: only partial evidence.
    Assert.areEqual(
      40,
      scoreOf(
        'Livingbasics 2 In 1 Rollator Walker',
        model('Medline', 'Bariatric Rollator', 'Rollator')
      )
    );
    // Different brand and model, shared category word: below the default threshold of 40.
    Assert.areEqual(
      33,
      scoreOf(
        'Pommel Walker (Senior, Junior, Mini)',
        model('Harbourline', 'Basic Folding Walker', 'Walker')
      )
    );
    Assert.areEqual(
      0,
      scoreOf(
        'Smoothbore Breathing System',
        model('Northwind Mobility', 'Glide 2', 'Rollator')
      )
    );
  }

  @IsTest
  static void reasonExplainsEachPart() {
    RecallMatchService.Score s = RecallMatchService.score(
      RecallMatchService.tokens('Livingbasics 2 In 1 Rollator Walker'),
      model('Medline', 'Bariatric Rollator', 'Rollator')
    );
    String reason = String.join(s.reasons, ' ');
    Assert.isTrue(reason.contains('does not appear'), reason);
    Assert.isTrue(
      reason.contains('1 of 2 model name words match (rollator)'),
      reason
    );
    Assert.isTrue(
      reason.contains(
        'Confirm the model, serial or lot against the official notice'
      ),
      reason
    );
  }

  @IsTest
  static void importCreatesPendingMatchesOnceAndSkipsArchived() {
    insert as system new List<Equipment_Model__c>{
      model('Medline', 'Bariatric Rollator', 'Rollator'),
      model('Northwind Mobility', 'Glide 2', 'Rollator')
    };
    insert as system new List<Recall_Notice__c>{
      new Recall_Notice__c(
        Name = 'Medline Bariatric Rollator',
        NID__c = '82734',
        Title__c = 'Medline Bariatric Rollator',
        Product__c = 'Medline Bariatric Rollator'
      ),
      new Recall_Notice__c(
        Name = 'Old rollator',
        NID__c = '55899',
        Title__c = 'DELUXE 3-WHEEL ROLLATOR',
        Archived__c = true
      )
    };
    List<Recall_Match__c> matches = [
      SELECT
        Match_Score__c,
        Review_Status__c,
        Equipment_Model__r.Manufacturer__c,
        Match_Key__c
      FROM Recall_Match__c
      WITH SYSTEM_MODE
      ORDER BY Match_Score__c DESC
    ];
    Assert.areEqual(
      1,
      matches.size(),
      'Only the Medline model reaches the threshold; archived notice skipped'
    );
    Assert.areEqual('Pending Review', matches[0].Review_Status__c);
    Assert.areEqual(100, matches[0].Match_Score__c);

    // Re-import with a text change runs matching again but never duplicates or resets a decision.
    matches[0].Review_Status__c = 'Rejected';
    update as system matches[0];
    Recall_Notice__c n = [
      SELECT Id
      FROM Recall_Notice__c
      WHERE NID__c = '82734'
      WITH SYSTEM_MODE
    ];
    n.Title__c = 'Medline Bariatric Rollator (updated)';
    update as system n;
    Assert.areEqual(1, [SELECT COUNT() FROM Recall_Match__c WITH SYSTEM_MODE]);
    Assert.areEqual(
      'Rejected',
      [SELECT Review_Status__c FROM Recall_Match__c WITH SYSTEM_MODE]
      .Review_Status__c
    );
  }

  @IsTest
  static void thresholdComesFromPolicy() {
    LoanPolicySelector.testOverride = new Loan_Policy__mdt(
      Match_Threshold__c = 101,
      Loan_Length_Days__c = 28
    );
    insert as system model('Medline', 'Bariatric Rollator', 'Rollator');
    insert as system new Recall_Notice__c(
      Name = 'x',
      NID__c = '82734',
      Title__c = 'Medline Bariatric Rollator'
    );
    Assert.areEqual(0, [SELECT COUNT() FROM Recall_Match__c WITH SYSTEM_MODE]);
    Assert.areEqual(0, RecallMatchService.matchNotices(new Set<Id>()));
  }

  @IsTest
  static void bulkImportOf200Notices() {
    insert as system model('Medline', 'Bariatric Rollator', 'Rollator');
    List<Recall_Notice__c> notices = new List<Recall_Notice__c>();
    for (Integer i = 0; i < 200; i++) {
      notices.add(
        new Recall_Notice__c(
          Name = 'n' + i,
          NID__c = String.valueOf(90000 + i),
          Title__c = 'Medline Bariatric Rollator batch ' + i
        )
      );
    }
    Test.startTest();
    insert as system notices;
    Integer queries = Limits.getQueries();
    Test.stopTest();
    Assert.areEqual(
      200,
      [SELECT COUNT() FROM Recall_Match__c WITH SYSTEM_MODE]
    );
    Assert.isTrue(
      queries <= 4,
      'Matching uses a fixed number of queries. Used: ' + queries
    );
  }
}
