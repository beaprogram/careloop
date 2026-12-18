@IsTest
private class SafetyHoldServiceTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c medline = TestDataFactory.createModel(
      'Medline',
      'Bariatric Rollator',
      'Rollator'
    );
    Equipment_Model__c other = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    List<Equipment_Item__c> items = TestDataFactory.createItems(
      medline.Id,
      4,
      'Available'
    );
    TestDataFactory.createItems(other.Id, 2, 'Available');
    List<Contact> borrowers = TestDataFactory.createBorrowers(2);
    // item 0 on loan, item 1 reserved, item 2 available, item 3 retired
    Loan__c onLoan = TestDataFactory.newLoan(
      items[0].Id,
      borrowers[0].Id,
      'On Loan'
    );
    Loan__c reserved = TestDataFactory.newLoan(
      items[1].Id,
      borrowers[1].Id,
      'Reserved'
    );
    insert as system new List<Loan__c>{ onLoan, reserved };
    items[0].Status__c = 'On Loan';
    items[1].Status__c = 'Reserved';
    items[3].Status__c = 'Retired';
    update as system items;
    insert as system new Recall_Notice__c(
      Name = 'Medline Bariatric Rollator',
      NID__c = '82734',
      Title__c = 'Medline Bariatric Rollator',
      Source_URL__c = 'https://recalls-rappels.canada.ca/en/alert-recall/medline-bariatric-rollator'
    );
  }

  private static Recall_Match__c theMatch() {
    return [
      SELECT
        Id,
        Review_Status__c,
        Reviewed_By__c,
        Reviewed_On__c,
        Review_Notes__c,
        Items_Held__c,
        Tasks_Created__c,
        Checked_Official_Notice__c
      FROM Recall_Match__c
      WITH SYSTEM_MODE
      LIMIT 1
    ];
  }

  @IsTest
  static void confirmHoldsItemsCancelsReservationsAndCreatesTasks() {
    User reviewer = TestDataFactory.reviewerUser();
    Id matchId = theMatch().Id;
    SafetyHoldService.Outcome o;
    System.runAs(reviewer) {
      Test.startTest();
      o = SafetyHoldService.confirm(
        matchId,
        'Compared model name and photo with the official notice.',
        true
      );
      Test.stopTest();
    }
    Assert.areEqual(
      3,
      o.itemsHeld,
      'On loan, reserved and available items are held; retired is not'
    );
    Assert.areEqual(1, o.reservationsCancelled);
    Assert.areEqual(2, o.tasksCreated, 'One task per open loan or reservation');

    Recall_Match__c m = theMatch();
    Assert.areEqual('Confirmed', m.Review_Status__c);
    Assert.areEqual(reviewer.Id, m.Reviewed_By__c);
    Assert.isNotNull(m.Reviewed_On__c);
    Assert.isTrue(m.Checked_Official_Notice__c);
    Assert.areEqual(3, m.Items_Held__c);

    Assert.areEqual(
      3,
      [
        SELECT COUNT()
        FROM Equipment_Item__c
        WHERE Status__c = 'Safety Hold' AND Hold_Reason__c LIKE 'Recall 82734%'
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM Equipment_Item__c
        WHERE
          Equipment_Model__r.Manufacturer__c = 'Northwind Mobility'
          AND Status__c = 'Available'
        WITH SYSTEM_MODE
      ],
      'Other models untouched'
    );
    Assert.areEqual(
      'Cancelled',
      [
        SELECT Status__c
        FROM Loan__c
        WHERE Borrower__r.LastName = 'Borrower 1'
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
    Assert.areEqual(
      'On Loan',
      [
        SELECT Status__c
        FROM Loan__c
        WHERE Borrower__r.LastName = 'Borrower 0'
        WITH SYSTEM_MODE
      ]
      .Status__c
    );

    List<Task> tasks = [
      SELECT Subject, WhoId, WhatId, Priority, Description
      FROM Task
      WITH SYSTEM_MODE
    ];
    Assert.areEqual(2, tasks.size());
    Assert.isTrue(
      tasks[0].Subject.startsWith('Safety follow-up: recall 82734')
    );
    Assert.isNotNull(tasks[0].WhoId);
    Assert.isNotNull(tasks[0].WhatId);
    Assert.isTrue(
      tasks[0].Description.contains('https://recalls-rappels.canada.ca/')
    );
    Assert.isTrue(
      tasks[0].Description.contains('not a source of safety advice')
    );
  }

  @IsTest
  static void heldItemCanStillBeReturnedAndStaysOnHold() {
    Id matchId = theMatch().Id;
    System.runAs(TestDataFactory.reviewerUser()) {
      SafetyHoldService.confirm(matchId, 'Checked.', true);
      Loan__c out = [
        SELECT Id
        FROM Loan__c
        WHERE Status__c = 'On Loan'
        WITH SYSTEM_MODE
      ];
      CheckoutService.Result r = CheckoutService.returnLoans(
        new List<Id>{ out.Id }
      )[0];
      Assert.isTrue(r.success, r.message);
    }
    Loan__c returned = [
      SELECT Status__c, Equipment_Item__r.Status__c
      FROM Loan__c
      WHERE Status__c = 'Returned'
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Safety Hold', returned.Equipment_Item__r.Status__c);
  }

  @IsTest
  static void confirmNeedsTheOfficialNoticeCheckAndNotes() {
    Id matchId = theMatch().Id;
    System.runAs(TestDataFactory.reviewerUser()) {
      for (Integer i = 0; i < 2; i++) {
        try {
          SafetyHoldService.confirm(
            matchId,
            i == 0 ? 'notes' : ' ',
            i == 0 ? false : true
          );
          Assert.fail('Should throw');
        } catch (SafetyHoldService.ReviewException e) {
          Assert.isNotNull(e.getMessage());
        }
      }
    }
    Assert.areEqual('Pending Review', theMatch().Review_Status__c);
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Equipment_Item__c
        WHERE Status__c = 'Safety Hold'
        WITH SYSTEM_MODE
      ]
    );
  }

  @IsTest
  static void rejectRecordsDecisionAndChangesNothingElse() {
    User reviewer = TestDataFactory.reviewerUser();
    Id matchId = theMatch().Id;
    System.runAs(reviewer) {
      SafetyHoldService.reject(
        matchId,
        'Different model: the notice covers a newer frame.'
      );
    }
    Recall_Match__c m = theMatch();
    Assert.areEqual('Rejected', m.Review_Status__c);
    Assert.areEqual(reviewer.Id, m.Reviewed_By__c);
    Assert.areEqual(
      0,
      [
        SELECT COUNT()
        FROM Equipment_Item__c
        WHERE Status__c = 'Safety Hold'
        WITH SYSTEM_MODE
      ]
    );
    Assert.areEqual(0, [SELECT COUNT() FROM Task WITH SYSTEM_MODE]);
  }

  @IsTest
  static void aMatchCanOnlyBeReviewedOnce() {
    Id matchId = theMatch().Id;
    System.runAs(TestDataFactory.reviewerUser()) {
      SafetyHoldService.reject(matchId, 'Not a match.');
      try {
        SafetyHoldService.confirm(matchId, 'Changed my mind', true);
        Assert.fail('Second review should fail');
      } catch (SafetyHoldService.ReviewException e) {
        Assert.isTrue(
          e.getMessage().contains('already reviewed'),
          e.getMessage()
        );
      }
      try {
        SafetyHoldService.reject(null, 'x');
        Assert.fail('Unknown match should fail');
      } catch (SafetyHoldService.ReviewException e) {
        Assert.isTrue(
          e.getMessage().contains('does not exist'),
          e.getMessage()
        );
      }
    }
  }

  @IsTest
  static void staffWithoutReviewerPermissionCannotDecide() {
    Id matchId = theMatch().Id;
    System.runAs(TestDataFactory.staffUser()) {
      try {
        SafetyHoldService.confirm(matchId, 'Trying anyway', true);
        Assert.fail('Staff without reviewer permission should be blocked');
      } catch (SafetyHoldService.ReviewException e) {
        Assert.isTrue(
          e.getMessage().contains('Safety Reviewer'),
          e.getMessage()
        );
      }
    }
    Assert.areEqual('Pending Review', theMatch().Review_Status__c);
  }
}
