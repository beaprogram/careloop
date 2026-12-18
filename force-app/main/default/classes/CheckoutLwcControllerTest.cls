@IsTest
private class CheckoutLwcControllerTest {
  @TestSetup
  static void setup() {
    Equipment_Model__c m = TestDataFactory.createModel(
      'Northwind Mobility',
      'Glide 2',
      'Rollator'
    );
    List<Equipment_Item__c> items = TestDataFactory.createItems(
      m.Id,
      2,
      'Available'
    );
    items[0].Asset_Tag__c = 'LWC-1';
    items[1].Asset_Tag__c = 'LWC-2';
    update as system items;
    List<Contact> borrowers = TestDataFactory.createBorrowers(2);
    insert as system new List<Loan__c>{
      TestDataFactory.newLoan(items[0].Id, borrowers[0].Id, 'Reserved'),
      TestDataFactory.newLoan(items[1].Id, borrowers[1].Id, 'Reserved')
    };
    items[0].Status__c = 'Reserved';
    items[1].Status__c = 'Reserved';
    update as system items;
  }

  private static Id loanFor(String tag) {
    return [
      SELECT Id
      FROM Loan__c
      WHERE Equipment_Item__r.Asset_Tag__c = :tag
      WITH SYSTEM_MODE
    ]
    .Id;
  }

  @IsTest
  static void listsLoansAndRunsEachActionWithTheLightningChannel() {
    System.runAs(TestDataFactory.staffUser()) {
      CheckoutLwcController.Loans loans = CheckoutLwcController.getLoans(
        'LWC-'
      );
      Assert.areEqual(2, loans.reserved.size());
      Assert.areEqual(0, loans.active.size());
      Assert.isTrue(
        loans.reserved[0].agreementUrl.startsWith('/apex/LoanAgreementPdf?id=')
      );

      CheckoutLwcController.ActionResult out = CheckoutLwcController.checkOut(
        loanFor('LWC-1')
      );
      Assert.isTrue(out.success, out.message);
      CheckoutLwcController.ActionResult again = CheckoutLwcController.checkOut(
        loanFor('LWC-1')
      );
      Assert.isFalse(
        again.success,
        'Stale action gives a message, not an exception'
      );
      Assert.areEqual(CheckoutService.WRONG_STATUS, again.errorCode);

      Assert.isTrue(CheckoutLwcController.returnLoan(loanFor('LWC-1')).success);
      Assert.isTrue(
        CheckoutLwcController.cancelReservation(loanFor('LWC-2')).success
      );
    }
    Loan__c l = [
      SELECT Status__c, Checkout_Channel__c
      FROM Loan__c
      WHERE Id = :loanFor('LWC-1')
      WITH SYSTEM_MODE
    ];
    Assert.areEqual('Returned', l.Status__c);
    Assert.areEqual('Lightning Console', l.Checkout_Channel__c);
    Assert.areEqual(
      'Inspection',
      [
        SELECT Status__c
        FROM Equipment_Item__c
        WHERE Asset_Tag__c = 'LWC-1'
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
    Assert.areEqual(
      'Available',
      [
        SELECT Status__c
        FROM Equipment_Item__c
        WHERE Asset_Tag__c = 'LWC-2'
        WITH SYSTEM_MODE
      ]
      .Status__c
    );
  }

  @IsTest
  static void userWithoutStaffAccessGetsAClearMessage() {
    System.runAs(TestDataFactory.createUser('noperm', new List<String>())) {
      try {
        CheckoutLwcController.getLoans(null);
        Assert.fail('Should throw');
      } catch (AuraHandledException e) {
        Assert.isTrue(
          e.getMessage().contains('CareLoop Staff'),
          e.getMessage()
        );
      }
    }
  }

  @IsTest
  static void switchIsOffWithoutThePilotPermissionSet() {
    System.runAs(TestDataFactory.staffUser()) {
      CheckoutLwcController.Access a = CheckoutLwcController.getAccess();
      Assert.isFalse(a.useLwc);
      Assert.areEqual('/apex/LoanCheckout', a.legacyUrl);
    }
  }

  @IsTest
  static void rollbackByRemovingThePilotPermissionSet() {
    User pilot = TestDataFactory.createUser(
      'pilot',
      new List<String>{ 'CareLoop_Staff', 'CareLoop_LWC_Checkout_Pilot' }
    );
    System.runAs(pilot) {
      Assert.isTrue(
        CheckoutLwcController.getAccess().useLwc,
        'Pilot user gets the new checkout'
      );
    }
    System.runAs(new User(Id = UserInfo.getUserId())) {
      delete as system [
        SELECT Id
        FROM PermissionSetAssignment
        WHERE
          AssigneeId = :pilot.Id
          AND PermissionSet.Name = 'CareLoop_LWC_Checkout_Pilot'
      ];
    }
    System.runAs(pilot) {
      Assert.isFalse(
        CheckoutLwcController.getAccess().useLwc,
        'After rollback the same user gets Visualforce'
      );
      // The legacy page still works for the rolled-back user.
      LoanCheckoutController vf = new LoanCheckoutController();
      Assert.areEqual(2, vf.reservedLoans.size());
      vf.selectedLoanId = loanFor('LWC-1');
      vf.checkOut();
    }
    Assert.areEqual(
      'Visualforce',
      [
        SELECT Checkout_Channel__c
        FROM Loan__c
        WHERE Id = :loanFor('LWC-1')
        WITH SYSTEM_MODE
      ]
      .Checkout_Channel__c
    );
  }
}
