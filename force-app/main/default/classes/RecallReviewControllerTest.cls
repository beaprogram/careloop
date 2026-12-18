@IsTest
private class RecallReviewControllerTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c medline = TestDataFactory.createModel(
      'Medline',
      'Bariatric Rollator',
      'Rollator'
    );
    TestDataFactory.createItems(medline.Id, 2, 'Available');
    insert as system new List<Recall_Notice__c>{
      new Recall_Notice__c(
        Name = 'Medline Bariatric Rollator',
        NID__c = '82734',
        Title__c = 'Medline Bariatric Rollator',
        Issue__c = 'Performance',
        Recall_Class__c = 'Type II',
        Source_URL__c = 'https://recalls-rappels.canada.ca/en/alert-recall/medline-bariatric-rollator'
      ),
      new Recall_Notice__c(
        Name = 'Medline Rollator',
        NID__c = '1',
        Title__c = 'Medline Bariatric Rollator copy'
      )
    };
  }

  @IsTest
  static void listsPendingMatchesWithAffectedItemCount() {
    List<RecallReviewController.MatchRow> rows;
    System.runAs(TestDataFactory.reviewerUser()) {
      rows = RecallReviewController.getPendingMatches();
    }
    Assert.areEqual(2, rows.size());
    RecallReviewController.MatchRow r = rows[0].nid == '82734'
      ? rows[0]
      : rows[1];
    Assert.areEqual(2, r.itemsAffected);
    Assert.areEqual(
      'https://recalls-rappels.canada.ca/en/alert-recall/medline-bariatric-rollator',
      r.officialUrl
    );
    Assert.areEqual('Medline', r.manufacturer);
    Assert.isTrue(r.reason.contains('Manufacturer word "medline"'), r.reason);
  }

  @IsTest
  static void confirmAndRejectThroughController() {
    User reviewer = TestDataFactory.reviewerUser();
    List<Recall_Match__c> matches = [
      SELECT Id
      FROM Recall_Match__c
      WITH SYSTEM_MODE
      ORDER BY Name
    ];
    System.runAs(reviewer) {
      RecallReviewController.ConfirmResult r = RecallReviewController.confirmMatch(
        matches[0].Id,
        'Checked the notice.',
        true
      );
      Assert.areEqual(2, r.itemsHeld);
      Assert.areEqual(0, r.tasksCreated);
      RecallReviewController.rejectMatch(
        matches[1].Id,
        'Duplicate notice text.'
      );
      try {
        RecallReviewController.rejectMatch(matches[1].Id, 'again');
        Assert.fail('Second decision should fail');
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('already reviewed'),
          e.getMessage()
        );
      }
      try {
        RecallReviewController.confirmMatch(matches[1].Id, 'x', false);
        Assert.fail('Must check the notice');
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('official notice'),
          e.getMessage()
        );
      }
      Assert.areEqual(0, RecallReviewController.getPendingMatches().size());
    }
  }

  @IsTest
  static void userWithoutAccessGetsFriendlyError() {
    System.runAs(TestDataFactory.createUser('plain', new List<String>())) {
      try {
        RecallReviewController.getPendingMatches();
        Assert.fail('Should throw');
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('Safety Reviewer'),
          e.getMessage()
        );
      }
    }
  }

  @IsTest
  static void checksSerialNumbersFromANotice() {
    List<Equipment_Item__c> items = [
      SELECT Id, Serial_Number__c, Asset_Tag__c
      FROM Equipment_Item__c
      WITH SYSTEM_MODE
      ORDER BY Asset_Tag__c
    ];
    items[0].Serial_Number__c = 'SYN-ABCDE-000001';
    items[1].Serial_Number__c = 'syn-abcde-000002';
    update as system items;
    List<RecallReviewController.SerialHit> hits;
    System.runAs(TestDataFactory.reviewerUser()) {
      hits = RecallReviewController.checkSerialNumbers(
        'SYN-ABCDE-000001, SYN-ABCDE-000002;\nNOT-IN-FLEET SYN-ABCDE-000001'
      );
    }
    Assert.areEqual(3, hits.size(), 'Duplicates in the input are checked once');
    Assert.isTrue(hits[0].found);
    Assert.areEqual(items[0].Asset_Tag__c, hits[0].assetTag);
    Assert.isTrue(hits[1].found, 'Serial numbers match without regard to case');
    Assert.isFalse(hits[2].found);
    Assert.areEqual('NOT-IN-FLEET', hits[2].serial);
    Assert.areEqual(0, RecallReviewController.checkSerialNumbers('  ').size());
  }

  @IsTest
  static void serialCheckIsLimited() {
    List<String> many = new List<String>();
    for (Integer i = 0; i <= RecallReviewController.MAX_SERIALS; i++) {
      many.add('S' + i);
    }
    try {
      RecallReviewController.checkSerialNumbers(String.join(many, ','));
      Assert.fail('Should refuse more than the limit');
    } catch (AuraHandledException e) {
      Assert.isTrue(e.getMessage().contains('at most'), e.getMessage());
    }
  }
}
