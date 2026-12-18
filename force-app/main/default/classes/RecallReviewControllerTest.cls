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
}
